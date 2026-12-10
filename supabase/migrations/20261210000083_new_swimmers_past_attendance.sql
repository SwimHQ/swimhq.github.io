-- =====================================================================
-- SwimHQ update: mark new swimmers on past days
-- =====================================================================
-- Plain-English summary:
--   * Before, a swimmer only showed on a session's attendance list from
--     the day they were added to the app (their "joined" day). So a new
--     swimmer couldn't be marked on earlier days (Miguel, 2026-12-10).
--   * Now a past session's list also shows swimmers who joined that
--     group LATER (it must be the first group they joined). They are
--     listed as "Joined later" and start as "Not marked", not Absent,
--     so nothing changes for them unless a coach picks a mark.
--   * Only marks a coach picks are saved. Unmarked days don't count in
--     anyone's attendance %.
--   * The 7-day rule stays: sessions older than 7 days can only be
--     changed by the head coach.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- Did this swimmer join this session's group only AFTER the session's
-- day? True when the first group they ever joined is the session's
-- group and that move is dated after the session. Swimmers who left the
-- club are not included.
create or replace function public.joined_after_session(p_session_id uuid, p_swimmer_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select f.to_group_id = s.group_id and f.effective_date > s.session_date
    from public.sessions s
    join public.swimmers sw on sw.id = p_swimmer_id
                           and sw.club_id = s.club_id
                           and sw.status <> 'left'
    cross join lateral (
      select m.to_group_id, m.effective_date
      from public.group_moves m
      where m.swimmer_id = p_swimmer_id
        and m.status in ('done', 'scheduled')
        and m.to_group_id is not null
      order by m.effective_date, m.recorded_at
      limit 1
    ) f
    where s.id = p_session_id), false)
$$;

-- Which swimmers on a session's list joined its group only after that
-- day (the app lists them as "Joined later", starting as Not marked).
create or replace function public.session_joined_later(p_session_id uuid)
returns setof uuid language plpgsql stable security definer set search_path = public as $$
declare
  v_session public.sessions;
begin
  perform public.require_signed_in();
  select * into v_session from public.sessions where id = p_session_id;
  if v_session.id is null then
    raise exception 'That session no longer exists.';
  end if;
  if not (public.is_coach(v_session.club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see the attendance list.' using errcode = '42501';
  end if;

  return query
  select s.id
  from public.swimmers s
  where s.club_id = v_session.club_id
    and public.swimmer_group_on(s.id, v_session.session_date) is null
    and public.joined_after_session(p_session_id, s.id)
    and public.expected_at_session(p_session_id, s.id);
end;
$$;

-- The list for one session: the group's expected swimmers that day,
-- ticked swimmers from other groups, swimmers who joined the group
-- later, and anyone already marked.
create or replace function public.session_roster(p_session_id uuid)
returns table (
  swimmer_id     uuid,
  first_name     text,
  last_name      text,
  birth_date     date,
  status         text,   -- empty = not marked yet
  excuse_reason  text,
  note           text,
  marked_at      timestamptz,
  marked_by_name text
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_session public.sessions;
begin
  perform public.require_signed_in();
  select * into v_session from public.sessions where id = p_session_id;
  if v_session.id is null then
    raise exception 'That session no longer exists.';
  end if;
  if not (public.is_coach(v_session.club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see the attendance list.' using errcode = '42501';
  end if;

  return query
  select s.id, s.first_name, s.last_name, s.birth_date,
         a.status::text, a.excuse_reason::text, a.note, a.marked_at,
         nullif(p.full_name, '')
  from public.swimmers s
  left join public.attendance a on a.session_id = p_session_id and a.swimmer_id = s.id
  left join public.profiles p on p.id = a.marked_by
  where s.club_id = v_session.club_id
    and ((public.swimmer_group_on(s.id, v_session.session_date) = v_session.group_id
          and public.expected_at_session(p_session_id, s.id))
         or s.id in (select public.session_guests(p_session_id))
         or s.id in (select public.session_joined_later(p_session_id))
         or a.id is not null)
  order by s.last_name, s.first_name;
end;
$$;

-- Saving marks: a swimmer who joined the group later may be marked too.
create or replace function public.save_attendance(p_session_id uuid, p_marks jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_session public.sessions := public.require_attendance_taker(p_session_id);
  v_mark jsonb;
  v_swimmer uuid;
  v_status public.attendance_status;
  v_reason public.excuse_reason;
  v_count integer := 0;
begin
  if p_marks is null or jsonb_typeof(p_marks) <> 'array' then
    raise exception 'Nothing to save.';
  end if;
  for v_mark in select * from jsonb_array_elements(p_marks) loop
    v_swimmer := (v_mark ->> 'swimmer_id')::uuid;
    v_status := (v_mark ->> 'status')::public.attendance_status;
    v_reason := nullif(v_mark ->> 'excuse_reason', '')::public.excuse_reason;
    if v_status = 'excused' and v_reason is null then
      raise exception 'Pick a reason (Medical, School or Family) for every Excused swimmer.';
    end if;
    if v_status <> 'excused' then
      v_reason := null;
    end if;
    if public.swimmer_group_on(v_swimmer, v_session.session_date) is distinct from v_session.group_id
       and not public.ticked_at_session(p_session_id, v_swimmer)
       and not (public.swimmer_group_on(v_swimmer, v_session.session_date) is null
                and public.joined_after_session(p_session_id, v_swimmer))
       and not exists (select 1 from public.attendance
                       where session_id = p_session_id and swimmer_id = v_swimmer) then
      raise exception 'A swimmer on this list wasn''t in this group on that day.';
    end if;
    if not exists (select 1 from public.swimmers where id = v_swimmer and club_id = v_session.club_id) then
      raise exception 'A swimmer on this list isn''t in this club.';
    end if;

    insert into public.attendance
      (club_id, session_id, swimmer_id, status, excuse_reason, note, marked_by, marked_at)
    values
      (v_session.club_id, p_session_id, v_swimmer, v_status, v_reason,
       nullif(trim(v_mark ->> 'note'), ''), auth.uid(), now())
    on conflict (session_id, swimmer_id) do update
      set status = excluded.status,
          excuse_reason = excluded.excuse_reason,
          note = excluded.note,
          marked_by = excluded.marked_by,
          marked_at = excluded.marked_at
      where attendance.status is distinct from excluded.status
         or attendance.excuse_reason is distinct from excluded.excuse_reason
         or attendance.note is distinct from excluded.note;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.joined_after_session(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.session_joined_later(uuid) from public, anon;
grant execute on function public.session_joined_later(uuid) to authenticated;
