-- Meet programs and timelines on meets (2026-12-18).
--
-- Coaches upload PDFs (the Hy-Tek meet program / heat sheet, session
-- timelines) to a meet on the calendar. Everyone in the club can open
-- them. When the file is a meet program, the app reads it and saves the
-- event, heat and lane of each swimmer going to the meet, so swimmers and
-- parents see a card with their swims next to the name at the top.
--
-- The PDFs themselves go in a private Supabase Storage bucket
-- "meet-files", in a folder per club: <club id>/<event id>/<file>.
--
-- Safe to run more than once.

-- ---------- Files on a meet -----------------------------------------------

create table if not exists public.event_files (
  id           uuid primary key default gen_random_uuid(),
  event_id     uuid not null,
  club_id      uuid not null,
  -- 'program' (meet program / heat sheet), 'timeline', or 'other'.
  kind         text not null check (kind in ('program', 'timeline', 'other')),
  file_name    text not null check (length(file_name) between 1 and 200),
  -- Where the file is in the "meet-files" bucket.
  path         text not null unique,
  -- "DAY 3 AM" for a meet program.
  session      text check (session is null or length(session) <= 120),
  uploaded_by  uuid references auth.users (id) on delete set null,
  uploaded_at  timestamptz not null default now(),
  foreign key (event_id, club_id) references public.events (id, club_id) on delete cascade
);
create index if not exists event_files_event_idx on public.event_files (event_id);

alter table public.event_files enable row level security;
drop policy if exists "Club members see meet files" on public.event_files;
create policy "Club members see meet files" on public.event_files
  for select to authenticated
  using (public.is_club_member(club_id) or public.is_superadmin());
revoke all on public.event_files from anon;
revoke insert, update, delete on public.event_files from authenticated;
grant select on public.event_files to authenticated;

-- ---------- Each swimmer's swims, read from a meet program ---------------

