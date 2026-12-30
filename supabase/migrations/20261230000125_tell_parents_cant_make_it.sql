-- =====================================================================
-- SwimHQ update: tell parents when their swimmer can't make it
-- =====================================================================
-- Plain-English summary:
--   * When a swimmer uses "Can't make it" on their own login, their
--     parents get an alert with the days, the reason and the message the
--     swimmer typed.
--   * If the swimmer takes it back (Undo), the parents are told that too.
--   * Only that swimmer's own parents are told. When a parent fills it in
--     for their child, no alert is sent.
--   * Nothing else about "Can't make it" changes: the coach still decides
--     if it is Excused or Absent.
-- Run cant_make_it.sql and playday_alert.sql before this one. Run this once
-- in the Supabase SQL Editor. Running it again is safe. It is all or
-- nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

do $$
begin
  if to_regclass('public.absence_notices') is null then
    raise exception 'Run the file ending in cant_make_it.sql first, then this one.';
  end if;
  if to_regclass('public.playday_alert_runs') is null then
    raise exception 'Run the file ending in playday_alert.sql first, then this one.';
  end if;
end $$;

-- ---------- "Absence" is an allowed kind of notification ---------------

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  'dues', 'attendance_reminder', 'schedule_changed', 'high_five',
                  'playday', 'absence'));

-- ---------- The alert to the parents -----------------------------------
-- Sends only when the signed-in person is the swimmer. No reason (null)
-- means the swimmer took it back.

create or replace function public.tell_parents_absence(
  p_swimmer_id uuid, p_session_ids uuid[], p_reason text, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_days text;
  v_total integer;
begin
  select * into v_swimmer from public.swimmers where id = p_swimmer_id;
  if v_swimmer.user_id is distinct from auth.uid() or auth.uid() is null
     or coalesce(cardinality(p_session_ids), 0) = 0 then
    return;
  end if;
  -- "Thu 31 Dec, 5:30 PM; Fri 1 Jan, 5:30 PM and 2 more"
  select string_agg(to_char(session_date, 'Dy FMDD Mon') || ', ' || to_char(start_time, 'FMHH12:MI AM'),
                    '; ' order by session_date, start_time) filter (where n <= 3), count(*)
    into v_days, v_total
    from (select session_date, start_time, row_number() over (order by session_date, start_time, id) as n
            from public.sessions where id = any (p_session_ids)) s;
  if v_total > 3 then
    v_days := v_days || ' and ' || (v_total - 3) || ' more';
  end if;
  insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
  select distinct l.parent_user_id, v_swimmer.club_id, 'absence', p_swimmer_id,
         v_swimmer.first_name || case when p_reason is null then ' can make training after all'
                                      else ' can''t make training' end,
         v_days || '.' || case when p_reason is null then '' else ' Reason: ' || initcap(p_reason)
           || case when p_note is null then '.' else ' - ' || p_note end end,
         '{}'::jsonb, 'absence:' || p_swimmer_id || ':' || gen_random_uuid()
    from public.parent_links l
   where l.swimmer_id = p_swimmer_id and l.parent_user_id <> auth.uid();
end;
$$;

-- ---------- Saying it, and taking it back --------------------------------
-- Same as before, plus the alert.

create or replace function public.report_absence(
  p_swimmer_id uuid, p_session_ids uuid[], p_reason text, p_note text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_session public.sessions;
  v_id uuid;
  v_count integer := 0;
  v_note text := nullif(trim(p_note), '');
  v_new uuid[] := '{}';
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
    -- Saying exactly the same thing again is no news for the parents.
    if not exists (select 1 from public.absence_notices
                    where session_id = v_id and swimmer_id = p_swimmer_id
                      and reason::text = p_reason and note is not distinct from v_note) then
      v_new := v_new || v_id;
    end if;
    insert into public.absence_notices (session_id, swimmer_id, club_id, reason, note, created_by)
    values (v_id, p_swimmer_id, v_session.club_id, p_reason::public.excuse_reason, v_note, auth.uid())
    on conflict (session_id, swimmer_id) do update
      set reason = excluded.reason, note = excluded.note, created_by = excluded.created_by, created_at = now();
    v_count := v_count + 1;
  end loop;
  perform public.tell_parents_absence(p_swimmer_id, v_new, p_reason, v_note);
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
  if found then
    perform public.tell_parents_absence(p_swimmer_id, array[p_session_id], null, null);
  end if;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.tell_parents_absence(uuid, uuid[], text, text) from public, anon, authenticated;
revoke execute on function public.report_absence(uuid, uuid[], text, text) from public, anon;
revoke execute on function public.cancel_absence(uuid, uuid) from public, anon;
grant execute on function public.report_absence(uuid, uuid[], text, text) to authenticated;
grant execute on function public.cancel_absence(uuid, uuid) to authenticated;

commit;
