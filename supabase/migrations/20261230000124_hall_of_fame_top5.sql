-- =====================================================================
-- SwimHQ update: a club's Hall of Fame shows the top 5
-- =====================================================================
-- Plain-English summary:
--   * A club's Hall of Fame goes from the top 3 to the top 5 in each
--     event: all-time, at each age, and for relays.
--   * Nothing else changes: same times, same ties, same people can see it.
--     A school's Hall of Fame already shows the top 10.
--   * No swimmers or times are touched. Only the saved copies of the Hall
--     of Fame list are cleared, and the app makes new ones by itself.
--
-- Run this once in the Supabase SQL Editor, after the file ending in
-- saved_club_lists.sql. Running it again is safe. It is all or nothing:
-- if any line fails, nothing changes.
-- (If you ever run saved_club_lists.sql or club_in_many_schools.sql
-- again, run this one after it.)
-- =====================================================================

begin;

-- Same as before, with 5 places instead of 3.
create or replace function public.work_out_team_records(p_club_id uuid)
returns table (course text, stroke text, distance integer, gender text, age integer,
               place integer, swimmer_id uuid, swimmer_name text, time_cs integer,
               meet_name text, swim_date date, end_date date)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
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
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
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
   where place <= 5
   order by course, stroke, distance, gender, age nulls first, place, swim_date, swimmer_name;
end;
$$;

CREATE OR REPLACE FUNCTION public.team_relay_records(p_club_id uuid)
 RETURNS TABLE(relay_id uuid, course text, stroke text, distance integer, leg_distance integer, gender text, place integer, relay_letter text, time_cs integer, meet_name text, swim_date date, end_date date, swimmers text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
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
  select r.id, r.course::text, r.stroke, r.distance, r.leg_distance, r.gender, r.place,
         r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
         coalesce((
           select array_agg(coalesce(trim(s.first_name) || ' ' || trim(s.last_name), l.printed_name)
                            order by l.leg)
             from public.relay_legs l
             left join public.swimmers s on s.id = l.swimmer_id
            where l.relay_id = r.id), '{}')
    from ranked r
   where r.place <= 5
   order by r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$function$;

CREATE OR REPLACE FUNCTION public.team_relay_category_records(p_club_id uuid)
 RETURNS TABLE(relay_id uuid, category text, course text, stroke text, distance integer, leg_distance integer, gender text, place integer, relay_letter text, time_cs integer, meet_name text, swim_date date, end_date date, swimmers text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with sorted as (
    select r.*, public.relay_age_category(r.age_group) as category
      from public.relay_results r
     where r.club_id = p_club_id
  ),
  ranked as (
    select s.*,
           dense_rank() over (partition by s.category, s.course, s.stroke, s.distance, s.gender
                              order by s.time_cs)::integer as place
      from sorted s
  )
  select r.id, r.category, r.course::text, r.stroke, r.distance, r.leg_distance, r.gender,
         r.place, r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
         coalesce((
           select array_agg(coalesce(trim(s.first_name) || ' ' || trim(s.last_name), l.printed_name)
                            order by l.leg)
             from public.relay_legs l
             left join public.swimmers s on s.id = l.swimmer_id
            where l.relay_id = r.id), '{}')
    from ranked r
   where r.place <= 5
   order by r.category, r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$function$;

revoke execute on function public.work_out_team_records(uuid) from public, anon, authenticated;
revoke execute on function public.team_relay_records(uuid) from public, anon;
revoke execute on function public.team_relay_category_records(uuid) from public, anon;
grant execute on function public.team_relay_records(uuid) to authenticated;
grant execute on function public.team_relay_category_records(uuid) to authenticated;

-- The saved copies still hold 3 places.
delete from public.club_saved_lists where list = 'records';

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when (select count(*) from pg_proc p
                    join pg_namespace n on n.oid = p.pronamespace
                   where n.nspname = 'public'
                     and p.proname in ('work_out_team_records', 'team_relay_records',
                                       'team_relay_category_records')
                     and p.prosrc like '%place <= 5%') = 3
             and not has_function_privilege('authenticated', 'public.work_out_team_records(uuid)', 'execute')
            then 'Hall of Fame now shows the top 5'
            else 'Something is missing - send a screenshot to Claude' end as result;
