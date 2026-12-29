-- =====================================================================
-- SwimHQ update: nobody is inactive in a month they came in
-- =====================================================================
-- Plain-English summary:
--   * A swimmer who came to a training or a meet in a month (Present, Late,
--     Early-Up, Did not finish or Competition) can't become inactive in that
--     month: not by hand, and not by the "missed too many days" rule.
--     Absent and Excused are not coming.
--   * If they have missed too many days by the end of the month, they
--     become inactive on the 1st of the next month. The whole month they
--     came in still counts in the attendance totals.
--   * Swimmers who are inactive now but came this month become active again
--     when you run this.
--
--   No marks are changed. Every rule is checked on the server.
-- Run this once in the Supabase SQL Editor, after inactive_swimmers.sql.
-- Running it again is safe. It is all or nothing: if any line fails,
-- nothing changes.
-- =====================================================================

begin;

do $guard$
begin
  if to_regclass('public.swimmer_breaks') is null then
    raise exception 'Run the file ending in inactive_swimmers.sql first, then this one again.';
  end if;
end
$guard$;

-- The first day they missed in a row, which can be in an earlier month
-- than the days that are left out of the totals (missed_from).
alter table public.swimmer_breaks add column if not exists streak_from date;

-- The last day a swimmer came, up to today.
create or replace function public.last_came(p_swimmer_id uuid)
returns date language sql stable security definer set search_path = public as $$
  select max(s.session_date)
    from public.attendance a
    join public.sessions s on s.id = a.session_id
   where a.swimmer_id = p_swimmer_id and public.came_to_training(a.status)
     and s.session_date <= public.club_today(a.club_id)
$$;

-- The 1st of the month after a day.
create or replace function public.month_after(p_day date)
returns date language sql immutable as $$
  select (date_trunc('month', p_day) + interval '1 month')::date
$$;

create or replace function public.came_this_month(p_swimmer_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select public.last_came(s.id) >= date_trunc('month', public.club_today(s.club_id))::date
                     from public.swimmers s where s.id = p_swimmer_id), false)
$$;

-- For the list where the head coach or a secretary ticks swimmers.
create or replace function public.swimmers_came_this_month(p_club_id uuid)
returns setof uuid language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can change this.' using errcode = '42501';
  end if;
  return query select s.id from public.swimmers s
    where s.club_id = p_club_id and s.status = 'active' and public.came_this_month(s.id);
end;
$$;

-- As before, and it now also ends a break when they turn out to have come
-- earlier in the month it started in.
create or replace function public.recheck_breaks(p_swimmer_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare
  b record;
begin
  for b in
    select x.id, x.club_id, x.swimmer_id, x.active_on, c.day
      from (select distinct on (swimmer_id) *,
                   least(coalesce(streak_from, missed_from),
                         date_trunc('month', inactive_on)::date) as look_from
              from public.swimmer_breaks
             where swimmer_id = any (p_swimmer_ids)
             order by swimmer_id, created_at desc) x
      cross join lateral (
        select min(s.session_date) as day
          from public.attendance a
          join public.sessions s on s.id = a.session_id
         where a.swimmer_id = x.swimmer_id and public.came_to_training(a.status)
           and s.session_date between x.look_from and public.club_today(x.club_id)
      ) c
     where not x.ended_by_coach and c.day is distinct from x.active_on
     order by x.swimmer_id
  loop
    update public.swimmer_breaks set active_on = b.day where id = b.id;
    perform public.break_to_dues(b.id);
    perform public.write_audit(b.club_id, 'swimmer_active_changed',
      jsonb_build_object('swimmer', b.swimmer_id, 'active', b.day is not null, 'automatic', true));
  end loop;
end;
$$;

-- As before, but not in a month they came in.
create or replace function public.work_out_absent_swimmers(p_club_id uuid, p_days integer)
returns table (swimmer_id uuid, missed_from date, reached_on date, missed integer)
language sql stable security definer set search_path = public as $$
  with today as (
    select public.club_today(p_club_id) as d
  ), taken as (
    -- Sessions with attendance. Competition marks are put in ahead of
    -- time for meets, so they don't mean it was taken.
    select s.id, s.group_id, s.session_date
      from public.sessions s
      cross join today t
      left join public.weekly_sessions w on w.id = s.weekly_session_id
     where s.club_id = p_club_id
       and s.session_date between t.d - 366 and t.d
       and s.status <> 'cancelled'
       and not public.is_extra_day(s.session_date, w.selected_from, w.selected_until)
       and exists (select 1 from public.attendance a
                    where a.session_id = s.id and a.status::text <> 'competition')
  ), people as (
    -- The count starts after the last day they came, or on the day a coach
    -- made them active again.
    select sw.id,
           greatest(sw.joined_on - 1, t.d - 367,
             (select max(s.session_date) from public.attendance a
                join public.sessions s on s.id = a.session_id
               where a.swimmer_id = sw.id and s.session_date <= t.d
                 and public.came_to_training(a.status)),
             (select max(b.active_on) - 1 from public.swimmer_breaks b
               where b.swimmer_id = sw.id)) as since
      from public.swimmers sw
      cross join today t
     where sw.club_id = p_club_id and sw.status = 'active'
       -- Nobody becomes inactive in a month they came in.
       and not public.came_this_month(sw.id)
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = sw.id and b.active_on is null)
  ), days as (
    select p.id, k.session_date as day
      from people p
      join taken k on k.session_date > p.since
      left join public.attendance a on a.session_id = k.id and a.swimmer_id = p.id
     where a.status = 'absent'
        or (a.id is null and public.swimmer_group_on(p.id, k.session_date) = k.group_id)
     group by p.id, k.session_date
  ), counted as (
    select d.id, d.day, row_number() over (partition by d.id order by d.day) as n,
           min(d.day) over (partition by d.id) as first_day,
           count(*) over (partition by d.id) as total
      from days d
     where not exists (select 1 from public.attendance a
                         join public.sessions s on s.id = a.session_id
                        where a.swimmer_id = d.id and s.session_date = d.day and a.status = 'excused')
  )
  select c.id, c.first_day, c.day, c.total::integer from counted c where c.n = p_days
