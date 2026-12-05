-- =====================================================================
-- SwimHQ update: different dues amounts, and "mark all as paid"
-- =====================================================================
-- Plain-English summary:
--   * Different amounts. The club fee stays the starting point. The head
--     coach or a secretary can make named fees (e.g. "Varsity" P2,000, "Xavier student"
--     P4,000, "Non-Xavier" P4,500) and put swimmers on them, many at a
--     time. A single swimmer can also get a special amount (sibling
--     discount, scholarship). A swimmer pays: their special amount if
--     they have one, otherwise their named fee, otherwise the club fee.
--     An amount of 0 means they don't pay dues (no reminders, nothing on
--     the parent's card).
--   * Parents with two children on different fees get one reminder with
--     the right total ("P8,000 for Ana (P4,500) and Ben (P3,500)").
--   * Swimmers still never see any amount.
--   * Secretaries can now set the club fee and reminders too, not only
--     the head coach.
--   * set_dues_paid_many() ticks (or unticks) many swimmers at once,
--     for the "Mark all shown as paid" button on the Dues list.
--     Same rules as ticking one swimmer: head coach, secretaries and the
--     club's school admins only, and all swimmers must be in one club.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

create or replace function public.set_dues_paid_many(p_swimmer_ids uuid[], p_month date, p_paid boolean)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_clubs uuid[];
  v_club uuid;
  v_month date := date_trunc('month', p_month)::date;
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
    raise exception 'Only the head coach or a secretary can mark dues paid.' using errcode = '42501';
  end if;
  if v_month is null or v_month > (date_trunc('month', public.club_today(v_club)) + interval '12 months')::date then
    raise exception 'Pick a month no more than a year ahead.';
  end if;
  if coalesce(p_paid, false) then
    insert into public.dues_payments (swimmer_id, club_id, month, marked_by)
    select x, v_club, v_month, auth.uid() from unnest(p_swimmer_ids) x
    on conflict (swimmer_id, month) do nothing;
  else
    delete from public.dues_payments where swimmer_id = any (p_swimmer_ids) and month = v_month;
  end if;
  get diagnostics v_n = row_count;
  perform public.write_audit(v_club, case when coalesce(p_paid, false) then 'dues_marked_paid'
                                          else 'dues_marked_unpaid' end,
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'month', v_month, 'changed', v_n));
  return v_n;
end;
$$;

revoke execute on function public.set_dues_paid_many(uuid[], date, boolean) from public, anon;
grant execute on function public.set_dues_paid_many(uuid[], date, boolean) to authenticated;

-- ---------- Dues reminders are an allowed kind of notification ---------
-- (Again, in case an older update file was run after the dues one.)

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  'dues'));

-- ---------- Secretaries can set the club fee too ----------------------

