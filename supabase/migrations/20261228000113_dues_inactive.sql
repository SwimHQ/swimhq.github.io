-- =====================================================================
-- SwimHQ update: mark swimmers as inactive for monthly dues
-- =====================================================================
-- Plain-English summary:
--   * "Inactive" in the fee picker on the Dues list: pick the date a
--     swimmer stops. They pay no dues and get no reminders until the head
--     coach or a secretary sets the date they are active again. Unlike
--     "On hold", there is no end month to pick at the start.
--   * Dues are per month, so a month they were active in for even one day
--     is charged in full. Only whole inactive months are free. Example:
--     inactive from 15 January, active again on 10 March: January is
--     charged, February is free, March is charged.
--   * Changing a swimmer's fee does not make them active again; it is the
--     fee they go back to.
--   * This is only about dues. Attendance, groups, times and logins stay
--     as they are.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor (after dues_on_hold.sql and
--   coaches_delete_merge_swimmers.sql, which you already ran).
-- =====================================================================

begin;

-- ---------- 1. When each swimmer was inactive --------------------------

-- One row per break, so earlier months stay right after they return.
create table if not exists public.dues_inactive (
  id          uuid primary key default gen_random_uuid(),
  swimmer_id  uuid not null,
  club_id     uuid not null,
  from_date   date not null,
  -- The first day they are active again. Null = not set yet.
  active_on   date,
  updated_at  timestamptz not null default now(),
  updated_by  uuid references auth.users (id) on delete set null,
  check (active_on > from_date),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists dues_inactive_swimmer on public.dues_inactive (swimmer_id, from_date);
alter table public.dues_inactive enable row level security;
-- No policies: only the functions below read or change it.
revoke all on public.dues_inactive from public, anon, authenticated;

-- The break that makes a whole month free, if there is one. p_month is the
-- 1st of the month. Breaks never touch each other, so there is at most one.
create or replace function public.dues_inactive_in(p_swimmer_id uuid, p_month date)
returns setof public.dues_inactive language sql stable set search_path = public as $$
  select i.* from public.dues_inactive i
   where i.swimmer_id = p_swimmer_id
     and i.from_date <= p_month
     and (i.active_on is null or i.active_on >= (p_month + interval '1 month')::date)
$$;
revoke execute on function public.dues_inactive_in(uuid, date) from public, anon, authenticated;

-- Used after every change: stops two breaks of one swimmer overlapping,
-- and ends any "On hold" from the first free month, so that charges do
-- resume on the date they are active again.
create or replace function public.dues_inactive_tidy(p_swimmer_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare
  v_name text;
begin
  select s.first_name into v_name
    from public.dues_inactive a
    join public.dues_inactive b on b.swimmer_id = a.swimmer_id and b.id <> a.id
     and a.from_date <= b.from_date
     and (a.active_on is null or a.active_on >= b.from_date)
    join public.swimmers s on s.id = a.swimmer_id
   where a.swimmer_id = any (p_swimmer_ids)
   limit 1;
  if v_name is not null then
    raise exception '% is already inactive on some of those dates. Pick other dates.', v_name;
  end if;
  delete from public.dues_holds h using public.dues_inactive i
   where h.swimmer_id = any (p_swimmer_ids) and i.swimmer_id = h.swimmer_id
     and i.from_date <= h.from_month
     and (i.active_on is null or i.active_on > h.from_month);
  update public.dues_holds h
     set until_month = (date_trunc('month', i.from_date - 1))::date,
         updated_at = now(), updated_by = auth.uid()
    from public.dues_inactive i
   where h.swimmer_id = any (p_swimmer_ids) and i.swimmer_id = h.swimmer_id
     and i.from_date > h.from_month
     and i.from_date <= h.until_month;
end;
$$;
revoke execute on function public.dues_inactive_tidy(uuid[]) from public, anon, authenticated;

-- Head coach or secretary: mark swimmers inactive from a date.
create or replace function public.mark_dues_inactive(p_swimmer_ids uuid[], p_from date)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_clubs uuid[];
  v_n integer;
begin
  perform public.require_signed_in();
  if coalesce(cardinality(p_swimmer_ids), 0) = 0 then
    return 0;
  end if;
  if cardinality(p_swimmer_ids) > 2000 then
    raise exception 'Too many swimmers at once.';
  end if;
  select array_agg(distinct club_id), count(*) into v_clubs, v_n
    from public.swimmers where id = any (p_swimmer_ids);
  if v_n <> (select count(distinct x) from unnest(p_swimmer_ids) x)
     or cardinality(v_clubs) <> 1 then
    raise exception 'Pick swimmers from one club.';
  end if;
  if not public.can_manage_dues(v_clubs[1]) then
    raise exception 'Only the head coach or a secretary can set fees.' using errcode = '42501';
  end if;
  if p_from is null then
    raise exception 'Pick the date they become inactive.';
  end if;
  -- One change at a time per swimmer, so two coaches can't add two breaks.
  perform 1 from public.swimmers where id = any (p_swimmer_ids) order by id for update;
  insert into public.dues_inactive (swimmer_id, club_id, from_date, updated_by)
  select distinct x, v_clubs[1], p_from, auth.uid() from unnest(p_swimmer_ids) x;
  get diagnostics v_n = row_count;
  perform public.dues_inactive_tidy(p_swimmer_ids);
  perform public.write_audit(v_clubs[1], 'dues_inactive_changed',
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'from', p_from));
  return v_n;
end;
$$;

-- Head coach or secretary: set the date swimmers are active again (null =
-- not known yet), and correct the first date if p_from is given. p_ids
-- are breaks from dues_inactive_list. p_remove = it was a mistake, delete.
create or replace function public.change_dues_inactive(p_ids uuid[], p_active_on date,
                                                       p_from date default null, p_remove boolean default false)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_clubs uuid[];
  v_swimmers uuid[];
  v_n integer;
begin
  perform public.require_signed_in();
  if coalesce(cardinality(p_ids), 0) = 0 then
    return 0;
  end if;
  if cardinality(p_ids) > 2000 then
    raise exception 'Too many swimmers at once.';
  end if;
  select array_agg(distinct club_id), array_agg(distinct swimmer_id), count(*)
    into v_clubs, v_swimmers, v_n
    from public.dues_inactive where id = any (p_ids);
  if v_n <> (select count(distinct x) from unnest(p_ids) x) or cardinality(v_clubs) <> 1 then
    raise exception 'That changed in the meantime. Close this and try again.';
  end if;
  if not public.can_manage_dues(v_clubs[1]) then
    raise exception 'Only the head coach or a secretary can set fees.' using errcode = '42501';
  end if;
  perform 1 from public.swimmers where id = any (v_swimmers) order by id for update;
  if p_remove then
    delete from public.dues_inactive where id = any (p_ids);
    get diagnostics v_n = row_count;
  else
    if exists (select 1 from public.dues_inactive
                where id = any (p_ids) and p_active_on <= coalesce(p_from, from_date)) then
      raise exception 'The date they are active again must be after the date they became inactive.';
    end if;
    update public.dues_inactive
       set from_date = coalesce(p_from, from_date), active_on = p_active_on,
           updated_at = now(), updated_by = auth.uid()
     where id = any (p_ids);
    get diagnostics v_n = row_count;
    perform public.dues_inactive_tidy(v_swimmers);
  end if;
  perform public.write_audit(v_clubs[1], 'dues_inactive_changed',
    jsonb_build_object('swimmers', to_jsonb(v_swimmers), 'from', p_from,
                       'active_on', p_active_on, 'removed', p_remove));
  return v_n;
end;
$$;

-- Each swimmer's latest break, with the fee they go back to after it.
create or replace function public.dues_inactive_list(p_club_id uuid)
returns table (id uuid, swimmer_id uuid, from_date date, active_on date,
               fee_type_id uuid, custom_fee numeric, care_of text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can see dues.' using errcode = '42501';
  end if;
  return query
    select distinct on (i.swimmer_id) i.id, i.swimmer_id, i.from_date, i.active_on,
           f.fee_type_id, f.custom_fee, f.care_of
      from public.dues_inactive i
      left join public.dues_swimmer_fees f on f.swimmer_id = i.swimmer_id
     where i.club_id = p_club_id
     order by i.swimmer_id, i.from_date desc;
end;
$$;

-- ---------- 2. Everything that counts dues now skips inactive months ---

-- The Dues list says "Inactive since 5 Jan 2027" and pays 0.
create or replace function public.dues_list(p_club_id uuid, p_month date)
returns table (swimmer_id uuid, first_name text, last_name text, group_name text,
               paid boolean, marked_at timestamptz, marked_by_name text,
               monthly_fee numeric, fee_name text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_month date := date_trunc('month', p_month)::date;
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can see dues.' using errcode = '42501';
  end if;
  return query
    select s.id, s.first_name, s.last_name, g.name,
           p.swimmer_id is not null, p.marked_at, nullif(pr.full_name, ''),
           case when s.status = 'left' or i.id is not null or h.swimmer_id is not null then 0
                else coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), d.monthly_fee) end,
           case when s.status = 'left' then 'Left the club'
                when i.active_on is not null then 'Inactive, active again ' || to_char(i.active_on, 'FMDD Mon YYYY')
                when i.id is not null then 'Inactive since ' || to_char(i.from_date, 'FMDD Mon YYYY')
                when h.swimmer_id is not null then 'On hold until ' || trim(to_char(h.until_month, 'FMMonth YYYY'))
                when sf.custom_fee is null and sf.care_of is null
                 and public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month) = 0
                 and ft.monthly_fee > 0 then ft.name || ' (free this month)'
                else public.dues_fee_label(sf.custom_fee, sf.care_of, ft.name) end
      from public.swimmers s
      left join public.groups g on g.id = s.current_group_id
      left join public.dues_settings d on d.club_id = s.club_id
      left join public.dues_swimmer_fees sf on sf.swimmer_id = s.id
      left join public.dues_fee_types ft on ft.id = sf.fee_type_id
      left join public.dues_holds h on h.swimmer_id = s.id and v_month between h.from_month and h.until_month
      left join lateral public.dues_inactive_in(s.id, v_month) i on true
      left join public.dues_payments p on p.swimmer_id = s.id and p.month = v_month
      left join public.profiles pr on pr.id = p.marked_by
     where s.club_id = p_club_id
       and (s.status = 'active' or p.swimmer_id is not null)
     order by lower(s.last_name), lower(s.first_name);
