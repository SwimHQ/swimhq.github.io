-- =====================================================================
-- SwimHQ update: dues "On hold", and swimmers who left pay nothing
-- =====================================================================
-- Plain-English summary:
--   * "On hold" in the fee picker: the swimmer pays nothing from the
--     month shown on the Dues list until a month you pick (injury, a
--     break, school exams). No reminders, the parent's card says
--     "On hold until March 2027". After that month they go back to the
--     fee they had before, by themselves.
--   * Picking any other fee for them ends the hold early.
--   * Swimmers marked as left the club pay nothing: no dues, no
--     reminders, not counted as unpaid. (Reminders and counts already
--     skipped them; the Dues list now also says "Left the club" if one
--     shows up because they had paid that month.)
--   * Other fees can charge only in some months. Example: "Varsity
--     ₱2,000 in April, May and June", free every other month. Swimmers
--     on that fee get no dues and no reminders in the free months.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- 0. Other fees that charge only in some months ------------

-- Months the fee is charged in (1 = January ... 12 = December).
-- Empty / null = every month.
alter table public.dues_fee_types add column if not exists charge_months integer[];
alter table public.dues_fee_types drop constraint if exists dues_fee_types_charge_months_check;
alter table public.dues_fee_types add constraint dues_fee_types_charge_months_check
  check (charge_months is null or charge_months <@ array[1,2,3,4,5,6,7,8,9,10,11,12]);

-- What a named fee costs in a month: its amount in charged months, 0 in
-- the others. Null when there's no named fee (so the club fee is used).
create or replace function public.dues_type_fee(p_fee numeric, p_months integer[], p_month date)
returns numeric language sql immutable set search_path = public as $$
  select case when p_fee is null then null
              when p_months is null or cardinality(p_months) = 0
                or extract(month from p_month)::int = any(p_months) then p_fee
              else 0 end
$$;
revoke execute on function public.dues_type_fee(numeric, integer[], date) from public, anon, authenticated;

-- The Other fees list, now with its months.
drop function if exists public.dues_fee_types_get(uuid);
create function public.dues_fee_types_get(p_club_id uuid)
returns table (id uuid, name text, monthly_fee numeric, swimmers integer, charge_months integer[])
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can see dues.' using errcode = '42501';
  end if;
  return query
    select t.id, t.name, t.monthly_fee,
           (select count(*)::int from public.dues_swimmer_fees f
             join public.swimmers s on s.id = f.swimmer_id and s.status = 'active'
            where f.fee_type_id = t.id),
           t.charge_months
      from public.dues_fee_types t
     where t.club_id = p_club_id
     order by t.monthly_fee, lower(t.name);
end;
$$;

-- Head coach or secretary: add or change a named fee, with the months it
-- charges in (null or empty = every month). Returns its id.
create or replace function public.save_dues_fee_type(p_club_id uuid, p_id uuid, p_name text,
                                                     p_monthly_fee numeric, p_charge_months integer[])
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_months integer[];
begin
  if p_charge_months is not null and not (p_charge_months <@ array[1,2,3,4,5,6,7,8,9,10,11,12]) then
    raise exception 'Pick months from January to December.';
  end if;
  select case when count(*) = 0 or count(*) = 12 then null else array_agg(m order by m) end
    into v_months
    from (select distinct unnest(p_charge_months) as m) x;
  v_id := public.save_dues_fee_type(p_club_id, p_id, p_name, p_monthly_fee);
  update public.dues_fee_types set charge_months = v_months where id = v_id;
  perform public.write_audit(p_club_id, 'dues_fee_type_months',
    jsonb_build_object('fee_type', v_id, 'charge_months', to_jsonb(v_months)));
  return v_id;
end;
$$;

-- ---------- 1. Holds ---------------------------------------------------

