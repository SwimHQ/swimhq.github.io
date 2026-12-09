-- =====================================================================
-- SwimHQ update: school-wide time standards
-- =====================================================================
-- Plain-English summary:
--   * A school's admins can upload time standards on the school page.
--     They apply to every club in the school: each swimmer's best times
--     show the level and the next-level time, the same as a club's own
--     standards.
--   * A club still keeps its own standards too. In a club, school-wide
--     standards are listed as "From the school"; only the school's
--     admins can delete those.
--
-- Run this once, after the file ending in time_standards.sql.
-- Running it again is safe.
-- =====================================================================

alter table public.time_standards alter column club_id drop not null;
alter table public.time_standards
  add column if not exists school_id uuid references public.schools (id) on delete cascade;
create index if not exists time_standards_school_idx on public.time_standards (school_id);
alter table public.time_standards drop constraint if exists time_standards_club_or_school;
alter table public.time_standards
  add constraint time_standards_club_or_school check (num_nonnulls(club_id, school_id) = 1);

-- Saves one standard for a club (p_club_id) or a whole school
-- (p_school_id, with p_club_id null).
drop function if exists public.save_time_standard(uuid, text, text, text[], jsonb, text);
create or replace function public.save_time_standard(
  p_club_id   uuid,
  p_name      text,
  p_course    text,
  p_levels    text[],
  p_cuts      jsonb,
  p_file_name text default null,
  p_school_id uuid default null
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_count integer;
begin
  perform public.require_signed_in();
  if (p_club_id is null) = (p_school_id is null) then
    raise exception 'Pick a club or a school.';
  end if;
  if p_club_id is not null and not public.is_head_coach(p_club_id) then
    raise exception 'Only the head coach can upload time standards.' using errcode = '42501';
  end if;
  if p_school_id is not null and not public.is_school_admin(p_school_id) then
    raise exception 'Only the school''s admins can upload school standards.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_cuts) <> 'array' or jsonb_array_length(p_cuts) = 0 then
    raise exception 'No times found in that standard.';
  end if;
  if jsonb_array_length(p_cuts) > 20000 then
    raise exception 'That standard is too big.';
  end if;

  insert into public.time_standards (club_id, school_id, name, course, levels, file_name, created_by)
  values (p_club_id, p_school_id, trim(p_name), p_course::public.pool_course, p_levels,
          nullif(trim(coalesce(p_file_name, '')), ''), auth.uid())
  returning id into v_id;

  insert into public.time_standard_cuts
    (standard_id, gender, age_min, age_max, stroke, distance, level, time_cs)
  select v_id, (c->>'gender')::public.swimmer_gender, (c->>'age_min')::integer,
         (c->>'age_max')::integer, (c->>'stroke')::public.swim_stroke,
         (c->>'distance')::integer, c->>'level', (c->>'time_cs')::integer
    from jsonb_array_elements(p_cuts) c
   where c->>'level' = any (p_levels)
     and public.is_swim_event((c->>'stroke')::public.swim_stroke,
                              (c->>'distance')::integer, p_course::public.pool_course)
  on conflict do nothing;
  get diagnostics v_count = row_count;

  if p_club_id is not null then
    perform public.write_audit(p_club_id, 'time_standard_added', jsonb_build_object(
      'standard_id', v_id, 'name', trim(p_name), 'course', p_course, 'cuts', v_count));
  end if;
  return v_id;
end;
$$;

-- A club's standards: its own, then its school's (school_wide = true).
drop function if exists public.list_time_standards(uuid);
create or replace function public.list_time_standards(p_club_id uuid)
returns table (id uuid, name text, course text, levels text[], file_name text,
               cut_count integer, created_at timestamptz, school_wide boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_admin_of_club(p_club_id)) then
    raise exception 'You can only see your own club''s standards.' using errcode = '42501';
  end if;
  return query
    select t.id, t.name, t.course::text, t.levels, t.file_name,
           (select count(*)::integer from public.time_standard_cuts c where c.standard_id = t.id),
           t.created_at, t.school_id is not null
      from public.time_standards t
     where t.club_id = p_club_id
        or t.school_id = (select c.school_id from public.clubs c where c.id = p_club_id)
     order by t.school_id is not null, t.created_at desc;
end;
$$;

-- A school's own standards (school admins and the superadmin).
create or replace function public.list_school_time_standards(p_school_id uuid)
returns table (id uuid, name text, course text, levels text[], file_name text,
               cut_count integer, created_at timestamptz, school_wide boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only the school''s admins can see this list.' using errcode = '42501';
  end if;
  return query
    select t.id, t.name, t.course::text, t.levels, t.file_name,
           (select count(*)::integer from public.time_standard_cuts c where c.standard_id = t.id),
           t.created_at, true
      from public.time_standards t
     where t.school_id = p_school_id
     order by t.created_at desc;
end;
$$;

create or replace function public.delete_time_standard(p_standard_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v public.time_standards;
begin
  perform public.require_signed_in();
  select * into v from public.time_standards where id = p_standard_id;
  if v.id is null then return; end if;
  if v.school_id is not null then
    if not public.is_school_admin(v.school_id) then
      raise exception 'Only the school''s admins can delete school standards.' using errcode = '42501';
    end if;
  elsif not public.is_head_coach(v.club_id) then
    raise exception 'Only the head coach can delete time standards.' using errcode = '42501';
  end if;
  delete from public.time_standards where id = p_standard_id;
  if v.club_id is not null then
    perform public.write_audit(v.club_id, 'time_standard_deleted', jsonb_build_object(
      'standard_id', v.id, 'name', v.name, 'course', v.course));
  end if;
end;
$$;

-- The cuts for one swimmer: their club's standards and their school's.
create or replace function public.swimmer_standard_cuts(p_swimmer_id uuid)
returns table (standard_id uuid, standard_name text, course text, levels text[],
               age_min integer, age_max integer, stroke text, distance integer,
               level text, time_cs integer)
language plpgsql stable security definer set search_path = public as $$
declare
  v_s public.swimmers;
  v_school uuid;
begin
  select * into v_s from public.swimmers where id = p_swimmer_id;
  if v_s.id is null then return; end if;
  if not (public.is_club_member(v_s.club_id) or public.is_self_or_parent_of(p_swimmer_id)
          or public.is_superadmin() or public.is_school_admin_of_club(v_s.club_id)) then
    raise exception 'You can''t see this swimmer''s standards.' using errcode = '42501';
  end if;
  select c.school_id into v_school from public.clubs c where c.id = v_s.club_id;
  return query
    with ages as (
      select distinct (extract(year from r.swim_date) - extract(year from v_s.birth_date))::integer as age
        from public.swim_results r where r.swimmer_id = p_swimmer_id
      union
      select (extract(year from current_date) - extract(year from v_s.birth_date))::integer
    )
    select t.id, t.name, t.course::text, t.levels, c.age_min, c.age_max,
           c.stroke::text, c.distance, c.level, c.time_cs
      from public.time_standards t
      join public.time_standard_cuts c on c.standard_id = t.id
     where (t.club_id = v_s.club_id or (v_school is not null and t.school_id = v_school))
       and c.gender = v_s.gender
       and exists (select 1 from ages a
                    where a.age >= c.age_min and (c.age_max is null or a.age <= c.age_max))
     order by t.id, c.stroke, c.distance, c.age_min, c.level;
end;
$$;

revoke execute on function public.save_time_standard(uuid, text, text, text[], jsonb, text, uuid) from public, anon;
revoke execute on function public.list_time_standards(uuid) from public, anon;
revoke execute on function public.list_school_time_standards(uuid) from public, anon;
revoke execute on function public.delete_time_standard(uuid) from public, anon;
revoke execute on function public.swimmer_standard_cuts(uuid) from public, anon;
grant execute on function public.save_time_standard(uuid, text, text, text[], jsonb, text, uuid) to authenticated;
grant execute on function public.list_time_standards(uuid) to authenticated;
grant execute on function public.list_school_time_standards(uuid) to authenticated;
grant execute on function public.delete_time_standard(uuid) to authenticated;
grant execute on function public.swimmer_standard_cuts(uuid) to authenticated;
