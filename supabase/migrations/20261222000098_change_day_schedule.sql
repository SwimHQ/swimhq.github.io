-- =====================================================================
-- SwimHQ update: change every group's schedule for one day
-- =====================================================================
-- Plain-English summary:
--   * For a holiday, a change of pool and so on, a coach can set the
--     training of ALL groups for one day on one screen. Each group can
--     have its own times, or everyone the same.
--   * It is saved in one go: if one group can't be changed (for example
--     its attendance is already taken), nothing is changed.
--   * Only that day changes. The weekly schedule stays as it is.
--   * "Back to usual" puts the day back to how it was before.
--   * Families and the groups' coaches get ONE alert with the new times
--     (when the coach leaves "Tell swimmers and parents" on).
--   * Who can do it: the same coaches who can change a group's schedule
--     today, and only for those groups.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- What the session was before the day was changed (empty = not changed),
-- and whether changing the day is what added it.
alter table public.sessions
  add column if not exists before_day_change jsonb,
  add column if not exists added_by_day_change boolean not null default false;

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  'dues', 'attendance_reminder', 'schedule_changed'));

-- Same as before, but silent while a whole day is being changed: that
-- sends one alert of its own instead of one per session.
create or replace function public.notify_session_change()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_why text;
begin
  if current_setting('swimhq.changing_day', true) = 'on' then
    return null;
  end if;
  if tg_op = 'INSERT' then
    -- Sessions made from the weekly pattern are not news (the weekly line is).
    if new.weekly_session_id is null and new.status = 'scheduled' then
      perform public.notify_session(new, 'session_added');
    end if;
  elsif old.status = 'scheduled' and new.status = 'cancelled' then
    select coalesce(new.cancel_reason, r.title,
                    case r.kind when 'break' then 'Break' when 'rest_day' then 'Rest day' end)
      into v_why
      from (select 1) x left join public.rest_days r on r.id = new.rest_day_id;
    perform public.notify_session(new, 'session_cancelled', v_why);
  elsif old.status = 'cancelled' and new.status = 'scheduled' then
    perform public.notify_session(new, 'session_restored');
  end if;
  return null;
end;
$$;

-- A session's details as they are now, to put them back later.
create or replace function public.session_snapshot(p_session public.sessions)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'start', p_session.start_time, 'end', p_session.end_time,
    'label', p_session.label, 'venue', p_session.venue, 'notes', p_session.notes,
    'status', p_session.status, 'reason', p_session.cancel_reason,
    'rest', p_session.rest_day_id is not null,
    'cancelled_by', p_session.cancelled_by, 'cancelled_at', p_session.cancelled_at,
    'at', now())
$$;

-- Tells the families and coaches of the changed groups about the day, in
-- one alert each. p_touched are the sessions that changed: a swimmer who
-- isn't expected at any of them isn't bothered. p_whole are the groups
-- that lost an added session, which was for the whole group.
create or replace function public.notify_day_change(
  p_club_id uuid, p_date date, p_group_ids uuid[], p_touched uuid[], p_whole uuid[], p_reason text)
returns void language plpgsql security definer set search_path = public as $$
begin
  with on_day as (
    select s.id, s.group_id, s.start_time, s.end_time, s.venue
      from public.sessions s
     where s.group_id = any (p_group_ids) and s.session_date = p_date and s.status = 'scheduled'
  ),
  touched as (
    select t.id, g.id as group_id
      from unnest(p_touched) t(id)
      join public.sessions s on s.id = t.id
      join public.groups g on g.id = s.group_id
  ),
  -- Each swimmer to tell, and about which group.
  concerned as (
    select g.id as group_id, x as swimmer_id
      from unnest(p_group_ids) g(id)
      cross join lateral unnest(public.group_swimmer_ids(g.id)) x
     where exists (select 1 from touched t
                    where t.group_id = g.id and public.expected_at_session(t.id, x))
        or g.id = any (p_whole)
    union
    select t.group_id, x from touched t cross join lateral public.session_guests(t.id) x
  ),
  -- Each login's groups and, for each, the sessions they now have.
  lines as (
    select u.user_id, c.group_id, d.id as session_id
      from concerned c
      cross join lateral public.family_logins(array[c.swimmer_id]) u(user_id)
      left join on_day d on d.group_id = c.group_id
        and (public.ticked_at_session(d.id, c.swimmer_id)
             or (public.expected_at_session(d.id, c.swimmer_id)
                 and c.swimmer_id = any (public.group_swimmer_ids(c.group_id))))
    union
    select u.user_id, g.id, d.id
      from unnest(p_group_ids) g(id)
      cross join lateral public.schedule_coach_logins(g.id) u(user_id)
      left join on_day d on d.group_id = g.id
  ),
  per_group as (
    select l.user_id, g.id as group_id, g.level, g.name,
           coalesce(string_agg(
             public.notif_time(d.start_time::text) || ' to ' || public.notif_time(d.end_time::text)
               || coalesce(' at ' || d.venue, ''),
             ', ' order by d.start_time), 'no training') as times
      from lines l
      join public.groups g on g.id = l.group_id
      left join on_day d on d.id = l.session_id
     where l.user_id is distinct from auth.uid()  -- not the coach who did it
     group by l.user_id, g.id, g.level, g.name
  )
  insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
  select p.user_id, p_club_id, 'schedule_changed',
         'Training changed: ' || public.notif_day(p_date::text),
         case when count(*) <= 3
              then string_agg(p.name || ': ' || p.times, '. ' order by p.level desc, p.name)
              else count(*) || ' groups changed: '
                   || string_agg(p.name, ', ' order by p.level desc, p.name)
         end || coalesce(' (' || p_reason || ')', ''),
         jsonb_build_object('date', p_date, 'items',
           jsonb_agg(jsonb_build_object('group', p.name, 'times', p.times)
                     order by p.level desc, p.name)),
         'schedule_changed:' || p_date || ':' || txid_current()
    from per_group p
   group by p.user_id;
