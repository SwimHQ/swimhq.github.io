-- =====================================================================
-- SwimHQ update: faster school Hall of Fame
-- =====================================================================
-- Plain-English summary:
--   The school Hall of Fame used to download every record for every
--   course, gender and age at once (thousands of rows), and the app had
--   to ask for them 1000 at a time, redoing the whole calculation each
--   time. With 10 clubs that could take close to a minute.
--   Now the app asks only for what is on screen: one course and one age
--   (or "Open"). A second small question lists which ages have records,
--   for the Age picker. The records themselves are worked out exactly
--   as before (top 10, tied times share a place: 1, 2, 2, 3).
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- The school's top 10 for one course, both genders: all ages ("Open")
-- when p_age is empty, otherwise just that age (age on Dec 31).
create or replace function public.school_hall_of_fame(
  p_school_id uuid, p_course text, p_age integer default null)
 returns table(course text, stroke text, distance integer, gender text, age integer, place integer,
               swimmer_id uuid, swimmer_name text, time_cs integer, meet_name text,
               swim_date date, end_date date)
 language plpgsql stable security definer set search_path to 'public'
as $$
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
       and r.course::text = p_course
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
       and (p_age is null
            or (extract(year from r.swim_date) - extract(year from s.birth_date))::integer = p_age)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best as (
    select distinct on (course, stroke, distance, person)
           course, stroke, distance, gender, p_age as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date, person
      from swims
     order by course, stroke, distance, person, time_cs, swim_date
  ),
  ranked as (
    select b.*,
           dense_rank() over (partition by course, stroke, distance, gender
                              order by time_cs)::integer as place
      from best b
  )
  select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name,
         time_cs, meet_name, swim_date, end_date
    from ranked
   where place <= 10
   order by course, stroke, distance, gender, place, swim_date, swimmer_name;
end;
$$;

-- The ages that have school records, per gender, for the Age picker.
create or replace function public.school_record_ages(p_school_id uuid)
 returns table(gender text, age integer)
 language plpgsql stable security definer set search_path to 'public'
as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()
          or exists (select 1 from public.clubs c
                      where c.school_id = p_school_id and public.is_club_member(c.id))) then
    raise exception 'Only people in this school can see its Hall of Fame.' using errcode = '42501';
  end if;

  return query
  select distinct s.gender::text,
         (extract(year from r.swim_date) - extract(year from s.birth_date))::integer
    from public.swim_results r
    join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
    join public.clubs cl on cl.id = r.club_id
   where cl.school_id = p_school_id
     and r.source <> 'transfer'
     and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
   order by 1, 2;
end;
$$;

revoke execute on function public.school_hall_of_fame(uuid, text, integer), public.school_record_ages(uuid) from public, anon;
grant execute on function public.school_hall_of_fame(uuid, text, integer), public.school_record_ages(uuid) to authenticated;
