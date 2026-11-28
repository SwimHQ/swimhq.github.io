-- =====================================================================
-- SwimBase update: read meet results (and relays) from Hy-Tek PDFs
-- =====================================================================
-- Plain-English summary:
--   * Each club can list the names its team goes by in meet results
--     (for example XSSJ, XSSC or "XS Swim Club"). The head coach sets
--     them when registering the club or later in the Club tab. The upload
--     screen uses them to find the club's swimmers in the results.
--   * Coaches (head coach and assistants) upload a Hy-Tek results PDF.
--     The app reads it, then the coach checks the list and saves. All the
--     times are saved in one go by import_swim_results().
--   * Relays are saved too: the event (e.g. Boys 15-17 200 Medley Relay),
--     the team (A, B, ...), the time, and the swimmers in order. These are
--     kept for Team Records. A relay swimmer who isn't in the app keeps
--     the printed name.
--   * A name in the results that isn't found can be added as a new
--     swimmer, linked to an existing swimmer ("same as"), or skipped.
--     A link is remembered, so the next upload finds that name by itself.
--   * The same time saved twice (same swimmer, event, time and day) is
--     skipped, so uploading a PDF again does no harm.
--   * Each upload is listed with who did it. A coach can undo an upload,
--     which removes the times and relays it added.
--   * New individual times go to the push notification waiting list,
--     like times typed in by hand.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- ---------- Team names in results ------------------------------------

alter table public.clubs add column if not exists team_names text[] not null default '{}';
grant update (team_names) on public.clubs to authenticated;

