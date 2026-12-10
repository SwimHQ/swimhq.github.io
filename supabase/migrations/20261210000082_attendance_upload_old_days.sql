-- Attendance PDF upload: old days for every coach.
--
-- Before, a sheet's days more than 7 days ago were skipped unless the head
-- coach uploaded it, so an assistant uploading last month's sheet saved
-- almost nothing (Miguel, 2026-12-10: October and November missing).
-- Now any coach's upload fills old days that have no mark yet. Changing
-- a mark older than 7 days (the "Replace" switch) is still head coach
-- only; those are counted as skipped.
--
-- Safe to run twice. Same function as attendance_pdf_upload.sql, so that
-- file must have been run first.


create or replace function public.import_attendance_sheet(
  p_club_id uuid,
  p_marks jsonb,
  p_replace boolean default false,
  p_aliases jsonb default '[]'
)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_today date;
  v_head boolean;
  v_mark jsonb;
  v_swimmer uuid;
  v_day date;
  v_status public.attendance_status;
  v_group uuid;
  v_session uuid;
  v_rows integer;
  v_saved integer := 0;
  v_kept integer := 0;
  v_added integer := 0;
  v_no_group integer := 0;
  v_too_old integer := 0;
  v_not_yet integer := 0;
  v_fill_only boolean;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches can upload attendance.' using errcode = '42501';
  end if;
  if p_marks is null or jsonb_typeof(p_marks) <> 'array' or jsonb_array_length(p_marks) = 0 then
    raise exception 'Nothing to save.';
  end if;
  if jsonb_array_length(p_marks) > 20000 then
    raise exception 'That sheet is too big. Upload one month at a time.';
  end if;
  v_today := public.club_today(p_club_id);
  v_head := public.is_head_coach(p_club_id);

  for v_mark in select * from jsonb_array_elements(p_marks) loop
    v_swimmer := (v_mark ->> 'swimmer_id')::uuid;
    v_day := (v_mark ->> 'day')::date;
    v_status := (v_mark ->> 'status')::public.attendance_status;
    if v_status = 'excused' then
      raise exception 'Excused marks need a reason, so they can''t come from a sheet.';
    end if;
    select coalesce(public.swimmer_group_on(s.id, v_day), s.current_group_id)
      into v_group
      from public.swimmers s
     where s.id = v_swimmer and s.club_id = p_club_id;
    if not found then
      raise exception 'A swimmer on this sheet isn''t in this club.';
    end if;

    -- Today and later: take attendance on the day instead.
    if v_day >= v_today then
      v_not_yet := v_not_yet + 1;
      continue;
    end if;
    -- Over 7 days ago: other coaches only fill days with no mark yet
    -- (changing an old mark stays head coach only).
    v_fill_only := v_day < v_today - 7 and not v_head;
    if v_group is null then
      v_no_group := v_no_group + 1;
      continue;
    end if;

    -- That day's session the swimmer was expected at (the first one).
    select s.id into v_session
      from public.sessions s
     where s.group_id = v_group and s.session_date = v_day and s.status = 'scheduled'
     order by public.expected_at_session(s.id, v_swimmer) desc, s.start_time
     limit 1;
    if v_session is null then
      insert into public.sessions
        (club_id, group_id, session_date, start_time, end_time, label, created_by)
      select p_club_id, v_group, v_day,
             coalesce(w.start_time, '06:00'), coalesce(w.end_time, '08:00'),
             'From attendance sheet', auth.uid()
        from (select 1) one
        left join lateral (
          select ws.start_time, ws.end_time from public.weekly_sessions ws
           where ws.group_id = v_group
           order by (ws.weekday = extract(isodow from v_day)) desc, ws.start_time
           limit 1) w on true
      returning id into v_session;
      v_added := v_added + 1;
    end if;

    if p_replace and not v_fill_only then
      insert into public.attendance
        (club_id, session_id, swimmer_id, status, marked_by, marked_at)
      values (p_club_id, v_session, v_swimmer, v_status, auth.uid(), now())
      on conflict (session_id, swimmer_id) do update
        set status = excluded.status,
            excuse_reason = null,
            marked_by = excluded.marked_by,
            marked_at = excluded.marked_at
        where attendance.status is distinct from excluded.status;
      get diagnostics v_rows = row_count;
      -- A mark that was already the same counts as saved too.
      v_saved := v_saved + 1;
    else
      insert into public.attendance
        (club_id, session_id, swimmer_id, status, marked_by, marked_at)
      values (p_club_id, v_session, v_swimmer, v_status, auth.uid(), now())
      on conflict (session_id, swimmer_id) do nothing;
      get diagnostics v_rows = row_count;
      if v_rows = 1 then
        v_saved := v_saved + 1;
      elsif v_fill_only and p_replace then
        -- Wanted to replace an old mark: head coach only.
        v_too_old := v_too_old + 1;
      else
        v_kept := v_kept + 1;
      end if;
    end if;
  end loop;

  -- Names the coach linked by hand are remembered for next time (shared
  -- with the results upload).
  insert into public.swimmer_name_aliases (club_id, name_key, swimmer_id, created_by)
  select distinct on (a->>'name_key') p_club_id, a->>'name_key', s.id, auth.uid()
    from jsonb_array_elements(coalesce(p_aliases, '[]')) a
    join public.swimmers s on s.id = (a->>'swimmer_id')::uuid and s.club_id = p_club_id
   where length(coalesce(a->>'name_key', '')) > 0
  on conflict (club_id, name_key) do update set swimmer_id = excluded.swimmer_id;

  return jsonb_build_object(
    'saved', v_saved,
    'kept', v_kept,
    'sessions_added', v_added,
    'no_group', v_no_group,
    'too_old', v_too_old,
    'not_yet', v_not_yet);
end;
$$;

revoke execute on function public.import_attendance_sheet(uuid, jsonb, boolean, jsonb) from public, anon;
grant execute on function public.import_attendance_sheet(uuid, jsonb, boolean, jsonb) to authenticated;