create or replace function public.dues_settings_get(p_club_id uuid)
returns table (monthly_fee numeric, due_day integer, remind_days_before integer,
               remind_days_after integer, remind_swimmers boolean, enabled boolean,
               start_month date, can_edit boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can see dues.' using errcode = '42501';
  end if;
  return query
    select d.monthly_fee, d.due_day, d.remind_days_before, d.remind_days_after,
           d.remind_swimmers, d.enabled, d.start_month, public.can_manage_dues(p_club_id)
      from public.dues_settings d where d.club_id = p_club_id;
end;
$$;

create or replace function public.save_dues_settings(
  p_club_id uuid, p_monthly_fee numeric, p_due_day integer,
  p_remind_days_before integer, p_remind_days_after integer,
  p_remind_swimmers boolean, p_enabled boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_today date;
  v_month date;
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can set the monthly fee.' using errcode = '42501';
  end if;
  if p_monthly_fee is null or p_monthly_fee <= 0 or p_monthly_fee >= 1000000 then
    raise exception 'Type a fee above zero.';
  end if;
  if p_due_day is null or p_due_day not between 1 and 31 then
    raise exception 'The due day must be from 1 to 31.';
  end if;
  v_today := public.club_today(p_club_id);
  v_month := date_trunc('month', v_today)::date;
  -- First time: start this month, unless this month's due day has passed.
  if v_today > public.dues_due_date(v_month, p_due_day) then
    v_month := (v_month + interval '1 month')::date;
  end if;
  insert into public.dues_settings as d
    (club_id, monthly_fee, due_day, remind_days_before, remind_days_after,
     remind_swimmers, enabled, start_month, updated_by)
  values (p_club_id, round(p_monthly_fee, 2), p_due_day,
          coalesce(p_remind_days_before, 3), coalesce(p_remind_days_after, 3),
          coalesce(p_remind_swimmers, false), coalesce(p_enabled, true), v_month, auth.uid())
  on conflict (club_id) do update
     set monthly_fee = excluded.monthly_fee, due_day = excluded.due_day,
         remind_days_before = excluded.remind_days_before,
         remind_days_after = excluded.remind_days_after,
         remind_swimmers = excluded.remind_swimmers, enabled = excluded.enabled,
         updated_at = now(), updated_by = auth.uid();
  perform public.write_audit(p_club_id, 'dues_settings_changed',
    jsonb_build_object('monthly_fee', round(p_monthly_fee, 2), 'due_day', p_due_day,
                       'remind_swimmers', coalesce(p_remind_swimmers, false),
                       'enabled', coalesce(p_enabled, true)));
end;
$$;

-- ---------- Different amounts ------------------------------------------

-- Named fees the head coach makes, like "Varsity P2,000",
-- "Xavier student P4,000", "Non-Xavier P4,500".
create table if not exists public.dues_fee_types (
  id           uuid primary key default gen_random_uuid(),
  club_id      uuid not null references public.clubs (id) on delete cascade,
  name         text not null check (length(trim(name)) between 1 and 60),
  monthly_fee  numeric(10, 2) not null check (monthly_fee >= 0 and monthly_fee < 1000000),
  created_at   timestamptz not null default now(),
  unique (id, club_id)
);
create unique index if not exists dues_fee_types_name on public.dues_fee_types (club_id, lower(trim(name)));

-- A swimmer's fee: one of the named fees, or a special amount of their
-- own. No row = the club fee.
create table if not exists public.dues_swimmer_fees (
  swimmer_id   uuid primary key,
  club_id      uuid not null,
  fee_type_id  uuid,
  custom_fee   numeric(10, 2) check (custom_fee >= 0 and custom_fee < 1000000),
  updated_at   timestamptz not null default now(),
  updated_by   uuid references auth.users (id) on delete set null,
  check ((fee_type_id is null) <> (custom_fee is null)),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade,
  -- Deleting a named fee puts its swimmers back on the club fee.
  foreign key (fee_type_id, club_id) references public.dues_fee_types (id, club_id) on delete cascade
);
create index if not exists dues_swimmer_fees_type_idx on public.dues_swimmer_fees (fee_type_id);

alter table public.dues_fee_types    enable row level security;
alter table public.dues_swimmer_fees enable row level security;
-- No policies: only the functions below read or change them.
revoke all on public.dues_fee_types, public.dues_swimmer_fees from public, anon, authenticated;

-- What one swimmer pays a month. Null when the club has no fee.
create or replace function public.dues_fee_for(p_swimmer_id uuid)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sf.custom_fee, ft.monthly_fee, d.monthly_fee)
    from public.swimmers s
    left join public.dues_settings d on d.club_id = s.club_id
    left join public.dues_swimmer_fees sf on sf.swimmer_id = s.id
    left join public.dues_fee_types ft on ft.id = sf.fee_type_id
   where s.id = p_swimmer_id
$$;
revoke execute on function public.dues_fee_for(uuid) from public, anon, authenticated;

-- The club's named fees, with how many swimmers are on each.
drop function if exists public.dues_fee_types_get(uuid);
create function public.dues_fee_types_get(p_club_id uuid)
returns table (id uuid, name text, monthly_fee numeric, swimmers integer)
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
            where f.fee_type_id = t.id)
      from public.dues_fee_types t
     where t.club_id = p_club_id
     order by t.monthly_fee, lower(t.name);
end;
$$;

-- Head coach or secretary: add a named fee (p_id null) or change one. Returns its id.
create or replace function public.save_dues_fee_type(p_club_id uuid, p_id uuid, p_name text, p_monthly_fee numeric)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_name text := trim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can set fees.' using errcode = '42501';
  end if;
  if v_name = '' or length(v_name) > 60 then
    raise exception 'Give the fee a short name, like Varsity.';
  end if;
  if p_monthly_fee is null or p_monthly_fee < 0 or p_monthly_fee >= 1000000 then
    raise exception 'Type an amount of zero or more.';
  end if;
  if exists (select 1 from public.dues_fee_types
              where club_id = p_club_id and lower(name) = lower(v_name)
                and id is distinct from p_id) then
    raise exception 'There is already a fee called %.', v_name;
  end if;
  if p_id is null then
    insert into public.dues_fee_types (club_id, name, monthly_fee)
    values (p_club_id, v_name, round(p_monthly_fee, 2)) returning id into v_id;
  else
    update public.dues_fee_types set name = v_name, monthly_fee = round(p_monthly_fee, 2)
     where id = p_id and club_id = p_club_id returning id into v_id;
    if v_id is null then
      raise exception 'That fee no longer exists.';
    end if;
  end if;
  perform public.write_audit(p_club_id, 'dues_fee_type_saved',
    jsonb_build_object('fee_type', v_id, 'name', v_name, 'monthly_fee', round(p_monthly_fee, 2)));
  return v_id;
