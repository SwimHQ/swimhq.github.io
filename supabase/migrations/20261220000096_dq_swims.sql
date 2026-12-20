-- Disqualified (DQ) swims, for the Meet report.
--
-- Miguel (2026-12-20): a swimmer who was DQ'd still shows in the meet
-- report, with "DQ" as the rank, and nothing is worked out from a DQ
-- (no time, no drop, no points, no medals, no best times).
--
-- So DQ swims live in their own table, NOT in swim_results: best times,
-- Team Rankings, Hall of Fame, leaderboards and graphs never see them.
-- Only coaches (and the superadmin) can read them; the Meet report is a
-- coach screen.
--
-- A DQ goes with its upload: undoing the upload removes it too. When a
-- results PDF is uploaded again (nothing new to save), DQs are kept with
-- no upload, and the same DQ is never saved twice.
--
-- Safe to run twice.

create table if not exists public.dq_swims (
  id           uuid primary key default gen_random_uuid(),
  club_id      uuid not null references public.clubs (id) on delete cascade,
  swimmer_id   uuid not null references public.swimmers (id) on delete cascade,
  import_id    uuid references public.result_imports (id) on delete cascade,
  course       public.pool_course not null,
  stroke       text not null check (stroke in ('free', 'back', 'breast', 'fly', 'im')),
  distance     integer not null check (distance > 0),
  meet_name    text not null,
  swim_date    date not null,
  end_date     date,
  -- The entry time printed in the results, if any (shown, never used).
  seed_cs      integer check (seed_cs is null or seed_cs > 0),
  -- "Women 11-12" as printed, for "Women 11-12 100 Breast".
  event_group  text check (event_group is null or length(event_group) <= 40),
  created_by   uuid references auth.users (id) on delete set null,
  created_at   timestamptz not null default now()
);
create unique index if not exists dq_swims_once_idx
  on public.dq_swims (club_id, swimmer_id, meet_name, swim_date, course, stroke, distance);
create index if not exists dq_swims_import_idx on public.dq_swims (import_id);

alter table public.dq_swims enable row level security;

drop policy if exists "Coaches see DQ swims" on public.dq_swims;
create policy "Coaches see DQ swims" on public.dq_swims
  for select to authenticated using (public.is_coach(club_id) or public.is_superadmin());

revoke all on public.dq_swims from anon;
revoke insert, update, delete on public.dq_swims from authenticated;
grant select on public.dq_swims to authenticated;

-- Saves the DQ swims read from a results PDF. p_rows: [{swimmer_id,
-- course, stroke, distance, seed_cs, event_group}]. Every DQ is saved
-- on the meet's first day (like the meet report reads it). Returns how
-- many were new.
create or replace function public.save_dq_swims(
  p_club_id   uuid,
  p_import_id uuid,
  p_meet_name text,
  p_swim_date date,
  p_end_date  date,
  p_rows      jsonb
)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_row jsonb;
  v_count integer := 0;
  v_n integer;
  v_meet text := nullif(regexp_replace(trim(coalesce(p_meet_name, '')), '\s+', ' ', 'g'), '');
  v_end date := case when p_end_date > p_swim_date then p_end_date end;
  v_course text;
  v_stroke text;
  v_distance integer;
  v_seed integer;
  v_group text;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches of this club can upload results.' using errcode = '42501';
  end if;
  if v_meet is null or p_swim_date is null then
    raise exception 'The meet needs a name and a date.';
  end if;
  if p_import_id is not null and not exists (
    select 1 from public.result_imports i where i.id = p_import_id and i.club_id = p_club_id
  ) then
    raise exception 'That upload is not from this club.' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) is distinct from 'array' then
    return 0;
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    v_course := v_row->>'course';
    v_stroke := v_row->>'stroke';
    continue when v_course is null or v_course not in ('lcm', 'scm');
    continue when v_stroke is null or v_stroke not in ('free', 'back', 'breast', 'fly', 'im');
    continue when (v_row->>'distance') !~ '^\d{2,4}$';
    v_distance := (v_row->>'distance')::integer;
    v_seed := case when (v_row->>'seed_cs') ~ '^\d{1,7}$'
                    and (v_row->>'seed_cs')::integer > 0
                   then (v_row->>'seed_cs')::integer end;
    v_group := nullif(regexp_replace(trim(coalesce(v_row->>'event_group', '')), '\s+', ' ', 'g'), '');
    if v_group is not null and length(v_group) > 40 then
      v_group := null;
    end if;
    -- Only the club's own swimmers.
    continue when not exists (
      select 1 from public.swimmers s
       where s.id = (v_row->>'swimmer_id')::uuid and s.club_id = p_club_id);
    insert into public.dq_swims
      (club_id, swimmer_id, import_id, course, stroke, distance, meet_name,
       swim_date, end_date, seed_cs, event_group, created_by)
    values
      (p_club_id, (v_row->>'swimmer_id')::uuid, p_import_id, v_course::public.pool_course,
       v_stroke, v_distance, v_meet, p_swim_date, v_end, v_seed, v_group, auth.uid())
    on conflict (club_id, swimmer_id, meet_name, swim_date, course, stroke, distance)
    do nothing;
    get diagnostics v_n = row_count;
    v_count := v_count + v_n;
  end loop;
  return v_count;
end;
$$;

revoke execute on function public.save_dq_swims(uuid, uuid, text, date, date, jsonb) from public, anon;
grant execute on function public.save_dq_swims(uuid, uuid, text, date, date, jsonb) to authenticated;
