-- =====================================================================
-- SwimBase update: meets over several days (e.g. 2-4 Oct 2026)
-- =====================================================================
-- Plain-English summary:
--   * An uploaded meet can have a first and a last day. Each time and
--     relay from it keeps both, so a PB shows "2-4 Oct 2026".
--   * The first day still counts as the swim's date (for ages, the
--     season and spotting the same time uploaded twice).
--   * If a coach later changes the date of one time by hand, it becomes
--     a one-day date again.
--
-- Run this once in the Supabase SQL Editor (after the Hy-Tek update).
-- Running it again is safe.
-- =====================================================================

alter table public.swim_results   add column if not exists end_date date;
alter table public.relay_results  add column if not exists end_date date;
alter table public.result_imports add column if not exists end_date date;

alter table public.swim_results   drop constraint if exists swim_results_end_after_start;
alter table public.swim_results   add constraint swim_results_end_after_start check (end_date > swim_date);
alter table public.relay_results  drop constraint if exists relay_results_end_after_start;
alter table public.relay_results  add constraint relay_results_end_after_start check (end_date > swim_date);
alter table public.result_imports drop constraint if exists result_imports_end_after_start;
alter table public.result_imports add constraint result_imports_end_after_start check (end_date > swim_date);

-- A time whose date is changed by hand becomes a one-day date.
create or replace function public.clear_swim_end_date()
returns trigger language plpgsql as $$
begin
  if new.swim_date is distinct from old.swim_date then
    new.end_date := null;
  end if;
  return new;
end;
$$;
drop trigger if exists swim_results_clear_end_date on public.swim_results;
create trigger swim_results_clear_end_date
  before update of swim_date on public.swim_results
  for each row execute function public.clear_swim_end_date();
revoke execute on function public.clear_swim_end_date() from public, anon, authenticated;

-- import_swim_results now also takes the last day (p_end_date).
drop function if exists public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid, jsonb);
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

    -- Events the app doesn't keep (e.g. 100 IM in a long course pool),
    -- impossible times, and swims before the swimmer was born.
    if v_course is null or v_stroke is null or v_distance is null
       or not public.is_swim_event(v_stroke, v_distance, v_course)
       or v_time is null or v_time <= 0 or v_time >= 360000
       or p_swim_date < v_swimmer.birth_date then
      v_skipped := v_skipped + 1;
      continue;
    end if;

    if exists (
      select 1 from public.swim_results
       where swimmer_id = v_swimmer.id and course = v_course and stroke = v_stroke
         and distance = v_distance and time_cs = v_time and swim_date = p_swim_date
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
      (p_club_id, v_swimmer.id, v_course, v_stroke, v_distance, v_time, v_meet, p_swim_date, v_end,
       p_event_id, 'import', auth.uid(), v_import)
    returning id into v_id;

    insert into public.result_notifications (club_id, swimmer_id, result_id, meet_name, is_pb)
    values (p_club_id, v_swimmer.id, v_id, v_meet, v_best is null or v_time < v_best);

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

    if exists (
      select 1 from public.relay_results
       where club_id = p_club_id and course = v_course and stroke = v_row->>'stroke'
         and distance = (v_row->>'distance')::integer and gender = v_row->>'gender'
         and age_group = coalesce(trim(v_row->>'age_group'), '')
         and relay_letter = coalesce(nullif(trim(v_row->>'relay_letter'), ''), 'A')
         and time_cs = v_time and swim_date = p_swim_date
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
       coalesce(nullif(trim(v_row->>'relay_letter'), ''), 'A'), v_time, v_meet, p_swim_date, v_end,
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