end;
$$;

-- A parent's view: 0, with the dates.
drop function if exists public.child_dues_status(uuid);
create function public.child_dues_status(p_swimmer_id uuid)
returns table (month date, due_date date, monthly_fee numeric, paid boolean, care_of text,
               hold_until date, inactive_since date, active_on date)
language plpgsql stable security definer set search_path = public as $$
declare
  v_club uuid;
  v_month date;
begin
  perform public.require_signed_in();
  if not public.is_parent_of(p_swimmer_id) then
    return;
  end if;
  select s.club_id into v_club from public.swimmers s
   where s.id = p_swimmer_id and s.status = 'active';
  if v_club is null then
    return;
  end if;
  v_month := date_trunc('month', public.club_today(v_club))::date;
  return query
    select v_month, public.dues_due_date(v_month, d.due_day),
           case when i.id is not null or h.swimmer_id is not null then 0::numeric
                else greatest(coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), d.monthly_fee), 0) end,
           exists (select 1 from public.dues_payments p
                    where p.swimmer_id = p_swimmer_id and p.month = v_month),
           sf.care_of, h.until_month, i.from_date, i.active_on
      from public.dues_settings d
      left join public.dues_holds h on h.swimmer_id = p_swimmer_id
                                   and v_month between h.from_month and h.until_month
      left join lateral public.dues_inactive_in(p_swimmer_id, v_month) i on true
      left join public.dues_swimmer_fees sf on sf.swimmer_id = p_swimmer_id
      left join public.dues_fee_types ft on ft.id = sf.fee_type_id
     where d.club_id = v_club and d.enabled and d.start_month <= v_month;
