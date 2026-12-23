-- =====================================================================
-- SwimHQ update: extra sessions count as half, and only if they come
-- =====================================================================
-- Plain-English summary:
--   "Extra sessions" are the ones set to "Some swimmers" on a group's
--   schedule (e.g. varsity AM). They are optional, so from now on:
--   * Came to an extra session: it adds 0.5 to the sessions attended and
--     0.5 to the total. Example: 8 of 10 normal sessions plus 2 extra
--     ones = 9 of 11 (82%).
--   * Didn't come: it isn't counted at all.
--   * Late, Early-Up or Did not finish at an extra session still counts
--     as coming (0.5 of 0.5). On the "on time" leaderboard those are left
--     out, so an optional session never lowers anyone's percentage.
--   This changes every attendance percentage: swimmer pages, the coach's
--   summary, the season leaderboard and the school dashboard. Sessions
--   already marked are counted the new way too. No marks are changed.
--
-- Run this once in the Supabase SQL Editor, AFTER the file ending in
-- club_in_many_schools.sql (it stops with a message if that one is
-- missing). Running it again is safe.
-- =====================================================================

-- Three of the functions below also have the "several organizations"
-- rules, which need that update's helpers.
do $$
begin
  if to_regprocedure('public.school_club_ids(uuid)') is null
     or to_regprocedure('public.is_school_viewer_of_club(uuid)') is null then
    raise exception 'Run the file ending in club_in_many_schools.sql first, then run this one again.';
  end if;
end;
$$;

-- Was a weekly session "some swimmers only" on this day? The two dates
-- are the weekly session's selected_from and selected_until.
create or replace function public.is_extra_day(p_day date, p_from date, p_until date)
returns boolean language sql immutable as $$
  select coalesce(p_day >= p_from and (p_until is null or p_day <= p_until), false)
$$;
revoke execute on function public.is_extra_day(date, date, date) from public, anon, authenticated;

-- The lists of columns change, so the old versions are removed first.
drop function if exists public.swimmer_attendance(uuid, date, date);
drop function if exists public.club_attendance_summary(uuid, date, date);
drop function if exists public.swimmer_schedule(uuid, date, date);
drop function if exists public.season_attendance_leaderboard(uuid, integer);

-- One swimmer's marks. Absent at an extra session is left out.
create function public.swimmer_attendance(p_swimmer_id uuid, p_from date, p_to date)
returns table (
  session_id     uuid,
  session_date   date,
  start_time     time,
  end_time       time,
  label          text,
  group_name     text,
  status         text,
  excuse_reason  text,
  note           text,
  is_extra       boolean -- an extra (optional) session: counts as half
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_club uuid;
  v_coach boolean;
  v_viewer boolean;  -- an admin of an organization that can only view
  v_family boolean;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id;
  v_viewer := public.is_school_viewer_of_club(v_club);
  if v_club is null or not (public.can_see_swimmer(p_swimmer_id) or public.is_superadmin() or v_viewer) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  -- Teammates can see each other's records, but not each other's attendance.
  v_coach := public.is_coach(v_club) or public.is_superadmin();
  v_family := public.is_self_or_parent_of(p_swimmer_id);
  if not (v_coach or v_family or v_viewer) then
    raise exception 'You can only see your own attendance.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select s.id, s.session_date, s.start_time, s.end_time, s.label, g.name,
         a.status::text, case when v_coach or v_family then a.excuse_reason::text end,
         case when v_coach then a.note end,
         public.is_extra_day(s.session_date, w.selected_from, w.selected_until)
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  left join public.weekly_sessions w on w.id = s.weekly_session_id
  where a.swimmer_id = p_swimmer_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or not public.is_extra_day(s.session_date, w.selected_from, w.selected_until))
  order by s.session_date desc, s.start_time desc;
end;
$$;

