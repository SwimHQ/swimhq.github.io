-- =====================================================================
-- SwimBase update: read meet results from Hy-Tek PDFs
-- =====================================================================
-- Plain-English summary:
--   * Each club can list the names its team goes by in meet results
--     (for example XSSJ, XSSC or "XS Swim Club"). The head coach sets
--     them when registering the club or later in the Club tab. The upload
--     screen uses them to find the club's swimmers in the results.
--   * Coaches (head coach and assistants) upload a Hy-Tek results PDF.
--     The app reads it, then the coach checks the list and saves. All the
--     times are saved in one go by import_swim_results().
--   * A name in the results that isn't found can be added as a new
--     swimmer, linked to an existing swimmer ("same as"), or skipped.
--     A link is remembered, so the next upload finds that name by itself.
--   * The same time saved twice (same swimmer, event, time and day) is
--     skipped, so uploading a PDF again does no harm.
--   * Each upload is listed with who did it. A coach can undo an upload,
--     which removes the times it added.
--   * New times go to the push notification waiting list, like times
--     typed in by hand.
--
-- Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- Team names in results ------------------------------------

alter table public.clubs add column team_names text[] not null default '{}';
grant update (team_names) on public.clubs to authenticated;

-- Tidies a list of team names: trims, drops blanks and repeats.
create function public.clean_team_names(p_names text[])
returns text[] language sql immutable as $$
  -- Keeps the first spelling of each name (XSSJ, not a later xssj).
  select coalesce(array_agg(n order by first_at), '{}')
  from (
    select distinct on (lower(trimmed)) ord as first_at, trimmed as n
    from (
      select regexp_replace(trim(x), '\s+', ' ', 'g') as trimmed, ord
      from unnest(coalesce(p_names, '{}')) with ordinality as t(x, ord)
    ) s
    where trimmed <> ''
    order by lower(trimmed), ord
  ) d
$$;

-- The head coach changes the club's team names.
create function public.set_club_team_names(p_club_id uuid, p_names text[])
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.is_head_coach(p_club_id) then
    raise exception 'Only the head coach can change the team names.' using errcode = '42501';
  end if;
  update public.clubs set team_names = public.clean_team_names(p_names) where id = p_club_id;
end;
$$;

