-- =====================================================================
-- SwimHQ update: start a group's schedule from an earlier date
-- =====================================================================
-- Plain-English summary:
--   * On a group's Schedule tab, a coach can now pick "Start from an
--     earlier date" (for example Jan 1 of this season). The group's
--     current weekly sessions then also count back to that date, and the
--     past training days are added to the calendar, so attendance can be
--     logged for them.
--   * Rest days and breaks already saved for those dates are respected
--     (those days show as cancelled).
--   * Swimmers who were added to the app recently can be counted as part
--     of this group from that date too, so they appear on the attendance
--     list for those past days. Only swimmers whose FIRST group is this
--     one are changed; swimmers who later moved keep their move history.
--   * Families get no alerts for these past sessions.
--   * The usual rule still applies: sessions more than 7 days ago can be
--     marked only by the head coach.
--   * Who can do it: the same coaches who can change the group's schedule.
--     The date can go back to Jan 1 of last year, and must be before today.
--
-- Run this once in the Supabase SQL Editor.
-- =====================================================================

create or replace function public.start_schedule_earlier(
  p_group_id uuid,
  p_from date,
  p_include_swimmers boolean default true
)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_club uuid := public.require_schedule_editor(p_group_id);
  v_today date := public.club_today(v_club);
  v_lines integer;
  v_sessions integer;
  v_swimmers integer := 0;
begin
  if p_from is null or p_from >= v_today then
    raise exception 'Pick a date before today.';
  end if;
  if p_from < make_date(extract(year from v_today)::integer - 1, 1, 1) then
    raise exception 'Pick a date from Jan 1 of last year or later.';
  end if;

  -- 1. The weekly sessions running now also count back to that date.
  update public.weekly_sessions
     set starts_on = p_from
   where group_id = p_group_id
     and starts_on > p_from
     and (ends_on is null or ends_on >= v_today);
  get diagnostics v_lines = row_count;
  if v_lines = 0 and not exists (
    select 1 from public.weekly_sessions
    where group_id = p_group_id and (ends_on is null or ends_on >= v_today)
  ) then
    raise exception 'Add the weekly sessions first, then start them from an earlier date.';
  end if;

  -- 2. Add the past training days (up to yesterday). A day that already
  --    has a session at the same start time is left alone.
  with candidates as (
    select w.*, d::date as on_date
    from public.weekly_sessions w
    cross join generate_series(p_from, v_today - 1, interval '1 day') d
    where w.group_id = p_group_id
      and extract(isodow from d) = w.weekday
      and d::date >= w.starts_on
      and (w.ends_on is null or d::date <= w.ends_on)
  ), added as (
    insert into public.sessions
      (club_id, group_id, session_date, start_time, end_time, label, venue, notes,
       weekly_session_id, status, rest_day_id, cancelled_at, created_by)
    select c.club_id, c.group_id, c.on_date, c.start_time, c.end_time, c.label, c.venue, c.notes, c.id,
           case when r.id is null then 'scheduled' else 'cancelled' end::public.session_status,
           r.id,
           case when r.id is null then null else now() end,
           auth.uid()
    from candidates c
    left join lateral (select public.rest_day_for(c.club_id, c.group_id, c.on_date) as id) r on true
    where not exists (
      select 1 from public.sessions s
      where s.group_id = c.group_id and s.session_date = c.on_date and s.start_time = c.start_time
    )
    on conflict (weekly_session_id, session_date) do nothing
    returning 1
  )
  select count(*) into v_sessions from added;

  -- 3. Swimmers whose first group is this one count as members from that
  --    date, so they show up on the attendance list for those days.
  if p_include_swimmers then
    with firsts as (
      select distinct on (m.swimmer_id) m.id, m.swimmer_id, m.to_group_id, m.direction, m.effective_date
      from public.group_moves m
      join public.swimmers sw on sw.id = m.swimmer_id
      where sw.club_id = v_club
        and sw.status = 'active'
        and m.status = 'done'
      order by m.swimmer_id, m.effective_date, m.recorded_at
    ), moved as (
      update public.group_moves m
         set effective_date = p_from
        from firsts f
       where m.id = f.id
         and f.to_group_id = p_group_id
         and f.direction = 'joined'
         and f.effective_date > p_from
      returning m.swimmer_id
    ), joined as (
      update public.swimmers sw
         set joined_on = least(sw.joined_on, p_from)
        from moved
       where sw.id = moved.swimmer_id
      returning 1
    )
    select count(*) into v_swimmers from joined;
  end if;

  return jsonb_build_object('lines', v_lines, 'sessions', v_sessions, 'swimmers', v_swimmers);
end;
$$;

revoke execute on function public.start_schedule_earlier(uuid, date, boolean) from public, anon;
grant execute on function public.start_schedule_earlier(uuid, date, boolean) to authenticated;