create table if not exists public.dues_holds (
  swimmer_id  uuid primary key,
  club_id     uuid not null,
  -- Both are the 1st of a month; both months are on hold.
  from_month  date not null check (extract(day from from_month) = 1),
  until_month date not null check (extract(day from until_month) = 1),
  updated_at  timestamptz not null default now(),
  updated_by  uuid references auth.users (id) on delete set null,
  check (until_month >= from_month),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
alter table public.dues_holds enable row level security;
-- No policies: only the functions below read or change it.
revoke all on public.dues_holds from public, anon, authenticated;

-- Head coach or secretary: put swimmers on hold from p_from_month to
-- p_until_month (both included). p_until_month null = take them off hold.
create or replace function public.set_dues_hold(p_swimmer_ids uuid[], p_from_month date, p_until_month date)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_clubs uuid[];
  v_club uuid;
  v_n integer;
  v_from date := date_trunc('month', p_from_month)::date;
  v_until date := date_trunc('month', p_until_month)::date;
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
  v_club := v_clubs[1];
  if not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can set fees.' using errcode = '42501';
  end if;
  if v_until is null then
    delete from public.dues_holds where swimmer_id = any (p_swimmer_ids);
  else
    if v_from is null then
      raise exception 'Pick the first month on hold.';
    end if;
    if v_until < v_from then
      raise exception 'The hold must end on or after %.', trim(to_char(v_from, 'FMMonth YYYY'));
    end if;
    if v_until > (v_from + interval '24 months')::date then
      raise exception 'A hold can last up to 2 years.';
    end if;
    insert into public.dues_holds (swimmer_id, club_id, from_month, until_month, updated_by)
    select x, v_club, v_from, v_until, auth.uid() from unnest(p_swimmer_ids) x
    on conflict (swimmer_id) do update
       set from_month = excluded.from_month, until_month = excluded.until_month,
           updated_at = now(), updated_by = auth.uid();
  end if;
  get diagnostics v_n = row_count;
  perform public.write_audit(v_club, 'dues_hold_changed',
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'from', v_from, 'until', v_until));
  return v_n;
end;
$$;

-- ---------- 2. Everything that counts dues now skips holds -------------

-- The Dues list: "On hold until March 2027" and "Left the club" pay 0.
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
           case when s.status = 'left' or h.swimmer_id is not null then 0
                else coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), d.monthly_fee) end,
           case when s.status = 'left' then 'Left the club'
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
      left join public.dues_payments p on p.swimmer_id = s.id and p.month = v_month
      left join public.profiles pr on pr.id = p.marked_by
     where s.club_id = p_club_id
       and (s.status = 'active' or p.swimmer_id is not null)
     order by lower(s.last_name), lower(s.first_name);
end;
$$;

-- A parent's view: on hold shows as 0 with the month it ends.
drop function if exists public.child_dues_status(uuid);
create function public.child_dues_status(p_swimmer_id uuid)
returns table (month date, due_date date, monthly_fee numeric, paid boolean, care_of text,
               hold_until date)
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
           case when h.swimmer_id is not null then 0::numeric
                else greatest(coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), d.monthly_fee), 0) end,
           exists (select 1 from public.dues_payments p
                    where p.swimmer_id = p_swimmer_id and p.month = v_month),
           sf.care_of, h.until_month
      from public.dues_settings d
      left join public.dues_holds h on h.swimmer_id = p_swimmer_id
                                   and v_month between h.from_month and h.until_month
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
           case when exists (select 1 from public.dues_holds h where h.swimmer_id = s.id and date_trunc('month', p_month)::date between h.from_month and h.until_month) then 0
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
revoke execute on function public.dues_club_counts(uuid, date) from public, anon, authenticated;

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

