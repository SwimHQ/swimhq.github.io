-- =====================================================================
-- SwimHQ update: season leaderboards
-- =====================================================================
-- Plain-English summary:
--   * Two leaderboards for one season (Jan 1 to Dec 31), shown to
--     coaches, swimmers and parents:
--       1. Best attendance (on time): Present and Competition count;
--          Late, Early-Up and Did not finish count as 0; Excused marks
--          are left out. A swimmer needs at least half as many marked
--          sessions as the middle swimmer to be ranked, so 1 of 1 = 100%
--          doesn't top the list.
--       2. Most improved (Miguel's rule): at every meet this season,
--          each event earns (seed time - finals time) / event length
--          coefficient, rounded to 2 decimals. The coefficient is the
--          distance / 100: 50m = 0.5, 100m = 1, 200m = 2, 400m = 4,
--          800m = 8, 1500m = 15. Times are in seconds.
--          The seed time is read from the Hy-Tek results PDF. When a time
--          has no seed (typed in by hand, or uploaded before this update),
--          the swimmer's best time before that meet is used instead.
--          NT (no earlier time) or a slower swim earns 0. Heats and
--          finals at one meet count once (the faster swim). Only official
--          times (entered or uploaded by coaches) count.
--   * Only current swimmers are listed. Swimmers in groups that are left
--     out of attendance rankings (e.g. Alumni) aren't in the attendance
--     board.
--   * Same score = same place, and the next place isn't skipped: 1, 2, 2, 3.
--   * Coaches can hide the names (for an end-of-season awards reveal).
--     While hidden, swimmers and parents see the places and scores but
--     no names. Coaches still get the names.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- The seed (entry) time printed in the results, in hundredths. Empty when
-- the results had none (NT) or the time was typed in by hand.
alter table public.swim_results add column if not exists seed_cs integer
  check (seed_cs is null or (seed_cs > 0 and seed_cs < 360000));

-- After a Hy-Tek upload, the app saves the seed times it read. It also
-- fills seeds for times saved before (uploading an old PDF again gives
-- its seeds to the times already in the app). Seeds already saved stay.
create or replace function public.set_seed_times(
  p_club_id   uuid,
  p_swim_date date,
  p_end_date  date,
  p_rows      jsonb
)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_row jsonb;
  v_count integer := 0;
  v_n integer;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches of this club can upload results.' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) is distinct from 'array' then
    return 0;
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    continue when coalesce((v_row->>'seed_cs')::integer, 0) <= 0
              or (v_row->>'seed_cs')::integer >= 360000;
    update public.swim_results r
       set seed_cs = (v_row->>'seed_cs')::integer
     where r.club_id = p_club_id
       and r.swimmer_id = (v_row->>'swimmer_id')::uuid
       and r.course::text = v_row->>'course'
       and r.stroke::text = v_row->>'stroke'
       and r.distance = (v_row->>'distance')::integer
       and r.time_cs = (v_row->>'time_cs')::integer
       and r.swim_date <= coalesce(p_end_date, p_swim_date)
       and coalesce(r.end_date, r.swim_date) >= p_swim_date
       and r.seed_cs is null;
    get diagnostics v_n = row_count;
    v_count := v_count + v_n;
  end loop;
  return v_count;
end;
$$;

-- Whether names are hidden on the leaderboards. Only changed through
-- set_leaderboard_names_hidden below.
alter table public.clubs add column if not exists leaderboard_names_hidden boolean not null default false;

create or replace function public.set_leaderboard_names_hidden(p_club_id uuid, p_hidden boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches can hide or show leaderboard names.' using errcode = '42501';
  end if;
  update public.clubs set leaderboard_names_hidden = coalesce(p_hidden, false) where id = p_club_id;
  insert into public.audit_log (club_id, actor_id, action, details)
  values (p_club_id, auth.uid(),
          case when p_hidden then 'leaderboard_names_hidden' else 'leaderboard_names_shown' end,
          '{}'::jsonb);
end;
$$;

-- Names show for coaches and the superadmin, or when names aren't hidden.
create or replace function public.leaderboard_shows_names(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_coach(p_club_id) or public.is_superadmin()
         or not coalesce((select leaderboard_names_hidden from public.clubs where id = p_club_id), false)
$$;

-- ---------- 1. Best attendance (on time) ------------------------------

create or replace function public.season_attendance_leaderboard(p_club_id uuid, p_year integer)
returns table (
  place        integer,
  swimmer_id   uuid,    -- empty while names are hidden (families only)
  swimmer_name text,    -- empty while names are hidden (families only)
  group_name   text,    -- empty while names are hidden (families only)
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
    select m.*, sw.first_name, sw.last_name, g.name as group_name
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
  -- Each swimmer's best in each event at each meet (heats and finals at
  -- one meet count once).
  meet_best as (
    select swimmer_id, course, stroke, distance, meet_name, swim_date,
           min(time_cs) as time_cs,
           -- the seed is the slowest first column (a finals line may show
           -- the prelim time there instead)
           max(seed_cs) as seed_cs
      from swims
     group by swimmer_id, course, stroke, distance, meet_name, swim_date
  ),
  season_swims as (
    select m.*,
           (select min(o.time_cs) from swims o
             where o.swimmer_id = m.swimmer_id and o.course = m.course
               and o.stroke = m.stroke and o.distance = m.distance
               and o.swim_date < m.swim_date) as old_best
      from meet_best m
     where m.swim_date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)
  ),
  totals as (
    select swimmer_id,
           coalesce(sum(event_points), 0) as points,
           count(distinct (meet_name, swim_date))::integer as meets,
           (count(*) filter (where event_points > 0))::integer as improved_swims
      from (
        -- (seed - finals) in seconds / (distance / 100) = hundredths / distance
        select x.*,
               round(greatest(0, coalesce(x.seed_cs, x.old_best) - x.time_cs)::numeric
                     / x.distance, 2) as event_points
          from season_swims x
      ) p
     group by swimmer_id
  ),
  ranked as (
    select t.*, sw.first_name, sw.last_name, g.name as group_name,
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
         r.points, r.meets, r.improved_swims
    from ranked r
   order by r.place, case when v_names then r.last_name end, case when v_names then r.first_name end,
            r.swimmer_id;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.leaderboard_shows_names(uuid) from public, anon, authenticated;
revoke execute on function public.set_seed_times(uuid, date, date, jsonb) from public, anon;
grant execute on function public.set_seed_times(uuid, date, date, jsonb) to authenticated;
revoke execute on function public.set_leaderboard_names_hidden(uuid, boolean) from public, anon;
revoke execute on function public.season_attendance_leaderboard(uuid, integer) from public, anon;
revoke execute on function public.season_improvement_leaderboard(uuid, integer) from public, anon;
grant execute on function public.set_leaderboard_names_hidden(uuid, boolean) to authenticated;
grant execute on function public.season_attendance_leaderboard(uuid, integer) to authenticated;
grant execute on function public.season_improvement_leaderboard(uuid, integer) to authenticated;