-- register_club now also takes the team names.
drop function public.register_club(text, text, text);
create function public.register_club(
  p_name text,
  p_country text default 'PH',
  p_timezone text default 'Asia/Manila',
  p_team_names text[] default '{}'
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_club uuid;
begin
  if v_name = '' then
    raise exception 'Please enter your club''s name.';
  end if;

  -- One club waiting for approval per person.
  if exists (
    select 1 from public.club_members m join public.clubs c on c.id = m.club_id
    where m.user_id = v_user and m.role = 'head_coach' and c.status = 'pending'
  ) then
    raise exception 'You already have a club waiting for approval. Please wait until it is approved before registering another.';
  end if;

  if exists (
    select 1 from public.clubs
    where lower(regexp_replace(trim(name), '\s+', ' ', 'g')) = lower(v_name)
      and country = coalesce(p_country, 'PH')
  ) then
    raise exception 'A club called "%" is already registered. If it is yours, it is already in your list.', v_name;
  end if;

  begin
    insert into public.clubs (name, country, timezone, created_by, team_names)
    values (v_name, coalesce(p_country, 'PH'), coalesce(p_timezone, 'Asia/Manila'), v_user,
            public.clean_team_names(p_team_names))
    returning id into v_club;
  exception when unique_violation then
    -- Two taps at the same moment: the second one lands here.
    raise exception 'A club called "%" is already registered. If it is yours, it is already in your list.', v_name;
  end;

  insert into public.club_members (club_id, user_id, role)
  values (v_club, v_user, 'head_coach');

  perform public.write_audit(v_club, 'club_registered', jsonb_build_object('name', v_name));
  return v_club;
end;
$$;

-- ---------- Remembered names -----------------------------------------

-- "This name in the results is this swimmer." name_key is the printed
-- name in plain lowercase letters, e.g. 'maria luisa dela cruz'.
create table public.swimmer_name_aliases (
  club_id     uuid not null references public.clubs (id) on delete cascade,
  name_key    text not null check (length(name_key) > 0),
  swimmer_id  uuid not null,
  created_by  uuid references auth.users (id) on delete set null,
  created_at  timestamptz not null default now(),
  primary key (club_id, name_key),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);

-- ---------- Uploads --------------------------------------------------

create table public.result_imports (
  id           uuid primary key default gen_random_uuid(),
  club_id      uuid not null references public.clubs (id) on delete cascade,
  meet_name    text not null,
  swim_date    date not null,
  file_name    text,
  added_count  integer not null default 0,
  imported_by  uuid references auth.users (id) on delete set null,
  created_at   timestamptz not null default now()
);
create index result_imports_club_idx on public.result_imports (club_id, created_at desc);

-- Which upload a time came from (empty for times typed in by hand).
alter table public.swim_results
  add column import_id uuid references public.result_imports (id) on delete set null;
create index swim_results_import_idx on public.swim_results (import_id);

alter table public.swimmer_name_aliases enable row level security;
alter table public.result_imports       enable row level security;

create policy "Coaches see remembered names" on public.swimmer_name_aliases
  for select to authenticated using (public.is_coach(club_id));
create policy "Coaches see uploads" on public.result_imports
  for select to authenticated using (public.is_coach(club_id) or public.is_superadmin());

revoke all on public.swimmer_name_aliases, public.result_imports from anon;
revoke insert, update, delete on public.swimmer_name_aliases, public.result_imports from authenticated;
grant select on public.swimmer_name_aliases, public.result_imports to authenticated;

-- ---------- Saving an upload -----------------------------------------

-- Saves the times from one results PDF.
--   p_rows:    [{"swimmer_id", "course", "stroke", "distance", "time_cs"}, ...]
--   p_aliases: [{"name_key", "swimmer_id"}, ...] names the coach linked
-- Returns {"import_id", "added", "already_saved", "new_pbs", "skipped"}.
create function public.import_swim_results(
  p_club_id   uuid,
  p_meet_name text,
  p_swim_date date,
  p_rows      jsonb,
  p_aliases   jsonb default '[]',
  p_file_name text default null,
  p_event_id  uuid default null
)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_meet text := regexp_replace(trim(coalesce(p_meet_name, '')), '\s+', ' ', 'g');
  v_import uuid;
  v_row jsonb;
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
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'There are no times to save.';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'That is too many times for one upload.';
  end if;
  if p_event_id is not null
     and not exists (select 1 from public.events where id = p_event_id and club_id = p_club_id) then
    raise exception 'Pick a meet from this club.';
  end if;

  insert into public.result_imports (club_id, meet_name, swim_date, file_name, imported_by)
  values (p_club_id, v_meet, p_swim_date, nullif(trim(p_file_name), ''), auth.uid())
  returning id into v_import;

  for v_row in select * from jsonb_array_elements(p_rows) loop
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
      (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date,
       event_id, source, entered_by, import_id)
    values
      (p_club_id, v_swimmer.id, v_course, v_stroke, v_distance, v_time, v_meet, p_swim_date,
       p_event_id, 'import', auth.uid(), v_import)
    returning id into v_id;

    insert into public.result_notifications (club_id, swimmer_id, result_id, meet_name, is_pb)
    values (p_club_id, v_swimmer.id, v_id, v_meet, v_best is null or v_time < v_best);

    v_added := v_added + 1;
    if v_best is not null and v_time < v_best then
      v_pbs := v_pbs + 1;
    end if;
  end loop;

  -- Remember the names the coach linked, for next time.
  insert into public.swimmer_name_aliases (club_id, name_key, swimmer_id, created_by)
  select p_club_id, a->>'name_key', s.id, auth.uid()
    from jsonb_array_elements(coalesce(p_aliases, '[]')) a
    join public.swimmers s on s.id = (a->>'swimmer_id')::uuid and s.club_id = p_club_id
   where length(coalesce(a->>'name_key', '')) > 0
  on conflict (club_id, name_key) do update set swimmer_id = excluded.swimmer_id;

  if v_added = 0 then
    -- Nothing new: don't list an empty upload.
    delete from public.result_imports where id = v_import;
    v_import := null;
  else
    update public.result_imports set added_count = v_added where id = v_import;
  end if;

  return jsonb_build_object(
    'import_id', v_import, 'added', v_added, 'already_saved', v_dupes,
    'new_pbs', v_pbs, 'skipped', v_skipped);
end;
$$;

-- Removes every time an upload added (times changed by hand since then
-- go too). The history list keeps a copy of each removed time.
create function public.undo_result_import(p_import_id uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_import public.result_imports;
  v_count integer;
begin
  perform public.require_signed_in();
  select * into v_import from public.result_imports where id = p_import_id;
  if v_import.id is null then
    raise exception 'That upload was already undone.';
  end if;
  if not public.is_coach(v_import.club_id) then
    raise exception 'Only coaches can undo an upload.' using errcode = '42501';
  end if;
  delete from public.swim_results where import_id = p_import_id;
  get diagnostics v_count = row_count;
  delete from public.result_imports where id = p_import_id;
  return v_count;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.set_club_team_names(uuid, text[]),
  public.register_club(text, text, text, text[]),
  public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid),
  public.undo_result_import(uuid)
from public, anon;

grant execute on function
  public.set_club_team_names(uuid, text[]),
  public.register_club(text, text, text, text[]),
  public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid),
  public.undo_result_import(uuid)
to authenticated;
