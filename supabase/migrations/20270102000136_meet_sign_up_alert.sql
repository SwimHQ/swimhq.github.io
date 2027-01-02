-- =====================================================================
-- SwimHQ update: meets ask families to sign up, with deadlines and reminders
-- =====================================================================
-- Plain-English summary:
--   * A new meet with a web link asks families to sign up. Parents and
--     swimmers each have three texts that take turns, the swimmers' about
--     their team. It replaces the "New event" alert.
--   * A meet without a link sends "New meet". The sign-up alert goes out
--     when a coach adds the link. By itself it goes once per meet; coaches
--     can send it again.
--   * Coaches can put a sign-up deadline on a meet and pick when families
--     are reminded: 1 week, 3 days or 1 day before, or on the last day.
--     Reminders go out at 9 AM on the club's clock, only for meets with a
--     web link, and have three texts that take turns.
--   * None of these go to swimmers already ticked under "Swimmers going",
--     or to their parents (unless another child isn't ticked).
--   * Families see the deadline on the meet.
--   * Other changes, and events that are not meets, send the same as before.
--     Unticking "Notify families" still sends nothing.
--   * Meets already in the calendar with a link don't send the alert by
--     themselves. Running this sends nothing by itself.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- When families were asked to sign up. Empty: not yet.
do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'events'
                    and column_name = 'sign_up_alert_at') then
    alter table public.events add column sign_up_alert_at timestamptz;
    -- Families already heard about these.
    update public.events set sign_up_alert_at = now() where kind = 'meet' and link is not null;
  end if;
end;
$$;

-- The last day to sign up (null = none), and how many days before it
-- families are reminded (0 = on the day, empty = no reminders).
alter table public.events add column if not exists sign_up_by date;
alter table public.events add column if not exists sign_up_remind_days integer[] not null default '{3,1}';

-- Which reminders went out, so each goes once. A new deadline starts over.
create table if not exists public.meet_sign_up_reminders_sent (
  event_id    uuid not null references public.events (id) on delete cascade,
  sign_up_by  date not null,
  day         integer not null,
  sent_at     timestamptz not null default now(),
  primary key (event_id, sign_up_by, day)
);
alter table public.meet_sign_up_reminders_sent enable row level security;
revoke all on public.meet_sign_up_reminders_sent from public, anon, authenticated;

-- ---------- The deadline ----------------------------------------------