$$;

create or replace function public.run_inactive_rule(p_club_id uuid default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  r record;
  m record;
  v_from date;
  v_break uuid;
  v_n integer := 0;
begin
  for r in
    select i.club_id, i.days from public.inactive_rules i
      join public.clubs c on c.id = i.club_id and c.status = 'approved'
     where p_club_id is null or i.club_id = p_club_id
  loop
    for m in select * from public.work_out_absent_swimmers(r.club_id, r.days) loop
      -- The month they last came in still counts in full.
      v_from := public.month_after(public.last_came(m.swimmer_id));
      insert into public.swimmer_breaks (swimmer_id, club_id, streak_from, missed_from, inactive_on, automatic, created_by, created_at)
      values (m.swimmer_id, r.club_id, m.missed_from,
              greatest(m.missed_from, v_from), greatest(m.reached_on + 1, v_from), true, auth.uid(), clock_timestamp())
      returning id into v_break;
      perform public.break_to_dues(v_break);
      perform public.write_audit(r.club_id, 'swimmer_active_changed',
        jsonb_build_object('swimmer', m.swimmer_id, 'active', false, 'automatic', true));
      v_n := v_n + 1;
    end loop;
  end loop;
  return v_n;
end;
$$;

create or replace function public.set_swimmer_active(p_swimmer_id uuid, p_active boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_today date;
  v_from date;
  v_break uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id for update;
  if v_club is null or not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can change this.' using errcode = '42501';
  end if;
  v_today := public.club_today(v_club);
  select id into v_break from public.swimmer_breaks where swimmer_id = p_swimmer_id and active_on is null;
  if p_active is null or p_active = (v_break is null) then
    return;  -- already so
  end if;
  if p_active then
    update public.swimmer_breaks set active_on = v_today, ended_by_coach = true where id = v_break;
  else
    if public.came_this_month(p_swimmer_id) then
      raise exception '% came to a training or meet this month, so they can''t be inactive before %.',
        (select first_name from public.swimmers where id = p_swimmer_id),
        to_char(public.month_after(v_today), 'FMDD FMMonth');
    end if;
    v_from := v_today;
    insert into public.swimmer_breaks (swimmer_id, club_id, missed_from, inactive_on, automatic, created_by, created_at)
    values (p_swimmer_id, v_club, v_from, v_from, false, auth.uid(), clock_timestamp()) returning id into v_break;
  end if;
  perform public.break_to_dues(v_break);
  perform public.write_audit(v_club, 'swimmer_active_changed',
    jsonb_build_object('swimmer', p_swimmer_id, 'active', p_active, 'automatic', false));
end;
$$;

revoke execute on function public.last_came(uuid) from public, anon, authenticated;
revoke execute on function public.month_after(date) from public, anon, authenticated;
revoke execute on function public.came_this_month(uuid) from public, anon, authenticated;
revoke execute on function public.swimmers_came_this_month(uuid) from public, anon;
grant execute on function public.swimmers_came_this_month(uuid) to authenticated;

-- Puts those who are inactive now under the new rule.
select public.nightly_inactive_check();

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.swimmers_came_this_month(uuid)', 'execute')
             and not has_function_privilege('authenticated', 'public.came_this_month(uuid)', 'execute')
            then 'Swimmers who came this month stay active'
            else 'Something is missing - send a screenshot to Claude' end as result;
