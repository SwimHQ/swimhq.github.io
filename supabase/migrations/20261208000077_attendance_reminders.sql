-- =====================================================================
-- SwimHQ update: 7 PM "attendance not taken yet" reminder for coaches
-- Run this once in the Supabase SQL Editor (safe to run again).
--
-- Every evening at 7 PM (club time, Manila by default) the app looks at
-- the day's training sessions. For each session that has started, is not
-- cancelled, has swimmers on its list and still has no attendance, the
-- coaches in charge of that group get a reminder in the bell (and a push
-- if their phone allows it). A group with no coach in charge reminds the
-- head coach instead. Each coach gets ONE reminder listing all of their
-- groups' sessions, and only once per day.
-- =====================================================================

-- ---------- "Attendance reminder" is an allowed kind of notification ----

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  'dues', 'attendance_reminder'));

-- ---------- One run per club per day -----------------------------------

create table if not exists public.attendance_reminder_runs (
  club_id  uuid not null references public.clubs (id) on delete cascade,
  day      date not null,
  sent     integer not null default 0,
  ran_at   timestamptz not null default now(),
  primary key (club_id, day)
);
alter table public.attendance_reminder_runs enable row level security;
revoke all on public.attendance_reminder_runs from anon, authenticated;

-- ---------- The sessions still waiting for attendance today -----------
-- Same rule as the coach Today screen: a session counts as taken once a
-- coach marks anyone (or every swimmer has a mark, e.g. all at a meet).

create or replace function public.untaken_sessions_on(p_club_id uuid, p_day date, p_time time)
returns table (session_id uuid, group_id uuid, group_name text, start_time time)
language sql stable security definer set search_path = public as $$
  select s.id, g.id, g.name, s.start_time
    from public.sessions s
    join public.groups g on g.id = s.group_id and g.archived_at is null
    left join lateral (
      select count(*) as marked,
             count(*) filter (where x.event_id is null) as by_coach
        from public.attendance x where x.session_id = s.id
    ) a on true
    left join lateral (
      select count(*) as swimmers from public.swimmers sw
       where sw.club_id = s.club_id
         and public.swimmer_group_on(sw.id, s.session_date) = s.group_id
         and public.expected_at_session(s.id, sw.id)
    ) n on true
    left join lateral (select count(*) as guests from public.session_guests(s.id)) q on true
   where s.club_id = p_club_id
     and s.session_date = p_day
     and s.status = 'scheduled'
     and s.start_time <= p_time
     and n.swimmers + q.guests > 0
     and a.by_coach = 0
     and a.marked < n.swimmers + q.guests
$$;

-- ---------- Send the reminders -----------------------------------------
-- Runs every hour; a club is reminded in the hour its clock says 7 PM.
-- p_now lets the tests pretend it is a certain time.

create or replace function public.send_attendance_reminders(p_now timestamptz default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  c record;
  v_local timestamp;
  v_day date;
  v_sent integer := 0;
  v_n integer;
begin
  for c in
    select cl.id, coalesce(cl.timezone, 'Asia/Manila') as tz
      from public.clubs cl
     where cl.status = 'approved'
  loop
    v_local := coalesce(p_now, now()) at time zone c.tz;
    if extract(hour from v_local) <> 19 then
      continue;
    end if;
    v_day := v_local::date;

    -- Once per club per day.
    insert into public.attendance_reminder_runs (club_id, day)
    values (c.id, v_day)
    on conflict do nothing;
    if not found then
      continue;
    end if;

    with untaken as (
      select * from public.untaken_sessions_on(c.id, v_day, v_local::time)
    ),
    -- Who hears about each session: the group's coaches in charge who are
    -- still coaches here, or the head coach if the group has none.
    in_charge as (
      select u.session_id, gc.user_id
        from untaken u
        join public.group_coaches gc on gc.group_id = u.group_id
        join public.club_members cm on cm.club_id = c.id and cm.user_id = gc.user_id
                                   and cm.role in ('head_coach', 'assistant_coach')
    ),
    who as (
      select * from in_charge
      union
      select u.session_id, cm.user_id
        from untaken u
        join public.club_members cm on cm.club_id = c.id and cm.role = 'head_coach'
       where not exists (select 1 from in_charge i where i.session_id = u.session_id)
    )
    insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
    select w.user_id, c.id, 'attendance_reminder',
           case when count(*) = 1 then 'Attendance not taken yet'
                else count(*) || ' sessions with no attendance yet' end,
           'Today: '
             || string_agg(u.group_name || ' ' || trim(to_char(u.start_time, 'FMHH12:MI AM')),
                           ', ' order by u.start_time, u.group_name)
             || '. Please take attendance before you forget.',
           jsonb_build_object('day', v_day,
             'items', jsonb_agg(jsonb_build_object('session_id', u.session_id,
                                                   'group', u.group_name,
                                                   'start', u.start_time)
                                order by u.start_time, u.group_name)),
           'attendance-reminder-' || v_day
      from who w
      join untaken u on u.session_id = w.session_id
     group by w.user_id;
    get diagnostics v_n = row_count;

    update public.attendance_reminder_runs set sent = v_n
     where club_id = c.id and day = v_day;
    v_sent := v_sent + v_n;
  end loop;
  return v_sent;
end;
$$;

revoke execute on function public.untaken_sessions_on(uuid, date, time) from public, anon, authenticated;
revoke execute on function public.send_attendance_reminders(timestamptz) from public, anon, authenticated;

-- ---------- Every hour, on the hour ---------------------------------------

do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  perform cron.schedule('attendance-reminders', '0 * * * *', 'select public.send_attendance_reminders()');
end
$migration$;
