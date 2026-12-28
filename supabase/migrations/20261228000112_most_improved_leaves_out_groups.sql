-- =====================================================================
-- SwimHQ update: Alumni / Masters aren't on the Most improved leaderboard
-- =====================================================================
-- Plain-English summary:
--   Swimmers in a group ticked "Leave out of rankings" (for example
--   Alumni / Masters) no longer show on the Most improved leaderboard, and
--   the swimmers below them move up. The attendance leaderboard already
--   works this way.
--
--   Their times and seed times are not touched, so their points still show
--   in the meet reports, and they stay in the Hall of Fame.
--
-- Run this once in the Supabase SQL Editor, after the file ending in
-- saved_club_lists.sql. Running it again is safe. It is all or nothing:
-- if any line fails, nothing changes.
-- (If you ever run saved_club_lists.sql again, run this one after it.)
-- =====================================================================

begin;

-- Same sums as before; only the group check near the end is new.
create or replace function public.work_out_season_improvement(p_club_id uuid, p_year integer, p_names boolean)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               points numeric, meets integer, improved_swims integer)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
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
       -- groups left out of rankings (e.g. Alumni / Masters) aren't listed
       and not coalesce(g.left_out_of_attendance, false)
  )
  select r.place,
         case when p_names then r.swimmer_id end,
         case when p_names then trim(r.first_name) || ' ' || trim(r.last_name) end,
         case when p_names then r.group_name end,
         r.gender,
         r.points, r.meets, r.improved_swims
    from ranked r
   order by r.place, case when p_names then r.last_name end, case when p_names then r.first_name end,
            r.swimmer_id;
end;
$$;

revoke execute on function public.work_out_season_improvement(uuid, integer, boolean) from public, anon, authenticated;

-- Throw away the saved copies, so the next person who opens a leaderboard
-- gets the new list. (This stops with an error, and changes nothing, if
-- saved_club_lists.sql hasn't been run yet.)
delete from public.club_saved_lists where true;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when pg_get_functiondef('public.work_out_season_improvement(uuid, integer, boolean)'::regprocedure)
                 like '%left_out_of_attendance%'
             and not has_function_privilege('authenticated', 'public.work_out_season_improvement(uuid, integer, boolean)', 'execute')
            then 'Most improved now leaves out Alumni / Masters'
            else 'Something is missing - send a screenshot to Claude' end as result;
