-- =====================================================================
-- SwimHQ update: Relay Top Times reports + 12 & Under / 13 & Over relays
-- =====================================================================
-- Plain-English summary:
--   * A coach can upload a Hy-Tek Team Manager "Relay Top Times" report.
--     Every relay in it keeps its own meet name and date, and its
--     swimmers. A relay already saved (same event, time and day) is not
--     saved twice.
--   * Relays now have two age categories, taken from the age tag at the
--     start of the relay's event name in the results:
--       - 12 & Under: the tag's top age is 12 or less (10&U, 12&U, 7-10,
--         11-12, 8 & Under),
--       - 13 & Over: every other relay (13&O, 11&O, 13&U, 11-14, 15-17,
--         and relays with no age tag).
--   * Hall of Fame can show the top 3 relays of each category.
--
-- Run this once in the Supabase SQL Editor (after the "relays free or
-- medley" update). Running it again is safe.
-- =====================================================================

-- '12U' or '13O' for a relay's age tag ("10&U", "11-14", "13 & Over").
create or replace function public.relay_age_category(p_age_group text)
returns text language plpgsql immutable set search_path = public as $$
declare
  v_tag text := lower(coalesce(p_age_group, ''));
  v_top integer;
  v_m text[];
begin
  -- "10&U", "8 & Under", "12 and under"
  v_m := regexp_match(v_tag, '(\d+)\s*(?:&|and)?\s*(?:u\M|under)');
  if v_m is not null then
    v_top := v_m[1]::integer;
  else
    -- "7-10", "11-12"
    v_m := regexp_match(v_tag, '\d+\s*-\s*(\d+)');
    if v_m is not null then
      v_top := v_m[1]::integer;
    end if;
  end if;
  return case when v_top is not null and v_top <= 12 then '12U' else '13O' end;
end;
$$;

-- Back, breast and fly relays are medley relays (see the update before).
create or replace function public.relay_free_or_medley(p_stroke text)
returns text language sql immutable set search_path = public as $$
  select case when p_stroke in ('back', 'breast', 'fly') then 'medley' else p_stroke end
$$;

-- The top 3 relays of each event in each age category (12U, 13O). Same
-- columns as team_relay_records, plus the category.
create or replace function public.team_relay_category_records(p_club_id uuid)
returns table (
  relay_id      uuid,
  category      text,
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
   where r.place <= 3
   order by r.category, r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$$;

revoke execute on function public.team_relay_category_records(uuid) from public, anon;
grant execute on function public.team_relay_category_records(uuid) to authenticated;

-- Uploading results: relays from a Relay Top Times report keep their own
-- meet and date (the rest is as before).
create or replace function public.import_swim_results(
  p_club_id   uuid,
  p_meet_name text,
  p_swim_date date,
  p_rows      jsonb,
  p_aliases   jsonb default '[]',
  p_file_name text default null,
  p_event_id  uuid default null,
  p_relays    jsonb default '[]',
  p_end_date  date default null
)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_meet text := regexp_replace(trim(coalesce(p_meet_name, '')), '\s+', ' ', 'g');
  v_rows jsonb := coalesce(p_rows, '[]');
  v_relays jsonb := coalesce(p_relays, '[]');
  v_import uuid;
  v_row jsonb;
  v_leg jsonb;
  v_swimmer public.swimmers;
  v_course public.pool_course;
  v_stroke public.swim_stroke;
  v_distance integer;
  v_time integer;
  v_best integer;
  v_id uuid;
  v_added integer := 0;
  v_dupes integer := 0;
  v_pbs integer := 0;
  v_skipped integer := 0;
  v_relays_added integer := 0;
  v_relay_dupes integer := 0;
  -- A one-day meet has no end date.
  v_end date := case when p_end_date > p_swim_date then p_end_date end;
  -- Each time's own meet and days (a Top Times report gives every time
  -- its own; a meet results PDF uses the meet's).
  v_row_meet text;
  v_row_date date;
  v_row_end date;
  v_history boolean;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches of this club can upload results.' using errcode = '42501';
  end if;
  if v_meet = '' then
    raise exception 'Type the meet name.';
  end if;
  if p_swim_date is null then
    raise exception 'Pick the date of the meet.';
  end if;
  if p_swim_date > public.club_today(p_club_id) then
    raise exception 'The meet date can''t be in the future.';
  end if;
  if p_end_date < p_swim_date then
    raise exception 'The last day of the meet can''t be before the first day.';
  end if;
  if v_end > public.club_today(p_club_id) then
    raise exception 'The last day of the meet can''t be in the future.';
  end if;
  if jsonb_typeof(v_rows) is distinct from 'array' or jsonb_typeof(v_relays) is distinct from 'array'
     or jsonb_array_length(v_rows) + jsonb_array_length(v_relays) = 0 then
    raise exception 'There are no times to save.';
  end if;
  if jsonb_array_length(v_rows) + jsonb_array_length(v_relays) > 5000 then
    raise exception 'That is too many times for one upload.';
  end if;
  if p_event_id is not null
     and not exists (select 1 from public.events where id = p_event_id and club_id = p_club_id) then
    raise exception 'Pick a meet from this club.';
  end if;

  insert into public.result_imports (club_id, meet_name, swim_date, end_date, file_name, imported_by)
  values (p_club_id, v_meet, p_swim_date, v_end, nullif(trim(p_file_name), ''), auth.uid())
  returning id into v_import;

  -- Individual times.
  for v_row in select * from jsonb_array_elements(v_rows) loop
    select * into v_swimmer from public.swimmers
     where id = (v_row->>'swimmer_id')::uuid and club_id = p_club_id;
    if v_swimmer.id is null then
      raise exception 'One of the swimmers is not in this club. Reload and try again.';
    end if;
    v_course := (v_row->>'course')::public.pool_course;
    v_stroke := (v_row->>'stroke')::public.swim_stroke;
    v_distance := (v_row->>'distance')::integer;
    v_time := (v_row->>'time_cs')::integer;
    v_history := nullif(trim(v_row->>'meet_name'), '') is not null;
    if v_history then
      v_row_meet := regexp_replace(trim(v_row->>'meet_name'), '\s+', ' ', 'g');
      v_row_date := coalesce((v_row->>'swim_date')::date, p_swim_date);
      v_row_end := null;
    else
      v_row_meet := v_meet;
      v_row_date := p_swim_date;
      v_row_end := v_end;
    end if;

    -- Events the app doesn't keep (e.g. 100 IM in a long course pool),
    -- impossible times, and swims before the swimmer was born.
    if v_course is null or v_stroke is null or v_distance is null
       or not public.is_swim_event(v_stroke, v_distance, v_course)
       or v_time is null or v_time <= 0 or v_time >= 360000
       or v_row_date < v_swimmer.birth_date
       or v_row_date > public.club_today(p_club_id) then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    -- The same time in the same event on overlapping days is the same
    -- swim (e.g. from the meet's results PDF and later a Top Times report).
    if exists (
      select 1 from public.swim_results
       where swimmer_id = v_swimmer.id and course = v_course and stroke = v_stroke
         and distance = v_distance and time_cs = v_time
         and swim_date <= coalesce(v_row_end, v_row_date)
         and coalesce(end_date, swim_date) >= v_row_date
    ) then
      v_dupes := v_dupes + 1;
      continue;
    end if;

    select min(time_cs) into v_best from public.swim_results
     where swimmer_id = v_swimmer.id and course = v_course and stroke = v_stroke and distance = v_distance;

    insert into public.swim_results
      (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, end_date,
       event_id, source, entered_by, import_id)
    values
      (p_club_id, v_swimmer.id, v_course, v_stroke, v_distance, v_time, v_row_meet, v_row_date,
       v_row_end, case when v_history then null else p_event_id end, 'import', auth.uid(), v_import)
    returning id into v_id;

    -- Old best times from a Top Times report are not news: no alerts.
    if not v_history then
      insert into public.result_notifications (club_id, swimmer_id, result_id, meet_name, is_pb)
      values (p_club_id, v_swimmer.id, v_id, v_meet, v_best is null or v_time < v_best);
    end if;

    v_added := v_added + 1;
    if v_best is not null and v_time < v_best then
      v_pbs := v_pbs + 1;
    end if;
  end loop;

  -- Relays.
  for v_row in select * from jsonb_array_elements(v_relays) loop
    v_course := (v_row->>'course')::public.pool_course;
    v_time := (v_row->>'time_cs')::integer;
    if v_course is null or v_time is null or v_time <= 0 or v_time >= 360000
       or coalesce(v_row->>'stroke', '') not in ('free', 'medley', 'back', 'breast', 'fly')
       or coalesce(v_row->>'gender', '') not in ('male', 'female', 'mixed')
       or coalesce((v_row->>'distance')::integer, 0) <= 0
       or coalesce((v_row->>'leg_distance')::integer, 0) <= 0 then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    -- Every relay swimmer given by id must be in this club.
    if exists (
      select 1 from jsonb_array_elements(coalesce(v_row->'legs', '[]')) l
       where nullif(l->>'swimmer_id', '') is not null
         and not exists (select 1 from public.swimmers s
                          where s.id = (l->>'swimmer_id')::uuid and s.club_id = p_club_id)
    ) then
      raise exception 'One of the relay swimmers is not in this club. Reload and try again.';
    end if;

    -- A relay from a Relay Top Times report has its own meet and date.
    v_history := nullif(trim(v_row->>'meet_name'), '') is not null;
    if v_history then
      v_row_meet := regexp_replace(trim(v_row->>'meet_name'), '\s+', ' ', 'g');
      v_row_date := coalesce((v_row->>'swim_date')::date, p_swim_date);
      v_row_end := null;
    else
      v_row_meet := v_meet;
      v_row_date := p_swim_date;
      v_row_end := v_end;
    end if;
    if v_row_date > public.club_today(p_club_id) then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    -- Saved before? From a report the age group may be printed another
    -- way ("11&U" or "11 & Under"), so it isn't compared then, and the
    -- same time within the days of a saved meet counts as the same swim.
    if exists (
      select 1 from public.relay_results
       where club_id = p_club_id and course = v_course
         and stroke = public.relay_free_or_medley(v_row->>'stroke')
         and distance = (v_row->>'distance')::integer and gender = v_row->>'gender'
         and time_cs = v_time
         and (case when v_history then
                swim_date <= v_row_date and coalesce(end_date, swim_date) >= v_row_date
              else
                age_group = coalesce(trim(v_row->>'age_group'), '')
                and relay_letter = coalesce(nullif(trim(v_row->>'relay_letter'), ''), 'A')
                and swim_date = p_swim_date
              end)
    ) then
      v_relay_dupes := v_relay_dupes + 1;
      continue;
    end if;

    insert into public.relay_results
      (club_id, course, stroke, distance, leg_distance, gender, age_group, relay_letter,
       time_cs, meet_name, swim_date, end_date, event_id, import_id, source, entered_by)
    values
      (p_club_id, v_course, v_row->>'stroke', (v_row->>'distance')::integer,
       (v_row->>'leg_distance')::integer, v_row->>'gender', coalesce(trim(v_row->>'age_group'), ''),
       coalesce(nullif(trim(v_row->>'relay_letter'), ''), 'A'), v_time, v_row_meet, v_row_date, v_row_end,
       p_event_id, v_import, 'import', auth.uid())
    returning id into v_id;

    for v_leg in select * from jsonb_array_elements(coalesce(v_row->'legs', '[]')) loop
      insert into public.relay_legs (relay_id, leg, swimmer_id, printed_name, age)
      values (v_id, (v_leg->>'leg')::integer, nullif(v_leg->>'swimmer_id', '')::uuid,
              coalesce(nullif(trim(v_leg->>'name'), ''), '?'), (v_leg->>'age')::integer)
      on conflict (relay_id, leg) do nothing;
    end loop;
    v_relays_added := v_relays_added + 1;
  end loop;

  -- Remember the names the coach linked, for next time.
  insert into public.swimmer_name_aliases (club_id, name_key, swimmer_id, created_by)
  select distinct on (a->>'name_key') p_club_id, a->>'name_key', s.id, auth.uid()
    from jsonb_array_elements(coalesce(p_aliases, '[]')) a
    join public.swimmers s on s.id = (a->>'swimmer_id')::uuid and s.club_id = p_club_id
   where length(coalesce(a->>'name_key', '')) > 0
  on conflict (club_id, name_key) do update set swimmer_id = excluded.swimmer_id;

  if v_added + v_relays_added = 0 then
    -- Nothing new: don't list an empty upload.
    delete from public.result_imports where id = v_import;
    v_import := null;
  else
    update public.result_imports set added_count = v_added, relay_count = v_relays_added
     where id = v_import;
  end if;

  return jsonb_build_object(
    'import_id', v_import, 'added', v_added, 'already_saved', v_dupes,
    'new_pbs', v_pbs, 'skipped', v_skipped,
    'relays_added', v_relays_added, 'relays_already_saved', v_relay_dupes);
end;
$$;

revoke execute on function
  public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid, jsonb, date)
from public, anon;
grant execute on function
  public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid, jsonb, date)
to authenticated;