end;
$$;

-- Head coach or secretary: delete a named fee. Its swimmers go back to the club fee.
create or replace function public.delete_dues_fee_type(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.dues_fee_types where id = p_id;
  if v_club is null or not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can set fees.' using errcode = '42501';
  end if;
  delete from public.dues_fee_types where id = p_id;
  perform public.write_audit(v_club, 'dues_fee_type_deleted', jsonb_build_object('fee_type', p_id));
end;
$$;

-- Head coach or secretary: put swimmers on a named fee, or give them a special
-- amount (0 = no dues). Both null = back to the club fee.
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
    insert into public.dues_swimmer_fees (swimmer_id, club_id, fee_type_id, custom_fee, updated_by)
    select x, v_club, p_fee_type_id, round(p_custom_fee, 2), auth.uid() from unnest(p_swimmer_ids) x
    on conflict (swimmer_id) do update
       set fee_type_id = excluded.fee_type_id, custom_fee = excluded.custom_fee,
           updated_at = now(), updated_by = auth.uid();
  end if;
  get diagnostics v_n = row_count;
  perform public.write_audit(v_club, 'dues_swimmer_fee_changed',
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'fee_type', p_fee_type_id,
                       'custom_fee', round(p_custom_fee, 2)));
  return v_n;
end;
$$;

-- The Dues list now also says what each swimmer pays.
drop function if exists public.dues_list(uuid, date);
create function public.dues_list(p_club_id uuid, p_month date)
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
           coalesce(sf.custom_fee, ft.monthly_fee, d.monthly_fee),
           -- null = the club fee
           case when sf.custom_fee is not null then 'Special amount' else ft.name end
      from public.swimmers s
      left join public.groups g on g.id = s.current_group_id
      left join public.dues_settings d on d.club_id = s.club_id
      left join public.dues_swimmer_fees sf on sf.swimmer_id = s.id
      left join public.dues_fee_types ft on ft.id = sf.fee_type_id
      left join public.dues_payments p on p.swimmer_id = s.id and p.month = v_month
      left join public.profiles pr on pr.id = p.marked_by
     where s.club_id = p_club_id
       and (s.status = 'active' or p.swimmer_id is not null)
     order by lower(s.last_name), lower(s.first_name);
end;
$$;

-- A parent's view of one child, with that child's own amount. Nothing
-- when the child doesn't pay dues (special amount 0).
drop function if exists public.child_dues_status(uuid);
create function public.child_dues_status(p_swimmer_id uuid)
returns table (month date, due_date date, monthly_fee numeric, paid boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v_club uuid;
  v_month date;
  v_fee numeric;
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
  v_fee := public.dues_fee_for(p_swimmer_id);
  if coalesce(v_fee, 0) <= 0 then
    return;
  end if;
  v_month := date_trunc('month', public.club_today(v_club))::date;
  return query
    select v_month, public.dues_due_date(v_month, d.due_day), v_fee,
           exists (select 1 from public.dues_payments p
                    where p.swimmer_id = p_swimmer_id and p.month = v_month)
      from public.dues_settings d
     where d.club_id = v_club and d.enabled and d.start_month <= v_month;
end;
$$;

-- Reminders with each child's own amount. Swimmers who pay 0 are left
-- out. Same timing as before.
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
    select s.id, s.first_name, s.user_id, coalesce(sf.custom_fee, ft.monthly_fee, c.monthly_fee)
      from public.swimmers s
      left join public.dues_swimmer_fees sf on sf.swimmer_id = s.id
      left join public.dues_fee_types ft on ft.id = sf.fee_type_id
     where s.club_id = c.club_id and s.status = 'active'
       and coalesce(sf.custom_fee, ft.monthly_fee, c.monthly_fee) > 0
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

revoke execute on function public.send_dues_reminders(date) from public, anon, authenticated;
revoke execute on function public.dues_fee_types_get(uuid) from public, anon;
revoke execute on function public.save_dues_fee_type(uuid, uuid, text, numeric) from public, anon;
revoke execute on function public.delete_dues_fee_type(uuid) from public, anon;
revoke execute on function public.set_swimmer_dues_fee(uuid[], uuid, numeric) from public, anon;
revoke execute on function public.dues_list(uuid, date) from public, anon;
revoke execute on function public.child_dues_status(uuid) from public, anon;
grant execute on function public.dues_fee_types_get(uuid) to authenticated;
grant execute on function public.save_dues_fee_type(uuid, uuid, text, numeric) to authenticated;
grant execute on function public.delete_dues_fee_type(uuid) to authenticated;
grant execute on function public.set_swimmer_dues_fee(uuid[], uuid, numeric) to authenticated;
grant execute on function public.dues_list(uuid, date) to authenticated;
grant execute on function public.child_dues_status(uuid) to authenticated;