end;
$$;

create or replace function public.dues_club_counts(p_club_id uuid, p_month date)
returns table (owing integer, paid integer, free integer, expected numeric, collected numeric)
language sql stable security definer set search_path = public as $$
  with fees as (
    select s.id,
           case when exists (select 1 from public.dues_inactive_in(s.id, date_trunc('month', p_month)::date)) then 0
                when exists (select 1 from public.dues_holds h where h.swimmer_id = s.id and date_trunc('month', p_month)::date between h.from_month and h.until_month) then 0
                else coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, date_trunc('month', p_month)::date), d.monthly_fee) end as fee,
           exists (select 1 from public.dues_payments p
                    where p.swimmer_id = s.id and p.month = date_trunc('month', p_month)::date) as paid
      from public.swimmers s
      join public.dues_settings d on d.club_id = s.club_id
      left join public.dues_swimmer_fees sf on sf.swimmer_id = s.id
      left join public.dues_fee_types ft on ft.id = sf.fee_type_id
     where s.club_id = p_club_id and s.status = 'active'
  )
  select count(*) filter (where fee > 0)::int,
         count(*) filter (where fee > 0 and paid)::int,
         count(*) filter (where fee <= 0)::int,
         coalesce(sum(fee) filter (where fee > 0), 0),
         coalesce(sum(fee) filter (where fee > 0 and paid), 0)
    from fees