create or replace function public.save_meet_deadline(
  p_event_id uuid, p_sign_up_by date, p_remind_days integer[] default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_days integer[];
begin
  perform public.require_signed_in();
  select * into v_event from public.events where id = p_event_id for update;
  if v_event.id is null or not public.is_coach(v_event.club_id) then
    raise exception 'Only coaches can add or change events.' using errcode = '42501';
  end if;
  if p_sign_up_by is not null and v_event.kind <> 'meet' then
    raise exception 'Only meets have a sign-up deadline.';
  end if;
  if p_sign_up_by > v_event.start_date then
    raise exception 'The sign-up deadline must be on or before the first day of the meet.';
  end if;
  select coalesce(array_agg(distinct d order by d desc), '{}') into v_days
    from unnest(coalesce(p_remind_days, v_event.sign_up_remind_days)) d;
  if array_position(v_days, null) is not null or 0 > any (v_days) or 14 < any (v_days) then
    raise exception 'Reminders can be up to 14 days before the sign-up deadline.';
  end if;
  update public.events set sign_up_by = p_sign_up_by, sign_up_remind_days = v_days
   where id = p_event_id;
end;
$$;

-- ---------- The words ---------------------------------------------------

-- Same as before, plus the wording for meets.
create or replace function public.notification_text(p_kind text, p_items jsonb, out title text, out body text)
language plpgsql stable as $$
declare
  v_n integer := jsonb_array_length(p_items);
  v_one jsonb := p_items -> 0;
  v_groups text;
  v_first text;
  v_last text;
  v_why text;
  v_pbs integer;
  v_weekly integer;
begin
  select string_agg(distinct i ->> 'group', ', '), min(i ->> 'date'), max(i ->> 'date'),
         min(i ->> 'why'), count(*) filter (where (i ->> 'pb')::boolean),
         count(*) filter (where (i ->> 'weekly')::boolean)
    into v_groups, v_first, v_last, v_why, v_pbs, v_weekly
    from jsonb_array_elements(p_items) i;

  if p_kind = 'results' then
    title := (v_one ->> 'first') || ': new results';
    body := v_n || case when v_n = 1 then ' new time' else ' new times' end
            || ' from ' || (v_one ->> 'meet')
            || case when v_pbs = 0 then ''
                    when v_pbs = 1 then ', including a PB!'
                    else ', including ' || v_pbs || ' PBs!' end;

  elsif p_kind = 'event' then
    body := public.notif_days(v_one ->> 'date', v_one ->> 'end')
            || coalesce(', ' || public.notif_time(v_one ->> 'start'), '')
            || coalesce(' at ' || (v_one ->> 'venue'), '');
    -- Miguel's wording (2027-01-02). v (0, 1 or 2) picks one of three texts.
    if v_one ->> 'reason' = 'deadline' then
      title := case v_one ->> 'v'
                 when '0' then 'Last call for ' || (v_one ->> 'title') || ' 📣'
                 when '1' then (v_one ->> 'title') || ' is still waiting for your reply 👀'
                 else 'Final lap to join ' || (v_one ->> 'title') || ' 🏁' end;
      body := 'Sign-up closes ' || public.notif_day(v_one ->> 'sign_up_by') || '. '
              || case v_one ->> 'v'
                   when '0' then 'Cheering from the stands is fun, but racing is better!'
                   when '1' then 'Don''t make it double text!'
                   else 'Sprint finish, go!' end;
    elsif v_one ->> 'reason' = 'sign_up' and (v_one ->> 'swimmer')::boolean then
      title := case v_one ->> 'v'
                 when '0' then 'Don''t leave your teammates hanging 🤝'
                 when '1' then 'FOMO is real. So is ' || (v_one ->> 'title') || ' 👀'
                 else 'The relay needs legs. Yours, actually 🦵' end;
      body := case when v_one ->> 'v' = '1'
                   then body || '. Be in the team photo, not just liking it. Sign up now!'
                   else (v_one ->> 'title') || ', ' || body || '. Sign up now!' end;
    elsif v_one ->> 'reason' = 'sign_up' then
      title := case v_one ->> 'v'
                 when '0' then 'Free parking not guaranteed. Proud parent moments are 🥹'
                 when '1' then 'Your weekend plans just got wet 💦'
                 else 'Warm up those cheering voices 📣' end;
      body := (v_one ->> 'title') || ', ' || body
              || case when v_one ->> 'v' in ('0', '1') then '. Sign up now!'
                      else '. Your swimmer does the laps, you do the yelling. Sign up now!' end;
    else
      title := case when v_one ->> 'reason' = 'updated' then 'Event changed: '
                    when v_one ->> 'kind' = 'meet' then 'New meet: '
                    else 'New event: ' end
               || (v_one ->> 'title');
    end if;

  elsif p_kind = 'session_cancelled' then
    if v_n = 1 then
      title := 'Training cancelled';
      body := (v_one ->> 'group') || ': ' || public.notif_day(v_one ->> 'date')
              || ', ' || public.notif_time(v_one ->> 'start');
    else
      title := v_n || ' training sessions cancelled';
      body := v_groups || ': ' || public.notif_days(v_first, v_last);
    end if;
    body := body || coalesce(' (' || v_why || ')', '');

  elsif p_kind = 'session_restored' then
    title := case when v_n = 1 then 'Training is back on' else v_n || ' training sessions are back on' end;
    body := case when v_n = 1
                 then (v_one ->> 'group') || ': ' || public.notif_day(v_one ->> 'date')
                      || ', ' || public.notif_time(v_one ->> 'start')
                 else v_groups || ': ' || public.notif_days(v_first, v_last) end;

  else -- session_added
    if v_n = 1 and v_weekly = 1 then
      title := 'New weekly training session';
      body := (v_one ->> 'group') || ': every ' || trim(to_char((v_one ->> 'date')::date, 'Day'))
              || ', ' || public.notif_time(v_one ->> 'start')
              || ', from ' || public.notif_day(v_one ->> 'date');
    elsif v_n = 1 then
      title := 'Extra training session';
      body := (v_one ->> 'group') || ': ' || public.notif_day(v_one ->> 'date')
              || ', ' || public.notif_time(v_one ->> 'start')
              || coalesce(' at ' || (v_one ->> 'venue'), '');
    else
      title := v_n || ' training sessions added';
      body := v_groups || ': ' || public.notif_days(v_first, v_last)
              || case when v_weekly > 0 then ' (weekly)' else '' end;
    end if;
  end if;
end;
$$;

-- ---------- Who is asked, and asking them -------------------------------

-- The logins of the swimmers a meet is for who are not ticked as going,
-- and their parents'.
create or replace function public.meet_sign_up_logins(p_event_id uuid)
returns setof uuid language sql stable security definer set search_path = public as $$
  select f from public.family_logins(array(
    select s.id
      from public.events e
      join public.swimmers s on s.club_id = e.club_id and s.status = 'active'
     where e.id = p_event_id
       and public.meet_is_for(e.meet_for, s.gender)
       and (e.whole_club
            or s.current_group_id in (select group_id from public.event_groups where event_id = e.id))
       and not exists (select 1 from public.event_swimmers es
                        where es.event_id = e.id and es.swimmer_id = s.id))) f
$$;
-- Sends the sign-up alert ('sign_up') or the reminder ('deadline') to all
-- of them. Each has three texts that take turns for each person, so nobody
-- gets the same one twice in a row. Gives back how many people got it.
create or replace function public.ask_to_sign_up(p_event_id uuid, p_reason text)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_user uuid;
  v_last integer;
  v_sent integer := 0;
begin
  select * into v_event from public.events where id = p_event_id;
  for v_user in select * from public.meet_sign_up_logins(p_event_id) loop
    -- Nobody is told about their own change.
    continue when v_user is not distinct from auth.uid();
    v_last := null;
    select (n.data -> 'items' -> 0 ->> 'v')::integer into v_last
      from public.notifications n
     where n.user_id = v_user and n.kind = 'event'
       and n.data -> 'items' -> 0 ->> 'reason' = p_reason
     order by n.id desc limit 1;
    perform public.notify_person(
      v_user, v_event.club_id, 'event',
      'event-' || p_reason || ':' || v_event.id || ':' || txid_current(),
      jsonb_build_object('title', v_event.title, 'kind', v_event.kind, 'reason', p_reason,
                         'v', (coalesce(v_last, -1) + 1) % 3,
                         'swimmer', exists (select 1 from public.swimmers s
                                             where s.user_id = v_user and s.club_id = v_event.club_id),
                         'sign_up_by', v_event.sign_up_by,
                         'date', v_event.start_date::text, 'end', v_event.end_date::text,
                         'start', v_event.start_time::text, 'venue', v_event.venue),
      p_event => v_event.id);
    v_sent := v_sent + 1;
  end loop;
  return v_sent;
end;
$$;

-- Same as before, plus the sign-up alert.
create or replace function public.notify_event()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_swimmers uuid[];
  v_asked uuid[] := '{}';  -- logins asked to sign up
  v_user uuid;
begin
  select * into v_event from public.events where id = new.event_id;
  if v_event.id is null or v_event.end_date < public.club_today(v_event.club_id) then
    return null;
  end if;
  select coalesce(array_agg(s.id), '{}') into v_swimmers
    from public.swimmers s
   where s.club_id = v_event.club_id and s.status = 'active'
     and public.meet_is_for(v_event.meet_for, s.gender)
     and (v_event.whole_club
          or s.current_group_id in (select group_id from public.event_groups where event_id = v_event.id));

  -- The first time families hear of a meet they can sign up for.
  if v_event.kind = 'meet' and v_event.link is not null and v_event.sign_up_alert_at is null
     and v_event.start_date >= public.club_today(v_event.club_id) then
    update public.events set sign_up_alert_at = now() where id = v_event.id;
    v_asked := array(select public.meet_sign_up_logins(v_event.id));
    perform public.ask_to_sign_up(v_event.id, 'sign_up');
  end if;

  for v_user in select * from public.family_logins(v_swimmers) loop
    continue when v_user = any (v_asked);
    perform public.notify_person(
      v_user, v_event.club_id, 'event',
      'event:' || v_event.id || ':' || txid_current(),
      jsonb_build_object('title', v_event.title, 'kind', v_event.kind,
                         'reason', new.reason,
                         'date', v_event.start_date::text, 'end', v_event.end_date::text,
                         'start', v_event.start_time::text, 'venue', v_event.venue),
      p_event => v_event.id);
  end loop;
  return null;
end;
$$;

-- ---------- Send again --------------------------------------------------

-- Sends the sign-up alert again. Gives back how many people got it.
create or replace function public.send_meet_sign_up_again(p_event_id uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_sent integer;
begin
  perform public.require_signed_in();
  select * into v_event from public.events where id = p_event_id for update;
  if v_event.id is null or not public.is_coach(v_event.club_id) then
    raise exception 'Only coaches can send alerts.' using errcode = '42501';
  end if;
  if v_event.kind <> 'meet' or v_event.link is null then
    raise exception 'Add a web link to the meet first, so families can sign up.';
  end if;
  if v_event.start_date < public.club_today(v_event.club_id) then
    raise exception 'This meet has already started.';
  end if;
  if v_event.sign_up_by < public.club_today(v_event.club_id) then
    raise exception 'Sign-up for this meet has closed. Change the deadline first.';
  end if;
  -- Two coaches, or two taps, at the same time.
  if v_event.sign_up_alert_at > now() - interval '10 minutes' then
    raise exception 'Families got this alert a few minutes ago. Try again later.';
  end if;
  v_sent := public.ask_to_sign_up(p_event_id, 'sign_up');
  if v_sent > 0 then
    update public.events set sign_up_alert_at = now() where id = p_event_id;
  end if;
  return v_sent;
end;
$$;

-- ---------- Reminders before the deadline -------------------------------
-- Runs every hour; a club's families hear from it at 9 AM on the club's
-- clock, or later that day if the server was down. p_now lets the tests
-- pretend it is a certain time.

create or replace function public.send_meet_sign_up_reminders(p_now timestamptz default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  e record;
  v_sent integer := 0;
begin
  for e in
    select x.id, x.sign_up_by, x.sign_up_by - l.day as days_left
      from public.events x
      join public.clubs cl on cl.id = x.club_id and cl.status = 'approved'
     cross join lateral (
       select (coalesce(p_now, now()) at time zone coalesce(cl.timezone, 'Asia/Manila')) as at) t
     cross join lateral (select t.at::date as day, extract(hour from t.at) as hour) l
     where x.kind = 'meet' and x.link is not null
       and l.hour between 9 and 20
       and x.start_date >= l.day
       and x.sign_up_by - l.day = any (x.sign_up_remind_days)
       -- Not on a day they already got the sign-up alert.
       and (x.sign_up_alert_at is null
            or (x.sign_up_alert_at at time zone coalesce(cl.timezone, 'Asia/Manila'))::date <> l.day)
  loop
    insert into public.meet_sign_up_reminders_sent (event_id, sign_up_by, day)
    values (e.id, e.sign_up_by, e.days_left)
    on conflict do nothing;
    if not found then
      continue;
    end if;
    v_sent := v_sent + public.ask_to_sign_up(e.id, 'deadline');
  end loop;
  return v_sent;
end;
$$;

-- ---------- What families see ------------------------------------------

-- Same as before, plus the sign-up deadline.
drop function if exists public.swimmer_events(uuid, date, date);
create or replace function public.swimmer_events(p_swimmer_id uuid, p_from date, p_to date)
returns table (
  event_id    uuid,
  title       text,
  kind        text,
  start_date  date,
  end_date    date,
  start_time  time,
  end_time    time,
  venue       text,
  course      text,
  notes       text,
  link        text,
  updated_at  timestamptz,
  meet_for    text,
  sign_up_by  date
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_club uuid;
  v_gender public.swimmer_gender;
begin
  perform public.require_signed_in();
  select club_id, gender into v_club, v_gender from public.swimmers where id = p_swimmer_id;
  if v_club is null or not (public.can_see_swimmer(p_swimmer_id) or public.is_superadmin()) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select e.id, e.title, e.kind::text, e.start_date, e.end_date, e.start_time, e.end_time,
         e.venue, e.course::text, e.notes, e.link, e.updated_at, e.meet_for, e.sign_up_by
  from public.events e
  where e.club_id = v_club
    and e.end_date >= p_from
    and e.start_date <= p_to
    and public.meet_is_for(e.meet_for, v_gender)
    and (e.whole_club or exists (
          select 1 from public.event_groups eg
          where eg.event_id = e.id
            and eg.group_id = public.swimmer_group_on(
                  p_swimmer_id, greatest(e.start_date, public.club_today(v_club)))))
  order by e.start_date, e.start_time nulls first, e.title;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.meet_sign_up_logins(uuid) from public, anon, authenticated;
revoke execute on function public.ask_to_sign_up(uuid, text) from public, anon, authenticated;
revoke execute on function public.send_meet_sign_up_reminders(timestamptz) from public, anon, authenticated;
revoke execute on function
  public.save_meet_deadline(uuid, date, integer[]),
  public.send_meet_sign_up_again(uuid),
  public.swimmer_events(uuid, date, date)
from public, anon;
grant execute on function
  public.save_meet_deadline(uuid, date, integer[]),
  public.send_meet_sign_up_again(uuid),
  public.swimmer_events(uuid, date, date)
to authenticated;

-- ---------- Every hour, on the hour ---------------------------------------

do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  perform cron.schedule('meet-sign-up-reminders', '0 * * * *', 'select public.send_meet_sign_up_reminders()');
end
$migration$;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.save_meet_deadline(uuid, date, integer[])', 'execute')
             and not has_function_privilege('authenticated', 'public.send_meet_sign_up_reminders(timestamptz)', 'execute')
             and not has_table_privilege('authenticated', 'public.meet_sign_up_reminders_sent', 'select')
            then 'Sign-up alerts, deadlines and reminders are ready'
            else 'Something is missing - send a screenshot to Claude' end as result;
