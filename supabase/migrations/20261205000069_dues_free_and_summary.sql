-- =====================================================================
-- SwimHQ update: free / "care of" swimmers, and dues summaries
-- =====================================================================
-- Plain-English summary:
--   * A swimmer (or a whole group, from the Dues list) can be marked
--     Free, or "Care of ___" (someone else covers them, like a sponsor
--     or the school). Their family pays nothing and gets no reminders.
--     The parent's card says "Free" or "Care of ___".
--   * Payment summary for the Team Dashboard: how many have paid this
--     month. Every coach sees the counts; only the head coach and
--     secretaries (and school admins) see the peso amounts.
--   * The same summary for each club on the school dashboard.
--   * Swimmers still can't see any amount.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- 1. "Care of" -----------------------------------------------

alter table public.dues_swimmer_fees add column if not exists care_of text;
alter table public.dues_swimmer_fees drop constraint if exists dues_swimmer_fees_care_of_check;
alter table public.dues_swimmer_fees add constraint dues_swimmer_fees_care_of_check
  check (care_of is null or (custom_fee = 0 and length(care_of) between 1 and 80));

-- A named fee, a special amount (0 = free), or back to the club fee.
-- Same as before, but it also clears any "care of".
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
  perform public.write_audit(v_club, 'dues_swimmer_fee_changed',
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'fee_type', p_fee_type_id,
                       'custom_fee', round(p_custom_fee, 2)));
  return v_n;
end;
$$;

-- "Care of ___": someone else covers these swimmers. They pay 0.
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
  perform public.write_audit(v_club, 'dues_swimmer_fee_changed',
    jsonb_build_object('swimmers', to_jsonb(p_swimmer_ids), 'care_of', v_care));
  return v_n;
end;
$$;

-- How a swimmer's fee is described on the Dues list.
create or replace function public.dues_fee_label(p_custom numeric, p_care_of text, p_type_name text)
returns text language sql immutable as $$
  select case when p_care_of is not null then 'Care of ' || p_care_of
              when p_custom = 0 then 'Free'
              when p_custom is not null then 'Special amount'
              else p_type_name end
$$;

-- The Dues list, with Free / Care of labels.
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
           coalesce(sf.custom_fee, ft.monthly_fee, d.monthly_fee),
           public.dues_fee_label(sf.custom_fee, sf.care_of, ft.name)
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

-- A parent's view of one child. A child who pays nothing now gets a row
-- too (fee 0), so the card can say "Free" or "Care of ___".
drop function if exists public.child_dues_status(uuid);
create function public.child_dues_status(p_swimmer_id uuid)
returns table (month date, due_date date, monthly_fee numeric, paid boolean, care_of text)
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
           greatest(coalesce(sf.custom_fee, ft.monthly_fee, d.monthly_fee), 0),
           exists (select 1 from public.dues_payments p
                    where p.swimmer_id = p_swimmer_id and p.month = v_month),
           sf.care_of
      from public.dues_settings d
      left join public.dues_swimmer_fees sf on sf.swimmer_id = p_swimmer_id
      left join public.dues_fee_types ft on ft.id = sf.fee_type_id
     where d.club_id = v_club and d.enabled and d.start_month <= v_month;
end;
$$;

-- ---------- 2. Summaries -----------------------------------------------

-- One club's numbers for a month. Internal: the two functions below
-- check who is asking.
create or replace function public.dues_club_counts(p_club_id uuid, p_month date)
returns table (owing integer, paid integer, free integer, expected numeric, collected numeric)
language sql stable security definer set search_path = public as $$
  with fees as (
    select s.id,
           coalesce(sf.custom_fee, ft.monthly_fee, d.monthly_fee) as fee,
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

-- The Team Dashboard card. Any coach of the club sees the counts; the
-- peso amounts only go to the head coach, secretaries and school admins.
-- No row when the club has no monthly fee.
create or replace function public.dues_summary(p_club_id uuid, p_month date)
returns table (month date, due_date date, started boolean, owing integer, paid integer,
               free integer, expected numeric, collected numeric)
language plpgsql stable security definer set search_path = public as $$
declare
  v_month date := date_trunc('month', p_month)::date;
  v_money boolean;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches can see the dues summary.' using errcode = '42501';
  end if;
  v_money := public.can_manage_dues(p_club_id);
  return query
    select v_month, public.dues_due_date(v_month, d.due_day), d.start_month <= v_month,
           c.owing, c.paid, c.free,
           case when v_money then c.expected end,
           case when v_money then c.collected end
      from public.dues_settings d
      cross join public.dues_club_counts(p_club_id, v_month) c
     where d.club_id = p_club_id and d.enabled;
end;
$$;

-- The school dashboard: one row per club in the school.
create or replace function public.school_dues_summary(p_school_id uuid, p_month date)
returns table (club_id uuid, club_name text, has_dues boolean, owing integer, paid integer,
               free integer, expected numeric, collected numeric)
language plpgsql stable security definer set search_path = public as $$
declare
  v_month date := date_trunc('month', p_month)::date;
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only school admins can see this.' using errcode = '42501';
  end if;
  return query
    select cl.id, cl.name,
           d.club_id is not null and d.enabled and d.start_month <= v_month,
           c.owing, c.paid, c.free, c.expected, c.collected
      from public.clubs cl
      left join public.dues_settings d on d.club_id = cl.id
      cross join lateral public.dues_club_counts(cl.id, v_month) c
     where cl.school_id = p_school_id
     order by lower(cl.name);
end;
$$;

-- ---------- 3. Who may call what ----------------------------------------

revoke execute on function public.set_swimmer_dues_fee(uuid[], uuid, numeric) from public, anon;
revoke execute on function public.set_swimmer_dues_care_of(uuid[], text) from public, anon;
revoke execute on function public.child_dues_status(uuid) from public, anon;
revoke execute on function public.dues_list(uuid, date) from public, anon;
revoke execute on function public.dues_summary(uuid, date) from public, anon;
revoke execute on function public.school_dues_summary(uuid, date) from public, anon;
revoke execute on function public.dues_fee_label(numeric, text, text) from public, anon, authenticated;
grant execute on function public.set_swimmer_dues_fee(uuid[], uuid, numeric) to authenticated;
grant execute on function public.set_swimmer_dues_care_of(uuid[], text) to authenticated;
grant execute on function public.child_dues_status(uuid) to authenticated;
grant execute on function public.dues_list(uuid, date) to authenticated;
grant execute on function public.dues_summary(uuid, date) to authenticated;
grant execute on function public.school_dues_summary(uuid, date) to authenticated;