$$;

create or replace function public.send_dues_reminders(p_today date default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  c record;
  v_today date;
  v_month date;
  v_due date;
  v_kind text;
  v_month_name text;
  v_due_text text;
  v_sent integer := 0;
  v_n integer;
begin
  for c in
    select d.*, cl.name as club_name
      from public.dues_settings d
      join public.clubs cl on cl.id = d.club_id
     where d.enabled and cl.status = 'approved'
  loop
    v_today := coalesce(p_today, public.club_today(c.club_id));
    v_month := date_trunc('month', v_today)::date;
    if v_month < c.start_month then
      continue;
    end if;
    v_due := public.dues_due_date(v_month, c.due_day);
    v_kind := case
      when v_today >= v_due + c.remind_days_after then 'after'
      when v_today >= v_due - c.remind_days_before and v_today <= v_due then 'before'
    end;
    if v_kind is null then
      continue;
    end if;
    insert into public.dues_reminder_runs (club_id, month, kind)
    values (c.club_id, v_month, v_kind)
    on conflict do nothing;
    if not found then
      continue;
    end if;
    v_month_name := trim(to_char(v_month, 'Month'));
    v_due_text := public.notif_day(v_due::text);

    -- Who owes this month, and how much.
    create temp table if not exists dues_owing (swimmer_id uuid, first_name text, user_id uuid, fee numeric) on commit drop;
    truncate dues_owing;
    insert into dues_owing
    select s.id, s.first_name, s.user_id, coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), c.monthly_fee)
      from public.swimmers s
      left join public.dues_swimmer_fees sf on sf.swimmer_id = s.id
      left join public.dues_fee_types ft on ft.id = sf.fee_type_id
     where s.club_id = c.club_id and s.status = 'active'
       and coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), c.monthly_fee) > 0
       and not exists (select 1 from public.dues_inactive_in(s.id, v_month))
       and not exists (select 1 from public.dues_holds h where h.swimmer_id = s.id and v_month between h.from_month and h.until_month)
       and not exists (select 1 from public.dues_payments p
                        where p.swimmer_id = s.id and p.month = v_month);

    -- Parents: one reminder per parent, listing their unpaid children.
    insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
    select pl.parent_user_id, c.club_id, 'dues',
           case when count(*) = 1 then min(o.swimmer_id::text)::uuid end,
           case v_kind when 'before' then v_month_name || ' dues due ' || v_due_text
                       else v_month_name || ' dues not paid yet' end,
           public.dues_money(sum(o.fee))
             || ' for '
             || case when count(*) = 1 or count(distinct o.fee) = 1
                     then string_agg(o.first_name, ' and ' order by o.first_name)
                       || case when count(*) > 1 then ' (' || public.dues_money(min(o.fee)) || ' each)' else '' end
                     else string_agg(o.first_name || ' (' || public.dues_money(o.fee) || ')', ' and ' order by o.first_name)
                end
             || case v_kind when 'before' then ', due ' || v_due_text || '. '
                            else ', was due ' || v_due_text || '. ' end
             || 'Please pay ' || c.club_name || '. If you already paid, you can ignore this.',
           jsonb_build_object('month', v_month, 'due_date', v_due),
           'dues-' || v_month || '-' || v_kind
      from public.parent_links pl
      join dues_owing o on o.swimmer_id = pl.swimmer_id
     where pl.club_id = c.club_id
     group by pl.parent_user_id;
    get diagnostics v_n = row_count;
    v_sent := v_sent + v_n;

    -- Swimmers (only if the head coach turned it on): never the amount.
    if c.remind_swimmers then
      insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
      select o.user_id, c.club_id, 'dues', o.swimmer_id,
             'Club dues reminder',
             'Your ' || v_month_name || ' club dues '
               || case v_kind when 'before' then 'are due ' || v_due_text
                              else 'have not been paid yet' end
               || '. Please remind your parents.',
             jsonb_build_object('month', v_month),
             'dues-' || v_month || '-' || v_kind
        from dues_owing o
       where o.user_id is not null;
      get diagnostics v_n = row_count;
      v_sent := v_sent + v_n;
    end if;
    truncate dues_owing;
  end loop;
  return v_sent;