end;
$$;

-- Sets one day for several groups at once. p_plan is a list with, for
-- each group that changes:
--   group_id  the group
--   cancel    the sessions to cancel (their ids)
--   sessions  the sessions to change or bring back (with an id) or to
--             add (without one): start, end, label, venue, notes
-- Sessions not mentioned stay as they are. Returns how many changed.
create or replace function public.set_day_schedule(
  p_club_id uuid,
  p_date date,
  p_plan jsonb,
  p_reason text default null,
  p_notify boolean default true
)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_today date;
  v_reason text := nullif(trim(p_reason), '');
  v_item jsonb;
  v_s jsonb;
  v_group uuid;
  v_id uuid;
  v_old public.sessions;
  v_start time;
  v_end time;
  v_label text;
  v_venue text;
  v_notes text;
  v_touched uuid[] := '{}';
  v_groups uuid[] := '{}';
  v_whole uuid[] := '{}';
begin
  perform public.require_signed_in();
  v_today := public.club_today(p_club_id);
  if p_date is null or p_date < v_today then
    raise exception 'Pick today or a later date.';
  end if;
  if p_date > v_today + public.schedule_horizon_days() then
    raise exception 'Pick a day in the next % days.', public.schedule_horizon_days();
  end if;
  if p_plan is null or jsonb_typeof(p_plan) <> 'array' then
    raise exception 'Nothing to save.';
  end if;
  perform set_config('swimhq.changing_day', 'on', true);

  for v_item in select * from jsonb_array_elements(p_plan) loop
    v_group := (v_item ->> 'group_id')::uuid;
    if public.require_schedule_editor(v_group) <> p_club_id then
      raise exception 'Pick groups from this club.';
    end if;
    -- Make sure the usual sessions exist, so the nightly top-up doesn't
    -- add them on top of this change later.
    perform public.fill_sessions(v_group);

    for v_id in select x::uuid from jsonb_array_elements_text(coalesce(v_item -> 'cancel', '[]')) x loop
      select * into v_old from public.sessions
       where id = v_id and group_id = v_group and session_date = p_date for update;
      if v_old.id is null then
        raise exception 'The schedule has changed since you opened it. Go back and open the day again.';
      end if;
      if v_old.status = 'cancelled' then
        continue;
      end if;
      if v_old.added_by_day_change then
        delete from public.sessions where id = v_id;
        v_whole := v_whole || v_group;
      else
        update public.sessions
           set before_day_change = coalesce(before_day_change, public.session_snapshot(v_old)),
               status = 'cancelled', cancel_reason = coalesce(v_reason, 'Schedule changed for this day'),
               cancelled_by = auth.uid(), cancelled_at = now()
         where id = v_id;
      end if;
      v_touched := v_touched || v_id;
      v_groups := v_groups || v_group;
    end loop;

    for v_s in select * from jsonb_array_elements(coalesce(v_item -> 'sessions', '[]')) loop
      v_start := (v_s ->> 'start')::time;
      v_end := (v_s ->> 'end')::time;
      v_label := nullif(trim(v_s ->> 'label'), '');
      v_venue := nullif(trim(v_s ->> 'venue'), '');
      v_notes := nullif(trim(v_s ->> 'notes'), '');
      if v_start is null or v_end is null or v_end <= v_start then
        raise exception 'The end time must be after the start time.';
      end if;
      v_id := (v_s ->> 'id')::uuid;
      if v_id is null then
        insert into public.sessions
          (club_id, group_id, session_date, start_time, end_time, label, venue, notes,
           created_by, added_by_day_change)
        values
          (p_club_id, v_group, p_date, v_start, v_end, v_label, v_venue, v_notes, auth.uid(), true)
        returning id into v_id;
      else
        select * into v_old from public.sessions
         where id = v_id and group_id = v_group and session_date = p_date for update;
        if v_old.id is null then
          raise exception 'The schedule has changed since you opened it. Go back and open the day again.';
        end if;
        if v_old.status = 'scheduled'
           and (v_old.start_time, v_old.end_time) = (v_start, v_end)
           and v_old.label is not distinct from v_label
           and v_old.venue is not distinct from v_venue
           and v_old.notes is not distinct from v_notes then
          continue;
        end if;
        update public.sessions
           set before_day_change = case when added_by_day_change then null
                 else coalesce(before_day_change, public.session_snapshot(v_old)) end,
               start_time = v_start, end_time = v_end,
               label = v_label, venue = v_venue, notes = v_notes,
               status = 'scheduled', cancel_reason = null, rest_day_id = null,
               cancelled_by = null, cancelled_at = null
         where id = v_id;
      end if;
      v_touched := v_touched || v_id;
      v_groups := v_groups || v_group;
    end loop;
  end loop;

  perform set_config('swimhq.changing_day', 'off', true);
  if p_notify and cardinality(v_touched) > 0 then
    perform public.notify_day_change(p_club_id, p_date,
      array(select distinct x from unnest(v_groups) x), v_touched, v_whole, v_reason);
  end if;
  return cardinality(v_touched);
