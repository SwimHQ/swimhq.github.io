-- =====================================================================
-- SwimHQ update: Boys / Girls switch on the season leaderboards
-- =====================================================================
-- Plain-English summary:
--   * The Attendance and Most improved leaderboards now also send each
--     swimmer's gender (male or female), so the app can show Boys only,
--     Girls only or Combined. The app ranks each list again on its own
--     (1, 2, 2, 3), so the top girl is 1st on the Girls list.
--   * Nothing else changes: same scores, same rules, and names stay
--     hidden from families while a coach has hidden them.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- The list of columns changes, so the old versions are removed first.
drop function if exists public.season_attendance_leaderboard(uuid, integer);
drop function if exists public.season_improvement_leaderboard(uuid, integer);

create or replace function public.season_attendance_leaderboard(p_club_id uuid, p_year integer)
returns table (
  place        integer,
  swimmer_id   uuid,    -- empty while names are hidden (families only)
  swimmer_name text,    -- empty while names are hidden (families only)
  group_name   text,    -- empty while names are hidden (families only)
  gender       text,    -- male or female, for the Boys / Girls switch
  on_time      integer, -- Present + Competition
  counted      integer, -- marks that count (all but Excused)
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
           count(*) filter (where a.status::text in ('present', 'competition')) as on_time,
           count(*) filter (where a.status <> 'excused') as counted
      from public.attendance a
      join public.sessions s on s.id = a.session_id
     where a.club_id = p_club_id
       and s.session_date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)
       -- an Absent mark only counts if the swimmer was expected that day
       and (a.status <> 'absent' or public.expected_at_session(s.id, a.swimmer_id))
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
             percentile_disc(0.5) within group (order by counted), 0) / 2))::integer as min_marks
      from current_swimmers
  ),
  scored as (
    select c.*, round(c.on_time * 100.0 / c.counted, 1) as percent
      from current_swimmers c, enough e
     where c.counted >= e.min_marks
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
         r.on_time::integer, r.counted::integer, r.percent
    from ranked r
   order by r.place, case when v_names then r.last_name end, case when v_names then r.first_name end,
            r.swimmer_id;
end;
$$;

-- ---------- 2. Most improved -----------------------------------------

create or replace function public.season_improvement_leaderboard(p_club_id uuid, p_year integer)
returns table (
  place         integer,
  swimmer_id    uuid,    -- empty while names are hidden (families only)
  swimmer_name  text,    -- empty while names are hidden (families only)
  group_name    text,    -- empty while names are hidden (families only)
  gender        text,    -- male or female, for the Boys / Girls switch
  points        numeric, -- total improvement points, 2 decimals
  meets         integer, -- meets swum this season
  improved_swims integer -- events where they beat their old best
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
  with swims as (
    -- Official times only: swim_results holds only coach-entered and
    -- uploaded times (parents' unofficial times are kept elsewhere).
    select r.swimmer_id, r.course, r.stroke, r.distance, r.time_cs, r.seed_cs,
           r.meet_name, r.swim_date
      from public.swim_results r
      join public.swimmers sw on sw.id = r.swimmer_id and sw.club_id = r.club_id
     where r.club_id = p_club_id
       and r.source in ('manual', 'import')
       and sw.status = 'active'
  ),
  season_swims as (
    select * from swims
     where swim_date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)
  ),
  totals as (
    select swimmer_id,
           coalesce(sum(event_points), 0) as points,
           count(distinct (meet_name, swim_date))::integer as meets,
           (count(*) filter (where event_points > 0))::integer as improved_swims
      from (
        -- Every swim (heats and finals each): (seed - time) in seconds /
        -- (distance / 100) = hundredths / distance. No seed or slower = 0.
        select x.*,
               round(greatest(0, coalesce(x.seed_cs - x.time_cs, 0))::numeric
                     / x.distance, 2) as event_points
          from season_swims x
      ) p
     group by swimmer_id
  ),
  ranked as (
    select t.*, sw.first_name, sw.last_name, sw.gender::text as gender, g.name as group_name,
           dense_rank() over (order by t.points desc)::integer as place
      from totals t
      join public.swimmers sw on sw.id = t.swimmer_id
      left join public.groups g on g.id = sw.current_group_id
     where t.points > 0
  )
  select r.place,
         case when v_names then r.swimmer_id end,
         case when v_names then trim(r.first_name) || ' ' || trim(r.last_name) end,
         case when v_names then r.group_name end,
         r.gender,
         r.points, r.meets, r.improved_swims
    from ranked r
   order by r.place, case when v_names then r.last_name end, case when v_names then r.first_name end,
            r.swimmer_id;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.season_attendance_leaderboard(uuid, integer) from public, anon;
revoke execute on function public.season_improvement_leaderboard(uuid, integer) from public, anon;
grant execute on function public.season_attendance_leaderboard(uuid, integer) to authenticated;
grant execute on function public.season_improvement_leaderboard(uuid, integer) to authenticated;
