-- =====================================================================
-- SwimHQ update: tick swimmers from other groups on a session
-- =====================================================================
-- Plain-English summary:
--   * On a "some swimmers only" session (e.g. Seniors' varsity AM), the
--     coach can now also tick swimmers from OTHER groups (e.g. varsity
--     swimmers in Juniors 2).
--   * Those swimmers are on that session's attendance list, it counts in
--     their attendance %, it shows on their training list and their
--     families get its alerts.
--   * Their own group and its schedule don't change.
--
-- Run this once in the Supabase SQL Editor (after the "ticks start from
-- a date" update). Running it again is safe.
-- =====================================================================

-- ---------- Helpers ---------------------------------------------------

-- Is this swimmer ticked for this session on its day? Only true for a
-- "some swimmers only" session (whatever group the swimmer is in).
create or replace function public.ticked_at_session(p_session_id uuid, p_swimmer_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select w.selected_from is not null
           and s.session_date >= w.selected_from
           and (w.selected_until is null or s.session_date <= w.selected_until)
           and exists (select 1 from public.weekly_session_swimmers x
                       where x.weekly_session_id = w.id and x.swimmer_id = p_swimmer_id
                         and x.starts_on <= s.session_date
                         and (x.ends_on is null or x.ends_on >= s.session_date))
    from public.sessions s
    join public.weekly_sessions w on w.id = s.weekly_session_id
    where s.id = p_session_id), false)
$$;

-- Swimmers from other groups ticked for a session, as of its day.
create or replace function public.session_guests(p_session_id uuid)
returns setof uuid language sql stable security definer set search_path = public as $$
  select distinct x.swimmer_id
  from public.sessions s
  join public.weekly_sessions w on w.id = s.weekly_session_id
  join public.weekly_session_swimmers x on x.weekly_session_id = w.id
  join public.swimmers sw on sw.id = x.swimmer_id
  where s.id = p_session_id
    and w.selected_from is not null
    and s.session_date >= w.selected_from
    and (w.selected_until is null or s.session_date <= w.selected_until)
    and x.starts_on <= s.session_date
    and (x.ends_on is null or x.ends_on >= s.session_date)
    and public.swimmer_group_on(x.swimmer_id, s.session_date) is distinct from s.group_id
    and sw.status <> 'left'
$$;

-- ---------- Attendance ------------------------------------------------

-- The list for one session: the group's expected swimmers that day,
-- ticked swimmers from other groups, and anyone already marked.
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
         or a.id is not null)
  order by s.last_name, s.first_name;
end;
$$;

-- Saving marks: a ticked swimmer from another group may be marked too.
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

