-- =====================================================================
-- SwimHQ update: "Can't make it"
-- =====================================================================
-- Plain-English summary:
--   * A swimmer, or a parent for their own child, can tell the coaches
--     ahead of time that they will miss training, with a reason:
--     Medical, School or Family, and a short message if they like.
--   * The coaches see the reason and message on the attendance list. It
--     doesn't set a mark: the coach decides if it is Excused or Absent.
--   * It works for sessions that haven't ended yet, and can be taken back
--     until then. Once attendance is taken, only a coach can change it.
--   * Only the coaches, the swimmer and their parents can see it. Other
--     swimmers and other parents can't.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create table if not exists public.absence_notices (
  session_id  uuid not null,
  swimmer_id  uuid not null,
  club_id     uuid not null,
  reason      public.excuse_reason not null,
  created_by  uuid references auth.users (id) on delete set null,
  created_at  timestamptz not null default now(),
  primary key (session_id, swimmer_id),
  foreign key (session_id, club_id) references public.sessions (id, club_id) on delete cascade,
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
-- The family's own words, up to 200 letters (empty = none).
alter table public.absence_notices add column if not exists note text;
create index if not exists absence_notices_swimmer_idx on public.absence_notices (swimmer_id);

-- ---------- Privacy rules ---------------------------------------------

alter table public.absence_notices enable row level security;
drop policy if exists "Coaches and the family see absence notices" on public.absence_notices;
create policy "Coaches and the family see absence notices" on public.absence_notices
  for select to authenticated using (
    public.is_coach(club_id) or public.is_superadmin() or public.is_self_or_parent_of(swimmer_id));

-- Reading only. Every change goes through the functions below.
revoke all on public.absence_notices from anon;
revoke insert, update, delete on public.absence_notices from authenticated;
grant select on public.absence_notices to authenticated;

-- ---------- Telling the coaches ---------------------------------------

-- Stops unless the signed-in person is this swimmer or their parent, and
-- the session is one of theirs that hasn't ended or been marked yet.
create or replace function public.require_open_absence(p_swimmer_id uuid, p_session_id uuid)
returns public.sessions language plpgsql stable security definer set search_path = public as $$
declare
  v_session public.sessions;
  v_tz text;
begin
  perform public.require_signed_in();
  if not public.is_self_or_parent_of(p_swimmer_id) then
    raise exception 'Only the swimmer or their parent can do this.' using errcode = '42501';
  end if;
  select s.* into v_session
    from public.sessions s
    join public.swimmers sw on sw.id = p_swimmer_id and sw.club_id = s.club_id and sw.status <> 'left'
   where s.id = p_session_id;
  if v_session.id is null then
    raise exception 'That session is no longer on the schedule.';
  end if;
  select coalesce(timezone, 'Asia/Manila') into v_tz from public.clubs where id = v_session.club_id;
  if v_session.session_date + v_session.end_time <= now() at time zone v_tz then
    raise exception 'The % session is already over. Please talk to the coach.',
      to_char(v_session.session_date, 'Dy DD Mon');
  end if;
  if exists (select 1 from public.attendance
              where session_id = p_session_id and swimmer_id = p_swimmer_id) then
    raise exception 'Attendance for the % session is already taken. Please talk to the coach.',
      to_char(v_session.session_date, 'Dy DD Mon');
  end if;
  return v_session;
end;
$$;

-- Tells the coaches this swimmer will miss these sessions. Saying it again
-- changes the reason and message. All or nothing. Returns how many sessions.
drop function if exists public.report_absence(uuid, uuid[], text);
create or replace function public.report_absence(
  p_swimmer_id uuid, p_session_ids uuid[], p_reason text, p_note text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_session public.sessions;
  v_id uuid;
  v_count integer := 0;
  v_note text := nullif(trim(p_note), '');
begin
  if length(v_note) > 200 then
    raise exception 'Please keep the message to 200 letters.';
  end if;
  if p_reason is null or p_reason not in ('medical', 'school', 'family') then
    raise exception 'Pick a reason: Medical, School or Family.';
  end if;
  if coalesce(cardinality(p_session_ids), 0) = 0 then
    raise exception 'Pick at least one training session.';
  end if;
  if cardinality(p_session_ids) > 60 then
    raise exception 'Pick up to 60 sessions at a time.';
  end if;
  for v_id in select distinct x from unnest(p_session_ids) x loop
    v_session := public.require_open_absence(p_swimmer_id, v_id);
    if v_session.status = 'cancelled' then
      raise exception 'The % session was cancelled, so there is nothing to miss.',
        to_char(v_session.session_date, 'Dy DD Mon');
    end if;
    if not ((public.swimmer_group_on(p_swimmer_id, v_session.session_date) is not distinct from v_session.group_id
             and public.expected_at_session(v_id, p_swimmer_id))
            or public.ticked_at_session(v_id, p_swimmer_id)) then
      raise exception 'The % session isn''t one of this swimmer''s sessions.',
        to_char(v_session.session_date, 'Dy DD Mon');
    end if;
    insert into public.absence_notices (session_id, swimmer_id, club_id, reason, note, created_by)
    values (v_id, p_swimmer_id, v_session.club_id, p_reason::public.excuse_reason, v_note, auth.uid())
    on conflict (session_id, swimmer_id) do update
      set reason = excluded.reason, note = excluded.note, created_by = excluded.created_by, created_at = now();
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- Takes it back: the swimmer can make it after all.
create or replace function public.cancel_absence(p_swimmer_id uuid, p_session_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_open_absence(p_swimmer_id, p_session_id);
  delete from public.absence_notices
   where session_id = p_session_id and swimmer_id = p_swimmer_id;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.require_open_absence(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.report_absence(uuid, uuid[], text, text) from public, anon;
revoke execute on function public.cancel_absence(uuid, uuid) from public, anon;
grant execute on function public.report_absence(uuid, uuid[], text, text) to authenticated;
grant execute on function public.cancel_absence(uuid, uuid) to authenticated;