end;
$$;

-- ---------- 3. Merging two records of one swimmer keeps the break -------

create or replace function public.merge_swimmer_copy(p_keep uuid, p_copy uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_keep public.swimmers;
  v_copy public.swimmers;
  v_moved integer;
begin
  select * into v_keep from public.swimmers where id = p_keep for update;
  select * into v_copy from public.swimmers where id = p_copy for update;
  if v_keep.id is null or v_copy.id is null then
    raise exception 'One of these swimmers is no longer in the app. Reload and try again.';
  end if;
  if v_keep.id = v_copy.id then
    raise exception 'Pick two different swimmers to merge.';
  end if;
  if v_keep.club_id <> v_copy.club_id then
    raise exception 'Both swimmers must be in the same club.';
  end if;
  if v_keep.user_id is not null and v_copy.user_id is not null then
    raise exception 'Both swimmers have their own login, so they can''t be merged. Unlink one login first.';
  end if;

  -- The login moves to the swimmer that is kept.
  if v_copy.user_id is not null then
    update public.swimmers set user_id = null where id = v_copy.id;
    update public.swimmers set user_id = v_copy.user_id where id = v_keep.id;
  end if;

  -- History rows first, so the clean-up below doesn't leave notes behind.
  update public.swim_result_changes  set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.attendance_changes   set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.result_notifications set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Times saved on both are kept once.
  delete from public.swim_results c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.swim_results k
                  where k.swimmer_id = v_keep.id and k.course = c.course and k.stroke = c.stroke
                    and k.distance = c.distance and k.time_cs = c.time_cs
                    and k.swim_date = c.swim_date);
  update public.swim_results set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  get diagnostics v_moved = row_count;

  -- Parent-entered (unofficial) times, also kept once.
  delete from public.unofficial_times c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.unofficial_times k
                  where k.swimmer_id = v_keep.id and k.course = c.course and k.stroke = c.stroke
                    and k.distance = c.distance and k.time_cs = c.time_cs
                    and k.swim_date = c.swim_date);
  update public.unofficial_times set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Attendance: when both were marked for one session, the kept
  -- swimmer's mark stays.
  delete from public.attendance c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.attendance k
                  where k.swimmer_id = v_keep.id and k.session_id = c.session_id);
  update public.attendance set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Moving rows writes "edited" notes in the history; they aren't real
  -- changes, so they are dropped.
  delete from public.swim_result_changes
   where swimmer_id in (v_keep.id, v_copy.id) and changed_at = now();
  delete from public.attendance_changes
   where swimmer_id in (v_keep.id, v_copy.id) and changed_at = now();

  update public.relay_legs set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.swimmer_name_aliases set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.notifications set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.swimmers set moved_from_id = v_keep.id where moved_from_id = v_copy.id;

  -- Meet sign-ups and "selected swimmers only" sessions.
  delete from public.event_swimmers c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.event_swimmers k
                  where k.swimmer_id = v_keep.id and k.event_id = c.event_id);
  update public.event_swimmers set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  delete from public.weekly_session_swimmers c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.weekly_session_swimmers k
                  where k.swimmer_id = v_keep.id and k.weekly_session_id = c.weekly_session_id);
  update public.weekly_session_swimmers set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Waiting link requests move unless the same person already asked.
  delete from public.link_requests c
   where c.swimmer_id = v_copy.id and c.status = 'pending'
     and exists (select 1 from public.link_requests k
                  where k.swimmer_id = v_keep.id and k.user_id = c.user_id and k.status = 'pending');
  update public.link_requests set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Monthly dues: paid months move; the kept swimmer's own fee and
  -- on-hold setting win when both have one.
  delete from public.dues_payments c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.dues_payments k
                  where k.swimmer_id = v_keep.id and k.month = c.month);
  update public.dues_payments set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.dues_swimmer_fees set swimmer_id = v_keep.id
   where swimmer_id = v_copy.id
     and not exists (select 1 from public.dues_swimmer_fees where swimmer_id = v_keep.id);
  update public.dues_holds set swimmer_id = v_keep.id
   where swimmer_id = v_copy.id
     and not exists (select 1 from public.dues_holds where swimmer_id = v_keep.id);
  update public.dues_inactive set swimmer_id = v_keep.id
   where swimmer_id = v_copy.id
     and not exists (select 1 from public.dues_inactive where swimmer_id = v_keep.id);

  insert into public.parent_links (club_id, swimmer_id, parent_user_id, created_at)
  select club_id, v_keep.id, parent_user_id, created_at
    from public.parent_links where swimmer_id = v_copy.id
  on conflict (swimmer_id, parent_user_id) do nothing;

  -- Removes the copy (its group history, unused invite codes and
  -- anything left above go with it).
  delete from public.swimmers where id = v_copy.id;

  perform public.write_audit(v_keep.club_id, 'swimmers_merged',
    jsonb_build_object('name', v_keep.first_name || ' ' || v_keep.last_name,
                       'merged', v_copy.first_name || ' ' || v_copy.last_name,
                       'times_moved', v_moved));
  return v_moved;
