-- =====================================================================
-- SwimHQ update: time standards (qualifying times)
-- =====================================================================
-- Plain-English summary:
--   * The head coach uploads a time standards PDF (for example the
--     national Age Band Time Standard, short course). The app reads it
--     and saves every cut: boys/girls, age, event and level
--     (AAAA, AAA, AA, A, BBBB ... C).
--   * A club can keep several standards (for example one for short
--     course and one for long course). The head coach can delete one
--     and upload a newer one.
--   * Next to each best time, swimmers, parents and coaches see the
--     level the time reaches, and the time needed for the next level.
--   * Age = the swimmer's age on Dec 31 of the year of the swim (the
--     same age the Hall of Fame uses).
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create table if not exists public.time_standards (
  id          uuid primary key default gen_random_uuid(),
  club_id     uuid not null references public.clubs (id) on delete cascade,
  name        text not null check (length(trim(name)) between 1 and 80),
  course      public.pool_course not null,
  -- The levels, fastest first, e.g. {AAAA,AAA,AA,A,BBBB,...,C}.
  levels      text[] not null check (cardinality(levels) between 1 and 30),
  file_name   text,
  created_by  uuid references auth.users (id) on delete set null,
  created_at  timestamptz not null default now()
);
create index if not exists time_standards_club_idx on public.time_standards (club_id);

create table if not exists public.time_standard_cuts (
  standard_id uuid not null references public.time_standards (id) on delete cascade,
  gender      public.swimmer_gender not null,
  age_min     integer not null check (age_min between 0 and 120),
  -- null = "and over"
  age_max     integer check (age_max is null or age_max >= age_min),
  stroke      public.swim_stroke not null,
  distance    integer not null,
  level       text not null,
  time_cs     integer not null check (time_cs > 0 and time_cs < 360000),
  primary key (standard_id, gender, age_min, stroke, distance, level)
);

-- Only reached through the functions below.
alter table public.time_standards enable row level security;
alter table public.time_standard_cuts enable row level security;
revoke all on public.time_standards from anon, authenticated;
revoke all on public.time_standard_cuts from anon, authenticated;

-- Saves one standard and all its cuts. p_cuts is a list of
-- {"gender","age_min","age_max","stroke","distance","level","time_cs"}.
create or replace function public.save_time_standard(
  p_club_id   uuid,
  p_name      text,
  p_course    text,
  p_levels    text[],
  p_cuts      jsonb,
  p_file_name text default null
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_count integer;
begin
  perform public.require_signed_in();
  if not public.is_head_coach(p_club_id) then
    raise exception 'Only the head coach can upload time standards.' using errcode = '42501';
  end if;
  if jsonb_typeof(p_cuts) <> 'array' or jsonb_array_length(p_cuts) = 0 then
    raise exception 'No times found in that standard.';
  end if;
  if jsonb_array_length(p_cuts) > 20000 then
    raise exception 'That standard is too big.';
  end if;

  insert into public.time_standards (club_id, name, course, levels, file_name, created_by)
  values (p_club_id, trim(p_name), p_course::public.pool_course, p_levels,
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

  perform public.write_audit(p_club_id, 'time_standard_added', jsonb_build_object(
    'standard_id', v_id, 'name', trim(p_name), 'course', p_course, 'cuts', v_count));
  return v_id;
end;
$$;

-- The club's standards (any club member can see the list).
create or replace function public.list_time_standards(p_club_id uuid)
returns table (id uuid, name text, course text, levels text[], file_name text,
               cut_count integer, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_admin_of_club(p_club_id)) then
    raise exception 'You can only see your own club''s standards.' using errcode = '42501';
  end if;
  return query
    select t.id, t.name, t.course::text, t.levels, t.file_name,
           (select count(*)::integer from public.time_standard_cuts c where c.standard_id = t.id),
           t.created_at
      from public.time_standards t
     where t.club_id = p_club_id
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
  if not public.is_head_coach(v.club_id) then
    raise exception 'Only the head coach can delete time standards.' using errcode = '42501';
  end if;
  delete from public.time_standards where id = p_standard_id;
  perform public.write_audit(v.club_id, 'time_standard_deleted', jsonb_build_object(
    'standard_id', v.id, 'name', v.name, 'course', v.course));
end;
$$;

-- The cuts that matter for one swimmer: their club's standards, their
-- gender, and the ages they had in the years they have swims (plus this
-- year's age). The app works out the level of each best time.
create or replace function public.swimmer_standard_cuts(p_swimmer_id uuid)
returns table (standard_id uuid, standard_name text, course text, levels text[],
               age_min integer, age_max integer, stroke text, distance integer,
               level text, time_cs integer)
language plpgsql stable security definer set search_path = public as $$
declare
  v_s public.swimmers;
begin
  select * into v_s from public.swimmers where id = p_swimmer_id;
  if v_s.id is null then return; end if;
  if not (public.is_club_member(v_s.club_id) or public.is_self_or_parent_of(p_swimmer_id)
          or public.is_superadmin() or public.is_school_admin_of_club(v_s.club_id)) then
    raise exception 'You can''t see this swimmer''s standards.' using errcode = '42501';
  end if;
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
     where t.club_id = v_s.club_id
       and c.gender = v_s.gender
       and exists (select 1 from ages a
                    where a.age >= c.age_min and (c.age_max is null or a.age <= c.age_max))
     order by t.id, c.stroke, c.distance, c.age_min, c.level;
end;
$$;

revoke execute on function public.save_time_standard(uuid, text, text, text[], jsonb, text) from public, anon;
revoke execute on function public.list_time_standards(uuid) from public, anon;
revoke execute on function public.delete_time_standard(uuid) from public, anon;
revoke execute on function public.swimmer_standard_cuts(uuid) from public, anon;
grant execute on function public.save_time_standard(uuid, text, text, text[], jsonb, text) to authenticated;
grant execute on function public.list_time_standards(uuid) to authenticated;
grant execute on function public.delete_time_standard(uuid) to authenticated;
grant execute on function public.swimmer_standard_cuts(uuid) to authenticated;
