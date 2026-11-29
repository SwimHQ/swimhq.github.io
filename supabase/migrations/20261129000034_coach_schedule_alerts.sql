-- =====================================================================
-- SwimHQ update: coaches get training schedule alerts too
-- =====================================================================
-- Plain-English summary:
--   * When training is cancelled, added, or back on, the coaches in
--     charge of that group and the head coach now get the alert too
--     (bell + phone), not only the swimmers and parents.
--   * The coach who made the change is still not told about it.
--   * A coach who is also a parent in the club gets one alert, not two.
--
-- Run this once in the Supabase SQL Editor (after the "dated ticks"
-- update, file ending dated_ticks.sql).
-- =====================================================================

-- The coaches to tell about a group's schedule: its coaches in charge
-- and the club's head coach.
create or replace function public.schedule_coach_logins(p_group_id uuid)
returns setof uuid language sql stable security definer set search_path = public as $$
  select gc.user_id from public.group_coaches gc where gc.group_id = p_group_id
  union
  select cm.user_id
    from public.groups g
    join public.club_members cm on cm.club_id = g.club_id and cm.role = 'head_coach'
   where g.id = p_group_id
$$;

-- Alerts about one session: the families expected there, plus the
-- group's coaches and the head coach.
create or replace function public.notify_session(p_session public.sessions, p_kind text, p_why text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_group text;
  v_user uuid;
begin
  if p_session.session_date < public.club_today(p_session.club_id) then
    return;
  end if;
  select name into v_group from public.groups where id = p_session.group_id and archived_at is null;
  if v_group is null then
    return;
  end if;
  for v_user in
    select * from public.family_logins(array(
      select x from unnest(public.group_swimmer_ids(p_session.group_id)) x
      where public.expected_at_session(p_session.id, x)))
    union
    select * from public.schedule_coach_logins(p_session.group_id)
  loop
    perform public.notify_person(
      v_user, p_session.club_id, p_kind, p_kind || ':' || txid_current(),
      jsonb_strip_nulls(jsonb_build_object(
        'session', p_session.id, 'group', v_group, 'date', p_session.session_date::text,
        'start', p_session.start_time::text, 'venue', p_session.venue, 'why', p_why)));
  end loop;
end;
$$;

-- A new weekly line: the ticked swimmers' families (or the whole
-- group's), plus the group's coaches and the head coach.
create or replace function public.notify_weekly_session()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_line public.weekly_sessions;
  v_group text;
  v_first date;
  v_user uuid;
  v_swimmers uuid[];
begin
  select * into v_line from public.weekly_sessions where id = new.id;
  if v_line.id is null then
    return null;
  end if;
  select name into v_group from public.groups where id = v_line.group_id and archived_at is null;
  if v_group is null then
    return null;
  end if;
  -- The first day it runs.
  v_first := v_line.starts_on + ((v_line.weekday - extract(isodow from v_line.starts_on)::integer + 7) % 7);
  if v_line.ends_on is not null and v_first > v_line.ends_on then
    return null;
  end if;
  if v_line.for_selected then
    select coalesce(array_agg(distinct x.swimmer_id), '{}') into v_swimmers
      from public.weekly_session_swimmers x
      join public.swimmers s on s.id = x.swimmer_id
     where x.weekly_session_id = v_line.id and x.ends_on is null
       and s.current_group_id = v_line.group_id and s.status = 'active';
  else
    v_swimmers := public.group_swimmer_ids(v_line.group_id);
  end if;
  for v_user in
    select * from public.family_logins(v_swimmers)
    union
    select * from public.schedule_coach_logins(v_line.group_id)
  loop
    perform public.notify_person(
      v_user, v_line.club_id, 'session_added', 'session_added:' || txid_current(),
      jsonb_build_object('weekly', true, 'line', v_line.id, 'group', v_group,
                         'date', v_first::text, 'start', v_line.start_time::text));
  end loop;
  return null;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.schedule_coach_logins(uuid),
  public.notify_session(public.sessions, text, text),
  public.notify_weekly_session()
from public, anon, authenticated;