create table if not exists public.event_program_swims (
  id            bigint generated always as identity primary key,
  file_id       uuid not null references public.event_files (id) on delete cascade,
  event_id      uuid not null,
  club_id       uuid not null,
  swimmer_id    uuid not null,
  sort          integer not null default 0,
  session       text,
  event_number  text not null,
  age_group     text,
  race          text,
  heat          integer,
  lane          integer,
  seed          text,
  -- The relay team ("Pasig City A") when the swim is a relay leg.
  relay_team    text,
  foreign key (event_id, club_id) references public.events (id, club_id) on delete cascade,
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists event_program_swims_swimmer_idx on public.event_program_swims (swimmer_id);
create index if not exists event_program_swims_file_idx on public.event_program_swims (file_id);

alter table public.event_program_swims enable row level security;
drop policy if exists "See program swims" on public.event_program_swims;
create policy "See program swims" on public.event_program_swims
  for select to authenticated
  using (public.is_coach(club_id) or public.can_see_swimmer(swimmer_id) or public.is_superadmin());
revoke all on public.event_program_swims from anon;
revoke insert, update, delete on public.event_program_swims from authenticated;
grant select on public.event_program_swims to authenticated;

-- ---------- Saving and deleting -------------------------------------------

-- Saves an uploaded file (already in storage at p_path) on a meet. For a
-- meet program, p_swims is a list of
--   {swimmer_id, sort, event_number, age_group, race, heat, lane, seed, relay_team}
-- Coaches of the meet's club only. Returns the new file's id.
create or replace function public.add_event_file(
  p_event_id  uuid,
  p_kind      text,
  p_file_name text,
  p_path      text,
  p_session   text,
  p_swims     jsonb
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_id   uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.events where id = p_event_id;
  if v_club is null then
    raise exception 'That event no longer exists.';
  end if;
  if not public.is_coach(v_club) then
    raise exception 'Only the club''s coaches can add meet files.' using errcode = '42501';
  end if;
  if p_path is null or p_path not like v_club::text || '/' || p_event_id::text || '/%' then
    raise exception 'The file is in the wrong folder.';
  end if;

  insert into public.event_files (event_id, club_id, kind, file_name, path, session, uploaded_by)
  values (p_event_id, v_club, coalesce(p_kind, 'other'), left(trim(p_file_name), 200), p_path,
          nullif(left(trim(coalesce(p_session, '')), 120), ''), auth.uid())
  returning id into v_id;

  if p_swims is not null and jsonb_typeof(p_swims) = 'array' then
    insert into public.event_program_swims
      (file_id, event_id, club_id, swimmer_id, sort, session, event_number,
       age_group, race, heat, lane, seed, relay_team)
    select v_id, p_event_id, v_club, (s->>'swimmer_id')::uuid,
           coalesce((s->>'sort')::integer, 0),
           nullif(left(trim(coalesce(p_session, '')), 120), ''),
           left(s->>'event_number', 10), left(s->>'age_group', 60), left(s->>'race', 60),
           (s->>'heat')::integer, (s->>'lane')::integer, left(s->>'seed', 20),
           left(s->>'relay_team', 80)
      from jsonb_array_elements(p_swims) s
      -- Only swimmers of this club.
      join public.swimmers sw on sw.id = (s->>'swimmer_id')::uuid and sw.club_id = v_club;
  end if;
  return v_id;
end $$;

-- Deletes a file from a meet (and the swims read from it). Returns where
-- it was in storage, so the app can delete the PDF too.
create or replace function public.delete_event_file(p_file_id uuid)
returns text
language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_path text;
begin
  perform public.require_signed_in();
  select club_id, path into v_club, v_path from public.event_files where id = p_file_id;
  if v_club is null then
    return null;
  end if;
  if not public.is_coach(v_club) then
    raise exception 'Only the club''s coaches can delete meet files.' using errcode = '42501';
  end if;
  delete from public.event_files where id = p_file_id;
  return v_path;
end $$;

-- A swimmer's swims at meets that haven't ended yet, soonest first, for
-- the card next to their name.
create or replace function public.swimmer_meet_swims(p_swimmer_id uuid)
returns table (
  event_id      uuid,
  title         text,
  start_date    date,
  end_date      date,
  session       text,
  event_number  text,
  age_group     text,
  race          text,
  heat          integer,
  lane          integer,
  seed          text,
  relay_team    text,
  sort          integer
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.can_see_swimmer(p_swimmer_id) or public.is_superadmin()) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  return query
  select e.id, e.title, e.start_date, e.end_date, p.session, p.event_number,
         p.age_group, p.race, p.heat, p.lane, p.seed, p.relay_team, p.sort
    from public.event_program_swims p
    join public.events e on e.id = p.event_id
    join public.event_files f on f.id = p.file_id
   where p.swimmer_id = p_swimmer_id
     and e.end_date >= (now() at time zone 'Asia/Manila')::date
   order by e.start_date, f.uploaded_at, p.sort;
end $$;

revoke execute on function public.add_event_file(uuid, text, text, text, text, jsonb) from public, anon;
revoke execute on function public.delete_event_file(uuid) from public, anon;
revoke execute on function public.swimmer_meet_swims(uuid) from public, anon;
grant execute on function public.add_event_file(uuid, text, text, text, text, jsonb) to authenticated;
grant execute on function public.delete_event_file(uuid) to authenticated;
grant execute on function public.swimmer_meet_swims(uuid) to authenticated;

-- ---------- The storage bucket --------------------------------------------

-- The club a file in "meet-files" belongs to: the first folder of its
-- name, or null when that isn't a club id.
create or replace function public.meet_file_club(p_name text)
returns uuid language plpgsql immutable set search_path = public as $$
begin
  return split_part(p_name, '/', 1)::uuid;
exception when others then
  return null;
end $$;

-- Only on Supabase (the test database has no storage).
do $$
begin
  if to_regclass('storage.buckets') is null then
    return;
  end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('meet-files', 'meet-files', false, 15728640,
          array['application/pdf', 'image/png', 'image/jpeg'])
  on conflict (id) do update
    set public = false,
        file_size_limit = excluded.file_size_limit,
        allowed_mime_types = excluded.allowed_mime_types;

  execute 'drop policy if exists "Club members read meet files" on storage.objects';
  execute $p$create policy "Club members read meet files" on storage.objects
    for select to authenticated
    using (bucket_id = 'meet-files'
           and (public.is_club_member(public.meet_file_club(name)) or public.is_superadmin()))$p$;
  execute 'drop policy if exists "Coaches add meet files" on storage.objects';
  execute $p$create policy "Coaches add meet files" on storage.objects
    for insert to authenticated
    with check (bucket_id = 'meet-files' and public.is_coach(public.meet_file_club(name)))$p$;
  execute 'drop policy if exists "Coaches delete meet files" on storage.objects';
  execute $p$create policy "Coaches delete meet files" on storage.objects
    for delete to authenticated
    using (bucket_id = 'meet-files' and public.is_coach(public.meet_file_club(name)))$p$;
end $$;