end;
$$;

-- Puts a changed day back to how it was, for these groups. Returns how
-- many sessions changed.
create or replace function public.reset_day_schedule(
  p_club_id uuid,
  p_date date,
  p_group_ids uuid[],
  p_notify boolean default true
)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_group uuid;
  v_s public.sessions;
  v_was jsonb;
  v_rest uuid;
  v_cancelled boolean;
  v_touched uuid[] := '{}';
  v_groups uuid[] := '{}';
  v_whole uuid[] := '{}';
begin
  perform public.require_signed_in();
  if p_date is null or p_date < public.club_today(p_club_id) then
    raise exception 'Pick today or a later date.';
  end if;
  perform set_config('swimhq.changing_day', 'on', true);

  foreach v_group in array coalesce(p_group_ids, '{}') loop
    if public.require_schedule_editor(v_group) <> p_club_id then
      raise exception 'Pick groups from this club.';
    end if;
    for v_s in
      select * from public.sessions
       where group_id = v_group and session_date = p_date
         and (added_by_day_change or before_day_change is not null)
       for update
    loop
      v_touched := v_touched || v_s.id;
      v_groups := v_groups || v_group;
      if v_s.added_by_day_change then
        delete from public.sessions where id = v_s.id;
        v_whole := v_whole || v_group;
        continue;
      end if;
      v_was := v_s.before_day_change;
      v_rest := null;
      if (v_was ->> 'rest')::boolean then
        -- It was off for a rest day: still off if there is one.
        v_rest := public.rest_day_for(v_s.club_id, v_s.group_id, v_s.session_date);
        v_cancelled := v_rest is not null;
      elsif v_was ->> 'status' = 'cancelled' then
        v_cancelled := true;
      else
        -- It was on: stays off only for a rest day added since then.
        select id into v_rest from public.rest_days
         where club_id = v_s.club_id and (group_id is null or group_id = v_s.group_id)
           and v_s.session_date between start_date and end_date
           and created_at > (v_was ->> 'at')::timestamptz
         order by created_at limit 1;
        v_cancelled := v_rest is not null;
      end if;
      update public.sessions
         set start_time = (v_was ->> 'start')::time, end_time = (v_was ->> 'end')::time,
             label = v_was ->> 'label', venue = v_was ->> 'venue', notes = v_was ->> 'notes',
             status = case when v_cancelled then 'cancelled' else 'scheduled' end::public.session_status,
             rest_day_id = v_rest,
             cancel_reason = case when v_cancelled then v_was ->> 'reason' end,
             cancelled_by = case when v_cancelled then
               (select u.id from auth.users u where u.id = (v_was ->> 'cancelled_by')::uuid) end,
             cancelled_at = case when v_cancelled then
               coalesce((v_was ->> 'cancelled_at')::timestamptz, now()) end,
             before_day_change = null
       where id = v_s.id;
    end loop;
  end loop;

  perform set_config('swimhq.changing_day', 'off', true);
  if p_notify and cardinality(v_touched) > 0 then
    perform public.notify_day_change(p_club_id, p_date,
      array(select distinct x from unnest(v_groups) x), v_touched, v_whole, 'Back to the usual schedule');
  end if;
  return cardinality(v_touched);
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.notify_session_change(),
  public.session_snapshot(public.sessions),
  public.notify_day_change(uuid, date, uuid[], uuid[], uuid[], text)
from public, anon, authenticated;
revoke execute on function
  public.set_day_schedule(uuid, date, jsonb, text, boolean),
  public.reset_day_schedule(uuid, date, uuid[], boolean)
from public, anon;
grant execute on function
  public.set_day_schedule(uuid, date, jsonb, text, boolean),
  public.reset_day_schedule(uuid, date, uuid[], boolean)
to authenticated;
