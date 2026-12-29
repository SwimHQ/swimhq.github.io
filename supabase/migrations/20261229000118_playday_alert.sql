-- =====================================================================
-- SwimHQ update: Thursday "Almost there" alert for the playday game
-- =====================================================================
-- Plain-English summary:
--   * Every Thursday at 8 PM (club time, Manila by default), swimmers in
--     the Saturday playday race get an alert with their team's percentage
--     and how far the finish line is. 8 PM is an hour after coaches are
--     reminded about attendance they haven't taken.
--   * It goes to swimmers only, never to parents, and it only has the
--     team's total: no names, and nobody's own marks.
--   * It goes to swimmers who have training on Friday and can still change
--     the result. Swimmers who already said they can't make it, are
--     inactive, or train with another club don't get it.
--   * Nothing is sent while the game is off, to teams that always have a
--     fun Saturday, or when no attendance was taken this week.
-- Run playday_on_off.sql before this one. Run this once in the Supabase SQL
-- Editor. Running it again is safe. It is all or nothing: if any line
-- fails, nothing changes.
-- =====================================================================

begin;

do $$
begin
  if to_regclass('public.playday_off') is null then
    raise exception 'Run the file ending in playday_on_off.sql first, then this one.';
  end if;
  if to_regclass('public.swimmer_breaks') is null then
    raise exception 'Run the file ending in inactive_swimmers.sql first, then this one.';
  end if;
end $$;

-- ---------- "Playday" is an allowed kind of notification ---------------

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  'dues', 'attendance_reminder', 'schedule_changed', 'high_five',
                  'playday'));

-- ---------- Once per club per Thursday ----------------------------------

create table if not exists public.playday_alert_runs (
  club_id  uuid not null references public.clubs (id) on delete cascade,
  day      date not null,
  sent     integer not null default 0,
  ran_at   timestamptz not null default now(),
  primary key (club_id, day)
);
alter table public.playday_alert_runs enable row level security;
revoke all on public.playday_alert_runs from public, anon, authenticated;

-- ---------- Send the alerts ----------------------------------------------
-- Runs every hour; a club's swimmers hear from it in the hour its clock
-- says Thursday 8 PM. p_now lets the tests pretend it is a certain time.

create or replace function public.send_playday_alerts(p_now timestamptz default null)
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
       and exists (select 1 from public.playday_teams t where t.club_id = cl.id and not t.always_fun)
       and not exists (select 1 from public.playday_off o where o.club_id = cl.id)
  loop
    v_local := coalesce(p_now, now()) at time zone c.tz;
    if extract(isodow from v_local) <> 4 or extract(hour from v_local) <> 20 then
      continue;
    end if;
    v_day := v_local::date;

    insert into public.playday_alert_runs (club_id, day)
    values (c.id, v_day)
    on conflict do nothing;
    if not found then
      continue;
    end if;

    insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
    select distinct on (s.user_id) s.user_id, c.id, 'playday',
           case when w.is_playday then 'Your horse is past the finish line!'
                -- Friday can still make up about this much.
                when w.goal - w.percent <= 10 then 'Almost there!'
                else 'Friday is the last day of the race' end,
           case when w.is_playday
                then 'Your team is at ' || w.percent || '%. Stay at ' || w.goal || '% or more on Friday '
                     || case when f.playday then 'and Saturday is relay / playday!' else 'to win the race!' end
                when w.goal - w.percent <= 10
                then 'Your team is at ' || w.percent || '% and the finish line is ' || w.goal || '%. '
                     || case when f.playday then 'Friday''s training decides if Saturday is relay / playday!'
                             else 'Friday''s training decides the race!' end
                else 'Your team is at ' || w.percent || '% and the finish line is ' || w.goal || '%. '
                     || 'Come to training on Friday and push your horse further!' end,
           jsonb_build_object('team_id', w.team_id, 'percent', w.percent, 'goal', w.goal),
           'playday-' || v_day
      from public.work_out_playday(c.id) w
      join public.swimmers s on s.club_id = c.id and s.current_group_id = any (w.group_ids)
     cross join lateral (
       select s.current_group_id = any (w.saturday_group_ids) as playday) f
     where not w.always_fun
       and w.percent is not null
       and s.status = 'active' and s.user_id is not null
       and not exists (select 1 from public.training_elsewhere e where e.swimmer_id = s.id)
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = s.id and public.in_break(b, v_day + 1))
       -- Training on Friday that they are on the list for.
       and exists (
         select 1 from public.sessions x
          where x.group_id = s.current_group_id and x.session_date = v_day + 1
            and x.status <> 'cancelled'
            and public.expected_at_session(x.id, s.id)
            and not exists (select 1 from public.absence_notices n
                             where n.session_id = x.id and n.swimmer_id = s.id))
     order by s.user_id;
    get diagnostics v_n = row_count;

    update public.playday_alert_runs set sent = v_n where club_id = c.id and day = v_day;
    v_sent := v_sent + v_n;
  end loop;
  return v_sent;
end;
$$;

revoke execute on function public.send_playday_alerts(timestamptz) from public, anon, authenticated;

-- ---------- Every hour, on the hour ---------------------------------------

do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  perform cron.schedule('playday-alerts', '0 * * * *', 'select public.send_playday_alerts()');
end
$migration$;

commit;

-- ---------- Check -----------------------------------------------------
select case when not has_function_privilege('authenticated', 'public.send_playday_alerts(timestamptz)', 'execute')
             and not has_table_privilege('authenticated', 'public.playday_alert_runs', 'select')
            then 'The Thursday playday alert is ready'
            else 'Something is missing - send a screenshot to Claude' end as result;