-- Tidies a list of team names: trims, drops blanks and repeats, and
-- keeps the first spelling of each name (XSSJ, not a later xssj).
create or replace function public.clean_team_names(p_names text[])
returns text[] language sql immutable as $$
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
create or replace function public.set_club_team_names(p_club_id uuid, p_names text[])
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
drop function if exists public.register_club(text, text, text);
create or replace function public.register_club(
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
create table if not exists public.swimmer_name_aliases (
  club_id     uuid not null references public.clubs (id) on delete cascade,
  name_key    text not null check (length(name_key) > 0),
  swimmer_id  uuid not null,
  created_by  uuid references auth.users (id) on delete set null,
  created_at  timestamptz not null default now(),
  primary key (club_id, name_key),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);

-- ---------- Uploads --------------------------------------------------

create table if not exists public.result_imports (
  id           uuid primary key default gen_random_uuid(),
  club_id      uuid not null references public.clubs (id) on delete cascade,
  meet_name    text not null,
  swim_date    date not null,
  file_name    text,
  added_count  integer not null default 0,
  imported_by  uuid references auth.users (id) on delete set null,
  created_at   timestamptz not null default now()
);
alter table public.result_imports add column if not exists relay_count integer not null default 0;
create index if not exists result_imports_club_idx on public.result_imports (club_id, created_at desc);

-- Which upload a time came from (empty for times typed in by hand).
alter table public.swim_results
  add column if not exists import_id uuid references public.result_imports (id) on delete set null;
create index if not exists swim_results_import_idx on public.swim_results (import_id);

-- ---------- Relays ---------------------------------------------------

-- One relay swim by one of the club's relay teams.
create table if not exists public.relay_results (
  id            uuid primary key default gen_random_uuid(),
  club_id       uuid not null references public.clubs (id) on delete cascade,
  course        public.pool_course not null,
  -- free, medley, or a one-stroke relay (back, breast, fly).
  stroke        text not null check (stroke in ('free', 'medley', 'back', 'breast', 'fly')),
  distance      integer not null check (distance > 0),      -- whole relay: 200 for 4 x 50
  leg_distance  integer not null check (leg_distance > 0),  -- 50 for 4 x 50
  gender        text not null check (gender in ('male', 'female', 'mixed')),
  -- The age group as printed, e.g. '11 & Under' or '15-17' ('' = open).
  age_group     text not null default '',
  relay_letter  text not null default 'A',
  time_cs       integer not null check (time_cs > 0 and time_cs < 360000),
  meet_name     text not null check (length(trim(meet_name)) > 0),
  swim_date     date not null,
  event_id      uuid references public.events (id) on delete set null,
  import_id     uuid references public.result_imports (id) on delete cascade,
  source        text not null default 'import' check (source in ('manual', 'import')),
  entered_by    uuid references auth.users (id) on delete set null,
  created_at    timestamptz not null default now()
);
create index if not exists relay_results_club_idx
  on public.relay_results (club_id, course, stroke, distance, gender, time_cs);

-- The swimmers of a relay, in order. swimmer_id is empty when the
-- swimmer isn't in the app (the printed name is kept either way).
create table if not exists public.relay_legs (
  relay_id      uuid not null references public.relay_results (id) on delete cascade,
  leg           integer not null check (leg between 1 and 8),
  swimmer_id    uuid references public.swimmers (id) on delete set null,
  printed_name  text not null,
  age           integer,
  primary key (relay_id, leg)
);
create index if not exists relay_legs_swimmer_idx on public.relay_legs (swimmer_id);

-- ---------- Privacy rules --------------------------------------------

alter table public.swimmer_name_aliases enable row level security;
alter table public.result_imports       enable row level security;
alter table public.relay_results        enable row level security;
alter table public.relay_legs           enable row level security;

drop policy if exists "Coaches see remembered names" on public.swimmer_name_aliases;
create policy "Coaches see remembered names" on public.swimmer_name_aliases
  for select to authenticated using (public.is_coach(club_id));

drop policy if exists "Coaches see uploads" on public.result_imports;
create policy "Coaches see uploads" on public.result_imports
  for select to authenticated using (public.is_coach(club_id) or public.is_superadmin());

-- Relays are club results (for Team Records): everyone in the club sees them.
drop policy if exists "Club members see relays" on public.relay_results;
create policy "Club members see relays" on public.relay_results
  for select to authenticated using (public.is_club_member(club_id) or public.is_superadmin());

drop policy if exists "Club members see relay swimmers" on public.relay_legs;
create policy "Club members see relay swimmers" on public.relay_legs
  for select to authenticated using (exists (
    select 1 from public.relay_results r
     where r.id = relay_id and (public.is_club_member(r.club_id) or public.is_superadmin())));

revoke all on public.swimmer_name_aliases, public.result_imports,
  public.relay_results, public.relay_legs from anon;
revoke insert, update, delete on public.swimmer_name_aliases, public.result_imports,
  public.relay_results, public.relay_legs from authenticated;
grant select on public.swimmer_name_aliases, public.result_imports,
  public.relay_results, public.relay_legs to authenticated;

-- ---------- Saving an upload -----------------------------------------

-- Saves the times from one results PDF.
--   p_rows:    [{"swimmer_id", "course", "stroke", "distance", "time_cs"}, ...]
--   p_aliases: [{"name_key", "swimmer_id"}, ...] names the coach linked
--   p_relays:  [{"course", "stroke", "distance", "leg_distance", "gender",
--                "age_group", "relay_letter", "time_cs",
--                "legs": [{"leg", "swimmer_id" (or null), "name", "age"}]}, ...]
-- Returns {"import_id", "added", "already_saved", "new_pbs", "skipped",
--          "relays_added", "relays_already_saved"}.
drop function if exists public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid);
create or replace function public.import_swim_results(
  p_club_id   uuid,
  p_meet_name text,
  p_swim_date date,
  p_rows      jsonb,
  p_aliases   jsonb default '[]',
  p_file_name text default null,
  p_event_id  uuid default null,
  p_relays    jsonb default '[]'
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

  insert into public.result_imports (club_id, meet_name, swim_date, file_name, imported_by)
  values (p_club_id, v_meet, p_swim_date, nullif(trim(p_file_name), ''), auth.uid())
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
       time_cs, meet_name, swim_date, event_id, import_id, source, entered_by)
    values
      (p_club_id, v_course, v_row->>'stroke', (v_row->>'distance')::integer,
       (v_row->>'leg_distance')::integer, v_row->>'gender', coalesce(trim(v_row->>'age_group'), ''),
       coalesce(nullif(trim(v_row->>'relay_letter'), ''), 'A'), v_time, v_meet, p_swim_date,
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

-- Removes every time and relay an upload added (times changed by hand
-- since then go too). The history list keeps a copy of each removed time.
create or replace function public.undo_result_import(p_import_id uuid)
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
  -- Its relays go with it (on delete cascade).
  delete from public.result_imports where id = p_import_id;
  return v_count;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.set_club_team_names(uuid, text[]),
  public.register_club(text, text, text, text[]),
  public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid, jsonb),
  public.undo_result_import(uuid)
from public, anon;

grant execute on function
  public.set_club_team_names(uuid, text[]),
  public.register_club(text, text, text, text[]),
  public.import_swim_results(uuid, text, date, jsonb, jsonb, text, uuid, jsonb),
  public.undo_result_import(uuid)
to authenticated;