-- The coach Today screen: "swimmers" also counts ticked swimmers from
-- other groups.
create or replace function public.club_attendance_overview(p_club_id uuid, p_from date, p_to date)
returns table (
  session_id     uuid,
  group_id       uuid,
  group_name     text,
  group_level    integer,
  group_colour   text,
  session_date   date,
  start_time     time,
  end_time       time,
  label          text,
  venue          text,
  status         text,
  cancel_reason  text,
  swimmers       integer,
  marked         integer,
  last_marked_at timestamptz,
  last_marked_by text
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 62 then
    raise exception 'Pick a range of up to 62 days.';
  end if;

  return query
  select s.id, g.id, g.name, g.level, g.colour, s.session_date, s.start_time, s.end_time,
         s.label, s.venue, s.status::text,
         coalesce(s.cancel_reason, r.title,
                  case r.kind when 'break' then 'Break' when 'rest_day' then 'Rest day' end),
         (n.swimmers + (select count(*) from public.session_guests(s.id)))::integer,
         coalesce(a.marked, 0)::integer, a.last_at, nullif(p.full_name, '')
  from public.sessions s
  join public.groups g on g.id = s.group_id
  left join public.rest_days r on r.id = s.rest_day_id
  left join lateral (
    select count(*) as marked, max(x.marked_at) as last_at,
           (array_agg(x.marked_by order by x.marked_at desc))[1] as last_by
    from public.attendance x where x.session_id = s.id
  ) a on true
  left join lateral (
    select count(*) as swimmers from public.swimmers sw
    where sw.club_id = s.club_id
      and public.swimmer_group_on(sw.id, s.session_date) = s.group_id
      and public.expected_at_session(s.id, sw.id)
  ) n on true
  left join public.profiles p on p.id = a.last_by
  where s.club_id = p_club_id
    and s.session_date between p_from and p_to
  order by s.session_date, s.start_time, g.level desc, g.name;
end;
$$;

-- The coach attendance summary (same as the "some swimmers" update;
-- repeated so it stays right if older updates are run again).
create or replace function public.club_attendance_summary(p_club_id uuid, p_from date, p_to date)
returns table (
  swimmer_id        uuid,
  first_name        text,
  last_name         text,
  swimmer_status    text,
  current_group_id  uuid,
  current_group_name text,
  current_group_level integer,
  current_group_colour text,
  group_id          uuid,   -- the group the sessions belonged to
  group_name        text,
  group_level       integer,
  group_colour      text,
  present           integer,
  late              integer,
  early_up          integer,
  dnf               integer,
  absent            integer,
  excused           integer,
  group_left_out    boolean,  -- the session's group is left out
  current_group_left_out boolean, -- the swimmer's group is left out
  competition       integer
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select sw.id, sw.first_name, sw.last_name, sw.status::text, sw.current_group_id,
         cg.name, cg.level, cg.colour,
         g.id, g.name, g.level, g.colour,
         (count(*) filter (where a.status = 'present'))::integer,
         (count(*) filter (where a.status = 'late'))::integer,
         (count(*) filter (where a.status = 'early_up'))::integer,
         (count(*) filter (where a.status = 'dnf'))::integer,
         (count(*) filter (where a.status = 'absent'))::integer,
         (count(*) filter (where a.status = 'excused'))::integer,
         g.left_out_of_attendance,
         coalesce(cg.left_out_of_attendance, false),
         (count(*) filter (where a.status::text = 'competition'))::integer
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  join public.swimmers sw on sw.id = a.swimmer_id
  left join public.groups cg on cg.id = sw.current_group_id
  where a.club_id = p_club_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or public.expected_at_session(s.id, sw.id))
  group by sw.id, g.id, cg.id
  order by g.level desc, g.name, sw.last_name, sw.first_name;
end;
$$;

-- ---------- Calendar and alerts ----------------------------------------

-- A swimmer's training list also shows sessions of other groups they are
-- ticked for.
create or replace function public.swimmer_schedule(p_swimmer_id uuid, p_from date, p_to date)
returns table (
  session_date  date,
  group_id      uuid,
  group_name    text,
  session_id    uuid,
  start_time    time,
  end_time      time,
  label         text,
  venue         text,
  status        text,   -- 'scheduled', 'cancelled' or 'rest'
  note          text,   -- cancel reason or rest day title
  session_notes text    -- the coach's notes for the session
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.can_see_swimmer(p_swimmer_id) or public.is_superadmin()) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 120 then
    raise exception 'Pick a range of up to 120 days.';
  end if;

  return query
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ), in_group as (
    select days.day,
           (select m.to_group_id from public.group_moves m
             where m.swimmer_id = p_swimmer_id
               and m.status in ('done', 'scheduled')
               and m.effective_date <= days.day
             order by m.effective_date desc, m.recorded_at desc
             limit 1) as group_id
    from days
  ), with_sessions as (
    select ig.day, ig.group_id, g.name as group_name, s.id as session_id,
           s.start_time, s.end_time, s.label, s.venue, s.status::text as status,
           coalesce(s.cancel_reason, r.title,
                    case r.kind when 'break' then 'Break' when 'rest_day' then 'Rest day' end) as note,
           s.notes as session_notes
    from in_group ig
    join public.groups g on g.id = ig.group_id
    join public.sessions s on s.group_id = ig.group_id and s.session_date = ig.day
    left join public.rest_days r on r.id = s.rest_day_id
    where public.expected_at_session(s.id, p_swimmer_id)
  ), guest_sessions as (
    -- Sessions of other groups this swimmer is ticked for.
    select s.session_date as day, s.group_id, g.name as group_name, s.id as session_id,
           s.start_time, s.end_time, s.label, s.venue, s.status::text as status,
           coalesce(s.cancel_reason, r.title,
                    case r.kind when 'break' then 'Break' when 'rest_day' then 'Rest day' end) as note,
           s.notes as session_notes
    from public.weekly_session_swimmers x
    join public.sessions s on s.weekly_session_id = x.weekly_session_id
    join public.groups g on g.id = s.group_id
    left join public.rest_days r on r.id = s.rest_day_id
    left join in_group ig on ig.day = s.session_date
    where x.swimmer_id = p_swimmer_id
      and s.session_date between p_from and p_to
      and s.group_id is distinct from ig.group_id
      and public.ticked_at_session(s.id, p_swimmer_id)
  ), all_sessions as (
    select * from with_sessions
    union
    select * from guest_sessions
  ), rest_only as (
    select ig.day, ig.group_id, g.name, null::uuid, null::time, null::time, null::text, null::text,
           'rest'::text,
           coalesce(r.title, case r.kind when 'break' then 'Break' else 'Rest day' end),
           null::text
    from in_group ig
    join public.groups g on g.id = ig.group_id
    join lateral (
      select * from public.rest_days rd
      where rd.club_id = g.club_id
        and (rd.group_id is null or rd.group_id = ig.group_id)
        and ig.day between rd.start_date and rd.end_date
      order by rd.created_at limit 1
    ) r on true
    where not exists (select 1 from all_sessions ws where ws.day = ig.day)
  )
  select * from all_sessions
  union all
  select * from rest_only
  order by 1, 5 nulls first;
