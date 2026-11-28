-- =====================================================================
-- SwimHQ update: Team Records
-- =====================================================================
-- Plain-English summary:
--   * Team Records are the club's fastest times ever, for LCM and SCM,
--     separately for boys (Male) and girls (Female).
--   * For every event there is an all-time top 3, and a top 3 for each
--     single age. The age is how old the swimmer was on Dec 31 of the
--     year they swam the time.
--   * Each swimmer appears once per list, with their best time.
--   * Only times swum for this club count. For a swimmer who left the
--     club, times after the day they left don't count.
--   * Relays have their own all-time top 3 per event (boys, girls and
--     mixed), with the relay swimmers' names.
--   * Tied times share a place and the next place is not skipped:
--     1, 2, 2, 3.
--   * Everyone in the club can see Team Records: coaches, swimmers and
--     parents. Swimmers who left the club can't.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- Individual records. age is empty for the all-time list.
create or replace function public.team_records(p_club_id uuid)
returns table (
  course       text,
  stroke       text,
  distance     integer,
  gender       text,
  age          integer,
  place        integer,
  swimmer_id   uuid,
  swimmer_name text,
  time_cs      integer,
  meet_name    text,
  swim_date    date,
  end_date     date
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with swims as (
    select r.course::text as course, r.stroke::text as stroke, r.distance,
           s.gender::text as gender, r.swimmer_id,
           trim(s.first_name) || ' ' || trim(s.last_name) as swimmer_name,
           (extract(year from r.swim_date) - extract(year from s.birth_date))::integer as age,
           r.time_cs, r.meet_name, r.swim_date, r.end_date
      from public.swim_results r
      join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
     where r.club_id = p_club_id
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best_ever as (
    select distinct on (course, stroke, distance, swimmer_id)
           course, stroke, distance, gender, null::integer as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, time_cs, swim_date
  ),
  -- Each swimmer's best in each event at each age.
  best_at_age as (
    select distinct on (course, stroke, distance, swimmer_id, age)
           course, stroke, distance, gender, age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, age, time_cs, swim_date
  ),
  ranked as (
    select b.*,
           dense_rank() over (partition by course, stroke, distance, gender, age
                              order by time_cs)::integer as place
      from (select * from best_ever union all select * from best_at_age) b
  )
  select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name,
         time_cs, meet_name, swim_date, end_date
    from ranked
   where place <= 3
   order by course, stroke, distance, gender, age nulls first, place, swim_date, swimmer_name;
end;
$$;

-- Relay records: all-time top 3 per relay event. swimmers lists the
-- relay swimmers in order (the app's name when they're in the app,
-- otherwise the name printed in the results).
create or replace function public.team_relay_records(p_club_id uuid)
returns table (
  course        text,
  stroke        text,
  distance      integer,
  leg_distance  integer,
  gender        text,
  place         integer,
  relay_letter  text,
  time_cs       integer,
  meet_name     text,
  swim_date     date,
  end_date      date,
  swimmers      text[]
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with ranked as (
    select r.*,
           dense_rank() over (partition by r.course, r.stroke, r.distance, r.gender
                              order by r.time_cs)::integer as place
      from public.relay_results r
     where r.club_id = p_club_id
  )
  select r.course::text, r.stroke, r.distance, r.leg_distance, r.gender, r.place,
         r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
         coalesce((
           select array_agg(coalesce(trim(s.first_name) || ' ' || trim(s.last_name), l.printed_name)
                            order by l.leg)
             from public.relay_legs l
             left join public.swimmers s on s.id = l.swimmer_id
            where l.relay_id = r.id), '{}')
    from ranked r
   where r.place <= 3
   order by r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$$;

revoke execute on function public.team_records(uuid) from public, anon;
revoke execute on function public.team_relay_records(uuid) from public, anon;
grant execute on function public.team_records(uuid) to authenticated;
grant execute on function public.team_relay_records(uuid) to authenticated;