-- The coach attendance summary: marks at extra sessions come on their own
-- line (is_extra), so the app can count them as half.
create function public.club_attendance_summary(p_club_id uuid, p_from date, p_to date)
returns table (
  swimmer_id        uuid,
  first_name        text,
  last_name         text,
  swimmer_status    text,
  current_group_id  uuid,
  current_group_name text,
  current_group_level integer,
  current_group_colour text,
  group_id          uuid,   -- the group the sessions belonged to
  group_name        text,
  group_level       integer,
  group_colour      text,
  present           integer,
  late              integer,
  early_up          integer,
  dnf               integer,
  absent            integer,
  excused           integer,
  group_left_out    boolean,  -- the session's group is left out
  current_group_left_out boolean, -- the swimmer's group is left out
  competition       integer,
  is_extra          boolean   -- these are the marks at extra sessions
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select sw.id, sw.first_name, sw.last_name, sw.status::text, sw.current_group_id,
         cg.name, cg.level, cg.colour,
         g.id, g.name, g.level, g.colour,
         (count(*) filter (where a.status = 'present'))::integer,
         (count(*) filter (where a.status = 'late'))::integer,
         (count(*) filter (where a.status = 'early_up'))::integer,
         (count(*) filter (where a.status = 'dnf'))::integer,
         (count(*) filter (where a.status = 'absent'))::integer,
         (count(*) filter (where a.status = 'excused'))::integer,
         g.left_out_of_attendance,
         coalesce(cg.left_out_of_attendance, false),
         (count(*) filter (where a.status::text = 'competition'))::integer,
         x.is_extra
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  left join public.weekly_sessions w on w.id = s.weekly_session_id
  cross join lateral (select public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra) x
  join public.swimmers sw on sw.id = a.swimmer_id
  left join public.groups cg on cg.id = sw.current_group_id
  where a.club_id = p_club_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or not x.is_extra)
  group by sw.id, g.id, cg.id, x.is_extra
  order by g.level desc, g.name, sw.last_name, sw.first_name, x.is_extra;
end;
$$;

-- A swimmer's training list, now saying which sessions are extra.
create function public.swimmer_schedule(p_swimmer_id uuid, p_from date, p_to date)
returns table (
  session_date  date,
  group_id      uuid,
  group_name    text,
  session_id    uuid,
  start_time    time,
  end_time      time,
  label         text,
  venue         text,
  status        text,   -- 'scheduled', 'cancelled' or 'rest'
  note          text,   -- cancel reason or rest day title
  session_notes text,   -- the coach's notes for the session
  is_extra      boolean -- an extra (optional) session
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.can_see_swimmer(p_swimmer_id) or public.is_superadmin()) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 120 then
    raise exception 'Pick a range of up to 120 days.';
  end if;

  return query
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ), in_group as (
    select days.day,
           (select m.to_group_id from public.group_moves m
             where m.swimmer_id = p_swimmer_id
               and m.status in ('done', 'scheduled')
               and m.effective_date <= days.day
             order by m.effective_date desc, m.recorded_at desc
             limit 1) as group_id
    from days
  ), with_sessions as (
    select ig.day, ig.group_id, g.name as group_name, s.id as session_id,
           s.start_time, s.end_time, s.label, s.venue, s.status::text as status,
           coalesce(s.cancel_reason, r.title,
                    case r.kind when 'break' then 'Break' when 'rest_day' then 'Rest day' end) as note,
           s.notes as session_notes,
           public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra
    from in_group ig
    join public.groups g on g.id = ig.group_id
    join public.sessions s on s.group_id = ig.group_id and s.session_date = ig.day
    left join public.rest_days r on r.id = s.rest_day_id
    left join public.weekly_sessions w on w.id = s.weekly_session_id
    where public.expected_at_session(s.id, p_swimmer_id)
  ), guest_sessions as (
    -- Sessions of other groups this swimmer is ticked for.
    select s.session_date as day, s.group_id, g.name as group_name, s.id as session_id,
           s.start_time, s.end_time, s.label, s.venue, s.status::text as status,
           coalesce(s.cancel_reason, r.title,
                    case r.kind when 'break' then 'Break' when 'rest_day' then 'Rest day' end) as note,
           s.notes as session_notes,
           public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra
    from public.weekly_session_swimmers x
    join public.sessions s on s.weekly_session_id = x.weekly_session_id
    join public.groups g on g.id = s.group_id
    left join public.rest_days r on r.id = s.rest_day_id
    left join public.weekly_sessions w on w.id = s.weekly_session_id
    left join in_group ig on ig.day = s.session_date
    where x.swimmer_id = p_swimmer_id
      and s.session_date between p_from and p_to
      and s.group_id is distinct from ig.group_id
      and public.ticked_at_session(s.id, p_swimmer_id)
  ), all_sessions as (
    select * from with_sessions
    union
    select * from guest_sessions
  ), rest_only as (
    select ig.day, ig.group_id, g.name, null::uuid, null::time, null::time, null::text, null::text,
           'rest'::text,
           coalesce(r.title, case r.kind when 'break' then 'Break' else 'Rest day' end),
           null::text, false
    from in_group ig
    join public.groups g on g.id = ig.group_id
    join lateral (
      select * from public.rest_days rd
      where rd.club_id = g.club_id
        and (rd.group_id is null or rd.group_id = ig.group_id)
        and ig.day between rd.start_date and rd.end_date
      order by rd.created_at limit 1
    ) r on true
    where not exists (select 1 from all_sessions ws where ws.day = ig.day)
  )
  select * from all_sessions
  union all
  select * from rest_only
  order by 1, 5 nulls first;
