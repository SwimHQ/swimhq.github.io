-- Delete attendance for a month.
--
-- For when a sheet was uploaded to the wrong month, uploaded twice with
-- wrong names, or a month was logged by mistake. The head coach (or a
-- school admin) picks a month and the groups; every mark on those
-- groups' sessions in that month is removed, whether it came from a PDF
-- upload or was taken by hand. One-off "From attendance sheet" sessions
-- that the upload added are removed too once they have no marks left.
-- Weekly sessions themselves stay, so the month can be uploaded again.
--
-- Each removed mark is still written to attendance_changes (history), so
-- what was there can be looked up later.
--
-- p_dry_run = true only counts (the app shows "This will delete ..."
-- before the coach confirms).
--
-- Safe to run twice.

create or replace function public.delete_attendance_month(
  p_club_id uuid,
  p_month date,
  p_group_ids uuid[] default null,
  p_dry_run boolean default false
)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_from date;
  v_to date;
  v_marks integer := 0;
  v_days integer := 0;
  v_sessions integer := 0;
  v_sheet_sessions integer := 0;
begin
  perform public.require_signed_in();
  if not public.is_head_coach(p_club_id) then
    raise exception 'Only the head coach can delete a month of attendance.' using errcode = '42501';
  end if;
  if p_month is null then
    raise exception 'Pick a month.';
  end if;
  if p_group_ids is not null and cardinality(p_group_ids) = 0 then
    raise exception 'Pick at least one group.';
  end if;
  v_from := date_trunc('month', p_month)::date;
  v_to := (v_from + interval '1 month')::date;

  -- What is there now.
  select count(*), count(distinct s.session_date), count(distinct s.id)
    into v_marks, v_days, v_sessions
    from public.attendance a
    join public.sessions s on s.id = a.session_id
   where s.club_id = p_club_id
     and s.session_date >= v_from and s.session_date < v_to
     and (p_group_ids is null or s.group_id = any (p_group_ids));
  select count(*) into v_sheet_sessions
    from public.sessions s
   where s.club_id = p_club_id
     and s.session_date >= v_from and s.session_date < v_to
     and (p_group_ids is null or s.group_id = any (p_group_ids))
     and s.label = 'From attendance sheet' and s.weekly_session_id is null;

  if not p_dry_run then
    delete from public.attendance a
     using public.sessions s
     where a.session_id = s.id
       and s.club_id = p_club_id
       and s.session_date >= v_from and s.session_date < v_to
       and (p_group_ids is null or s.group_id = any (p_group_ids));
    get diagnostics v_marks = row_count;
    delete from public.sessions s
     where s.club_id = p_club_id
       and s.session_date >= v_from and s.session_date < v_to
       and (p_group_ids is null or s.group_id = any (p_group_ids))
       and s.label = 'From attendance sheet' and s.weekly_session_id is null
       and not exists (select 1 from public.attendance a where a.session_id = s.id);
    get diagnostics v_sheet_sessions = row_count;
  end if;

  return jsonb_build_object(
    'marks', v_marks,
    'days', v_days,
    'sessions', v_sessions,
    'sheet_sessions', v_sheet_sessions);
end;
$$;

revoke execute on function public.delete_attendance_month(uuid, date, uuid[], boolean) from public, anon;
grant execute on function public.delete_attendance_month(uuid, date, uuid[], boolean) to authenticated;