end;
$$;

-- Alerts about one session also go to ticked swimmers from other groups.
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
      where public.expected_at_session(p_session.id, x)
      union
      select public.session_guests(p_session.id)))
  loop
    perform public.notify_person(
      v_user, p_session.club_id, p_kind, p_kind || ':' || txid_current(),
      jsonb_strip_nulls(jsonb_build_object(
        'session', p_session.id, 'group', v_group, 'date', p_session.session_date::text,
        'start', p_session.start_time::text, 'venue', p_session.venue, 'why', p_why)));
  end loop;
end;
$$;

-- New weekly line alerts: every ticked swimmer, whatever their group.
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
       and s.status = 'active';
  else
    v_swimmers := public.group_swimmer_ids(v_line.group_id);
  end if;
  for v_user in select * from public.family_logins(v_swimmers) loop
    perform public.notify_person(
      v_user, v_line.club_id, 'session_added', 'session_added:' || txid_current(),
      jsonb_build_object('weekly', true, 'line', v_line.id, 'group', v_group,
                         'date', v_first::text, 'start', v_line.start_time::text));
  end loop;
  return null;
end;
$$;

-- Sent at the end of the save, once the ticks are in.
drop trigger if exists weekly_sessions_notify on public.weekly_sessions;
create constraint trigger weekly_sessions_notify
  after insert on public.weekly_sessions
  deferrable initially deferred
  for each row execute function public.notify_weekly_session();

-- On a swimmer's page: also the sessions of other groups they are
-- ticked for (so they can be switched off there). It gains a column,
-- so it is replaced.
drop function if exists public.swimmer_extra_sessions(uuid);
create function public.swimmer_extra_sessions(p_swimmer_id uuid)
returns table (
  weekly_session_id uuid,
  weekday     smallint,
  start_time  time,
  end_time    time,
  label       text,
  included    boolean,
  can_edit    boolean,
  group_name  text     -- set when the session belongs to another group
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_swimmer public.swimmers;
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id;
  if v_swimmer.id is null or not (public.is_coach(v_swimmer.club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  return query
  select w.id, w.weekday, w.start_time, w.end_time, w.label,
         exists (select 1 from public.weekly_session_swimmers x
                 where x.weekly_session_id = w.id and x.swimmer_id = p_swimmer_id
                   and x.ends_on is null),
         public.can_edit_schedule(w.group_id),
         case when w.group_id is distinct from v_swimmer.current_group_id then g.name end
  from public.weekly_sessions w
  join public.groups g on g.id = w.group_id and g.archived_at is null
  where w.club_id = v_swimmer.club_id
    and w.for_selected
    and (w.ends_on is null or w.ends_on >= public.club_today(w.club_id))
    and (w.group_id = v_swimmer.current_group_id
         or exists (select 1 from public.weekly_session_swimmers x
                    where x.weekly_session_id = w.id and x.swimmer_id = p_swimmer_id
                      and x.ends_on is null))
  order by w.weekday, w.start_time;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.ticked_at_session(uuid, uuid),
  public.session_guests(uuid)
from public, anon, authenticated;

revoke execute on function public.swimmer_extra_sessions(uuid) from public, anon;
grant execute on function public.swimmer_extra_sessions(uuid) to authenticated;