end;
$$;

-- The season's on-time leaderboard.
create function public.season_attendance_leaderboard(p_club_id uuid, p_year integer)
returns table (
  place        integer,
  swimmer_id   uuid,    -- empty while names are hidden (families only)
  swimmer_name text,    -- empty while names are hidden (families only)
  group_name   text,    -- empty while names are hidden (families only)
  gender       text,    -- male or female, for the Boys / Girls switch
  on_time      numeric, -- Present + Competition (extra sessions 0.5 each)
  counted      numeric, -- sessions that count (all but Excused; extra ones 0.5)
  percent      numeric  -- on_time / counted * 100, 1 decimal
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_names boolean;
begin
  perform public.require_signed_in();
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its leaderboards.' using errcode = '42501';
  end if;
  v_names := public.leaderboard_shows_names(p_club_id);

  return query
  with marks as (
    select a.swimmer_id,
           coalesce(sum(x.worth) filter (where a.status::text in ('present', 'competition')), 0) as on_time,
           coalesce(sum(x.worth), 0) as counted,
           count(*) as marks
      from public.attendance a
      join public.sessions s on s.id = a.session_id
      left join public.weekly_sessions w on w.id = s.weekly_session_id
      cross join lateral (
        select public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra,
               case when public.is_extra_day(s.session_date, w.selected_from, w.selected_until)
                    then 0.5 else 1 end as worth
      ) x
     where a.club_id = p_club_id
       and s.session_date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)
       and a.status <> 'excused'
       -- an extra session only counts if they came on time: it's optional,
       -- so it can never lower anyone's percentage
       and (not x.is_extra or a.status::text in ('present', 'competition'))
     group by a.swimmer_id
  ),
  current_swimmers as (
    select m.*, sw.first_name, sw.last_name, sw.gender::text as gender, g.name as group_name
      from marks m
      join public.swimmers sw on sw.id = m.swimmer_id and sw.club_id = p_club_id
      left join public.groups g on g.id = sw.current_group_id
     where sw.status = 'active'
       and not coalesce(g.left_out_of_attendance, false)
       and m.counted > 0
  ),
  -- Fewest marks to be ranked: half of the middle swimmer's, at least 1.
  enough as (
    select greatest(1, floor(coalesce(
             percentile_disc(0.5) within group (order by marks), 0) / 2))::integer as min_marks
      from current_swimmers
  ),
  scored as (
    select c.*, round(c.on_time * 100.0 / c.counted, 1) as percent
      from current_swimmers c, enough e
     where c.marks >= e.min_marks
  ),
  ranked as (
    -- Same % : more on-time sessions ranks higher (more proof).
    select s.*, dense_rank() over (order by s.percent desc, s.on_time desc)::integer as place
      from scored s
  )
  select r.place,
         case when v_names then r.swimmer_id end,
         case when v_names then trim(r.first_name) || ' ' || trim(r.last_name) end,
         case when v_names then r.group_name end,
         r.gender,
         r.on_time, r.counted, r.percent
    from ranked r
   order by r.place, case when v_names then r.last_name end, case when v_names then r.first_name end,
            r.swimmer_id;
end;
$$;