end;
$$;

-- ---------- 4. Who may call what ----------------------------------------

revoke execute on function public.dues_inactive_list(uuid) from public, anon;
grant execute on function public.dues_inactive_list(uuid) to authenticated;
revoke execute on function public.mark_dues_inactive(uuid[], date) from public, anon;
grant execute on function public.mark_dues_inactive(uuid[], date) to authenticated;
revoke execute on function public.change_dues_inactive(uuid[], date, date, boolean) from public, anon;
grant execute on function public.change_dues_inactive(uuid[], date, date, boolean) to authenticated;
revoke execute on function public.dues_list(uuid, date) from public, anon;
grant execute on function public.dues_list(uuid, date) to authenticated;
revoke execute on function public.child_dues_status(uuid) from public, anon;
grant execute on function public.child_dues_status(uuid) to authenticated;
revoke execute on function public.dues_club_counts(uuid, date) from public, anon, authenticated;
revoke execute on function public.send_dues_reminders(date) from public, anon, authenticated;
revoke execute on function public.merge_swimmer_copy(uuid, uuid) from public, anon, authenticated;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when to_regclass('public.dues_inactive') is not null
             and to_regprocedure('public.mark_dues_inactive(uuid[], date)') is not null
             and not has_table_privilege('authenticated', 'public.dues_inactive', 'select')
            then 'Swimmers can now be marked inactive for dues'
            else 'Something is missing - send a screenshot to Claude' end as result;