-- Setting a fee or "care of" ends a hold.
create or replace function public.set_swimmer_dues_fee(p_swimmer_ids uuid[], p_fee_type_id uuid, p_custom_fee numeric)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_clubs uuid[];
  v_club uuid;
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
  v_club := v_clubs[1];
  if not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can set fees.' using errcode = '42501';
  end if;
  if p_fee_type_id is not null and p_custom_fee is not null then
    raise exception 'Pick a named fee or a special amount, not both.';
  end if;
  if p_fee_type_id is not null and not exists (
       select 1 from public.dues_fee_types where id = p_fee_type_id and club_id = v_club) then
    raise exception 'That fee is not in this club.';
  end if;
  if p_custom_fee is not null and (p_custom_fee < 0 or p_custom_fee >= 1000000) then
    raise exception 'Type an amount of zero or more.';
  end if;
  if p_fee_type_id is null and p_custom_fee is null then
    delete from public.dues_swimmer_fees where swimmer_id = any (p_swimmer_ids);
  else
    insert into public.dues_swimmer_fees (swimmer_id, club_id, fee_type_id, custom_fee, care_of, updated_by)
    select x, v_club, p_fee_type_id, round(p_custom_fee, 2), null, auth.uid() from unnest(p_swimmer_ids) x
    on conflict (swimmer_id) do update
       set fee_type_id = excluded.fee_type_id, custom_fee = excluded.custom_fee,
           care_of = null, updated_at = now(), updated_by = auth.uid();
  end if;
  get diagnostics v_n = row_count;
  -- A new fee ends any hold.
  delete from public.dues_holds where swimmer_id = any (p_swimmer_ids);
  perform public.write_audit(v_club, 'dues_swimmer_fee_changed',
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'fee_type', p_fee_type_id,
                       'custom_fee', round(p_custom_fee, 2)));
  return v_n;
end;
$$;

create or replace function public.set_swimmer_dues_care_of(p_swimmer_ids uuid[], p_care_of text)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_clubs uuid[];
  v_club uuid;
  v_n integer;
  v_care text := nullif(trim(regexp_replace(coalesce(p_care_of, ''), '\s+', ' ', 'g')), '');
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
  v_club := v_clubs[1];
  if not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can set fees.' using errcode = '42501';
  end if;
  if v_care is null or length(v_care) > 80 then
    raise exception 'Type who covers them (up to 80 letters).';
  end if;
  insert into public.dues_swimmer_fees (swimmer_id, club_id, fee_type_id, custom_fee, care_of, updated_by)
  select x, v_club, null, 0, v_care, auth.uid() from unnest(p_swimmer_ids) x
  on conflict (swimmer_id) do update
     set fee_type_id = null, custom_fee = 0, care_of = excluded.care_of,
         updated_at = now(), updated_by = auth.uid();
  get diagnostics v_n = row_count;
  delete from public.dues_holds where swimmer_id = any (p_swimmer_ids);
  perform public.write_audit(v_club, 'dues_swimmer_fee_changed',
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'care_of', v_care));
  return v_n;
end;
$$;

-- ---------- 3. Who may call what ----------------------------------------

revoke execute on function public.set_dues_hold(uuid[], date, date) from public, anon;
revoke execute on function public.dues_fee_types_get(uuid) from public, anon;
revoke execute on function public.save_dues_fee_type(uuid, uuid, text, numeric, integer[]) from public, anon;
grant execute on function public.dues_fee_types_get(uuid) to authenticated;
grant execute on function public.save_dues_fee_type(uuid, uuid, text, numeric, integer[]) to authenticated;
revoke execute on function public.send_dues_reminders(date) from public, anon, authenticated;
revoke execute on function public.child_dues_status(uuid) from public, anon;
revoke execute on function public.dues_list(uuid, date) from public, anon;
revoke execute on function public.set_swimmer_dues_fee(uuid[], uuid, numeric) from public, anon;
revoke execute on function public.set_swimmer_dues_care_of(uuid[], text) from public, anon;
grant execute on function public.set_dues_hold(uuid[], date, date) to authenticated;
grant execute on function public.child_dues_status(uuid) to authenticated;
grant execute on function public.dues_list(uuid, date) to authenticated;
grant execute on function public.set_swimmer_dues_fee(uuid[], uuid, numeric) to authenticated;
grant execute on function public.set_swimmer_dues_care_of(uuid[], text) to authenticated;