-- The school dashboard.
create or replace function public.school_club_stats(p_school_id uuid, p_from date, p_to date)
returns table (
  club_id        uuid,
  club_name      text,
  club_status    text,
  swimmers       integer,  -- active swimmers today
  groups         integer,  -- groups not archived
  coaches        integer,  -- head + assistant coaches
  sessions       integer,  -- sessions held in the range (not cancelled)
  marks          integer,  -- attendance marks that count (not Excused)
  attendance_pct numeric,  -- Present/Competition = 1, Late/Early-Up/DNF = 1/2; extra sessions half
  pb_swims       integer,  -- swims in the range faster than the old best
  pb_swimmers    integer,  -- swimmers with at least one of those
  avg_drop_pct   numeric   -- average % faster on those swims
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only the school''s admins can see this.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  with clubs as (
    select c.id, c.name, c.status::text as status
      from public.clubs c where c.id in (select public.school_club_ids(p_school_id))
  ),
  marks as (
    select a.club_id,
           count(*) filter (where a.status <> 'excused') as counted,
           -- An extra session they came to adds half to both sides.
           sum(case when x.is_extra then 0.5 else 1 end) filter (where a.status <> 'excused') as out_of,
           sum(case when x.is_extra then 0.5
                    when a.status::text in ('present', 'competition') then 1.0
                    when a.status::text in ('late', 'early_up', 'dnf') then 0.5
                    else 0 end) filter (where a.status <> 'excused') as score
      from public.attendance a
      join public.sessions s on s.id = a.session_id
      join public.groups g on g.id = s.group_id
      left join public.weekly_sessions w on w.id = s.weekly_session_id
      cross join lateral (select public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra) x
     where a.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and not g.left_out_of_attendance
       and (a.status <> 'absent' or not x.is_extra)
     group by a.club_id
  ),
  held as (
    select s.club_id, count(*) as n
      from public.sessions s
     where s.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and s.status <> 'cancelled'
     group by s.club_id
  ),
  swims as (
    select r.club_id, r.swimmer_id, r.time_cs,
           (select min(o.time_cs) from public.swim_results o
             where o.swimmer_id = r.swimmer_id and o.course = r.course
               and o.stroke = r.stroke and o.distance = r.distance
               and o.swim_date < r.swim_date) as old_best
      from public.swim_results r
     where r.club_id in (select id from clubs)
       and r.swim_date between p_from and p_to
       and r.source <> 'transfer'  -- times copied over when a swimmer moved clubs
  ),
  pbs as (
    select club_id,
           count(*) as n,
           count(distinct swimmer_id) as people,
           avg((old_best - time_cs) * 100.0 / old_best) as drop
      from swims
     where old_best is not null and time_cs < old_best
     group by club_id
  )
  select c.id, c.name, c.status,
         (select count(*) from public.swimmers sw where sw.club_id = c.id and sw.status = 'active')::integer,
         (select count(*) from public.groups g where g.club_id = c.id and g.archived_at is null)::integer,
         (select count(*) from public.club_members m where m.club_id = c.id
            and m.role in ('head_coach', 'assistant_coach'))::integer,
         coalesce(h.n, 0)::integer,
         coalesce(m.counted, 0)::integer,
         case when coalesce(m.counted, 0) > 0 then round(m.score * 100.0 / m.out_of, 1) end,
         coalesce(p.n, 0)::integer,
         coalesce(p.people, 0)::integer,
         round(p.drop, 2)
    from clubs c
    left join marks m on m.club_id = c.id
    left join held h on h.club_id = c.id
    left join pbs p on p.club_id = c.id
   order by c.name;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.swimmer_attendance(uuid, date, date) from public, anon;
grant execute on function public.swimmer_attendance(uuid, date, date) to authenticated;
revoke execute on function public.club_attendance_summary(uuid, date, date) from public, anon;
grant execute on function public.club_attendance_summary(uuid, date, date) to authenticated;
revoke execute on function public.swimmer_schedule(uuid, date, date) from public, anon;
grant execute on function public.swimmer_schedule(uuid, date, date) to authenticated;
revoke execute on function public.season_attendance_leaderboard(uuid, integer) from public, anon;
grant execute on function public.season_attendance_leaderboard(uuid, integer) to authenticated;
revoke execute on function public.school_club_stats(uuid, date, date) from public, anon;
grant execute on function public.school_club_stats(uuid, date, date) to authenticated;
