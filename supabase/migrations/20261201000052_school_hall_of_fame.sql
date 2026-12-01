-- =====================================================================
-- SwimHQ update: school-wide Hall of Fame
-- =====================================================================
-- Plain-English summary:
--   * The Hall of Fame (all-time top 3 and top 3 for each age, girls and
--     boys, plus relays) across every club in a school. Each name shows
--     its club in brackets.
--   * A swimmer in two clubs of the school counts once (same name and
--     birthday).
--   * School admins and everyone in the school's clubs can see it, the
--     same as a club's own Hall of Fame.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create or replace function public.school_team_records(p_school_id uuid)
 RETURNS TABLE(course text, stroke text, distance integer, gender text, age integer, place integer, swimmer_id uuid, swimmer_name text, time_cs integer, meet_name text, swim_date date, end_date date)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()
          or exists (select 1 from public.clubs c
                      where c.school_id = p_school_id and public.is_club_member(c.id))) then
    raise exception 'Only people in this school can see its Hall of Fame.' using errcode = '42501';
  end if;

  return query
  with swims as (
    select r.course::text as course, r.stroke::text as stroke, r.distance,
           s.gender::text as gender, r.swimmer_id,
           trim(s.first_name) || ' ' || trim(s.last_name) || ' (' || cl.name || ')' as swimmer_name,
           lower(trim(s.first_name)) || '|' || lower(trim(s.last_name)) || '|' || s.birth_date::text as person,
           (extract(year from r.swim_date) - extract(year from s.birth_date))::integer as age,
           r.time_cs, r.meet_name, r.swim_date, r.end_date
      from public.swim_results r
      join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
      join public.clubs cl on cl.id = r.club_id
     where cl.school_id = p_school_id
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best_ever as (
    select distinct on (course, stroke, distance, person)
           course, stroke, distance, gender, null::integer as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date, person
      from swims
     order by course, stroke, distance, person, time_cs, swim_date
  ),
  -- Each swimmer's best in each event at each age.
  best_at_age as (
    select distinct on (course, stroke, distance, person, age)
           course, stroke, distance, gender, age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date, person
      from swims
     order by course, stroke, distance, person, age, time_cs, swim_date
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

create or replace function public.school_team_relay_records(p_school_id uuid)
 RETURNS TABLE(relay_id uuid, course text, stroke text, distance integer, leg_distance integer, gender text, place integer, relay_letter text, time_cs integer, meet_name text, swim_date date, end_date date, swimmers text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()
          or exists (select 1 from public.clubs c
                      where c.school_id = p_school_id and public.is_club_member(c.id))) then
    raise exception 'Only people in this school can see its Hall of Fame.' using errcode = '42501';
  end if;

  return query
  with ranked as (
    select r.*,
           dense_rank() over (partition by r.course, r.stroke, r.distance, r.gender
                              order by r.time_cs)::integer as place
      from public.relay_results r
      join public.clubs cl on cl.id = r.club_id
     where cl.school_id = p_school_id
  )
  select r.id, r.course::text, r.stroke, r.distance, r.leg_distance, r.gender, r.place,
         (select name from public.clubs where id = r.club_id) || ' ' || r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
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


revoke execute on function public.school_team_records(uuid), public.school_team_relay_records(uuid) from public, anon;
grant execute on function public.school_team_records(uuid), public.school_team_relay_records(uuid) to authenticated;
