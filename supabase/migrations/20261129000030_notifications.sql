-- =====================================================================
-- SwimHQ update: notifications (in-app bell + phone/web push)
-- =====================================================================
-- Plain-English summary:
--   * Every person gets their own list of notifications (the bell in the
--     app). Swimmers get their own; parents get their children's.
--   * A notification is made when:
--       - new times are added for a swimmer (one per swimmer per meet,
--         saying how many PBs),
--       - a coach adds an event and leaves "Notify families" ticked,
--         or changes one with it ticked,
--       - training is cancelled (by a coach, a rest day or a break),
--       - training is added (a one-off session or a new weekly session),
--       - cancelled training is back on.
--   * Many changes made in one go (e.g. a two-week break) become ONE
--     notification per person, not dozens.
--   * Coaches don't get notifications for their own changes.
--   * Phones and browsers that turned on notifications are kept in
--     push_subscriptions. The "send-push" Edge Function sends them out.
--     Its keys (VAPID keys) are made by the function itself the first
--     time it runs and kept in push_keys, which nobody can read from the
--     app.
--   * The bell works even before push is set up.
--
-- Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- Tables ----------------------------------------------------

create table if not exists public.notifications (
  id            bigint generated always as identity primary key,
  user_id       uuid not null references auth.users (id) on delete cascade,
  club_id       uuid not null references public.clubs (id) on delete cascade,
  kind          text not null check (kind in
                  ('results', 'event', 'session_cancelled', 'session_added', 'session_restored')),
  swimmer_id    uuid references public.swimmers (id) on delete cascade,
  event_id      uuid references public.events (id) on delete cascade,
  title         text not null,
  body          text not null,
  -- The things this notification is about (a list under "items").
  data          jsonb not null default '{}'::jsonb,
  -- Changes made in one go share a key, so they become one notification.
  group_key     text not null,
  created_at    timestamptz not null default now(),
  read_at       timestamptz,
  push_sent_at  timestamptz
);
create index if not exists notifications_user_idx on public.notifications (user_id, created_at desc);
create index if not exists notifications_unsent_idx on public.notifications (id) where push_sent_at is null;
create index if not exists notifications_key_idx on public.notifications (user_id, group_key) where push_sent_at is null;

-- A browser or phone that said yes to notifications.
create table if not exists public.push_subscriptions (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  endpoint    text not null unique,
  p256dh      text not null,
  auth        text not null,
  user_agent  text,
  created_at  timestamptz not null default now()
);
create index if not exists push_subscriptions_user_idx on public.push_subscriptions (user_id);

-- The push keys. One row only. Made by the send-push function.
create table if not exists public.push_keys (
  id           integer primary key default 1 check (id = 1),
  public_key   text not null,
  private_key  text not null,
  created_at   timestamptz not null default now()
);

-- ---------- Privacy rules ---------------------------------------------

alter table public.notifications      enable row level security;
alter table public.push_subscriptions enable row level security;
alter table public.push_keys          enable row level security;

drop policy if exists "See your own notifications" on public.notifications;
create policy "See your own notifications" on public.notifications
  for select to authenticated using (user_id = auth.uid());
drop policy if exists "See your own devices" on public.push_subscriptions;
create policy "See your own devices" on public.push_subscriptions
  for select to authenticated using (user_id = auth.uid());
-- push_keys has no policy: the app can't read it.

-- Reading only. Every change goes through the functions below.
revoke all on public.notifications, public.push_subscriptions, public.push_keys from anon;
revoke all on public.push_keys from authenticated;
revoke insert, update, delete on public.notifications, public.push_subscriptions from authenticated;
grant select on public.notifications, public.push_subscriptions to authenticated;

-- ---------- Wording ---------------------------------------------------

-- "Tue 2 Dec"
create or replace function public.notif_day(p_date text)
returns text language sql stable as $$
  select to_char(p_date::date, 'Dy FMDD Mon')
$$;

-- "5:30 AM"
create or replace function public.notif_time(p_time text)
returns text language sql stable as $$
  select to_char(p_time::time, 'FMHH12:MI AM')
$$;

-- "Tue 2 Dec" or "Tue 2 Dec to Fri 5 Dec"
create or replace function public.notif_days(p_first text, p_last text)
returns text language sql stable as $$
  select case when p_first = p_last then public.notif_day(p_first)
              else public.notif_day(p_first) || ' to ' || public.notif_day(p_last) end
$$;

-- The title and text of a notification, from its list of items.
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
    title := case when v_one ->> 'reason' = 'updated' then 'Event changed: ' else 'New event: ' end
             || (v_one ->> 'title');
    body := public.notif_days(v_one ->> 'date', v_one ->> 'end')
            || coalesce(', ' || public.notif_time(v_one ->> 'start'), '')
            || coalesce(' at ' || (v_one ->> 'venue'), '');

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

-- ---------- Making notifications --------------------------------------

-- Adds one item to a person's notification, or starts a new one. Items
-- with the same key (made in the same go) join the same notification.
create or replace function public.notify_person(
  p_user uuid, p_club uuid, p_kind text, p_key text, p_item jsonb,
  p_swimmer uuid default null, p_event uuid default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_row public.notifications;
  v_items jsonb;
  v_text record;
begin
  -- Nobody is told about their own change.
  if p_user is null or p_user is not distinct from auth.uid() then
    return;
  end if;
  select * into v_row from public.notifications
   where user_id = p_user and group_key = p_key and push_sent_at is null
   for update;
  if v_row.id is not null then
    if v_row.data -> 'items' @> jsonb_build_array(p_item) then
      return;  -- e.g. a parent of two swimmers in the same group
    end if;
    v_items := (v_row.data -> 'items') || jsonb_build_array(p_item);
  else
    v_items := jsonb_build_array(p_item);
  end if;
  select * into v_text from public.notification_text(p_kind, v_items);
  if v_row.id is not null then
    update public.notifications
       set data = jsonb_build_object('items', v_items), title = v_text.title, body = v_text.body
     where id = v_row.id;
  else
    insert into public.notifications (user_id, club_id, kind, swimmer_id, event_id, title, body, data, group_key)
    values (p_user, p_club, p_kind, p_swimmer, p_event, v_text.title, v_text.body,
            jsonb_build_object('items', v_items), p_key);
  end if;
end;
$$;

-- The logins to tell about these swimmers: their own and their parents'.
create or replace function public.family_logins(p_swimmer_ids uuid[])
returns setof uuid language sql stable security definer set search_path = public as $$
  select user_id from public.swimmers where id = any (p_swimmer_ids) and user_id is not null
  union
  select parent_user_id from public.parent_links where swimmer_id = any (p_swimmer_ids)
$$;

-- The active swimmers now in a group.
create or replace function public.group_swimmer_ids(p_group_id uuid)
returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(id), '{}') from public.swimmers
   where current_group_id = p_group_id and status = 'active'
$$;

-- New times: one notification per swimmer per meet.
create or replace function public.notify_new_result()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_user uuid;
begin
  select * into v_swimmer from public.swimmers where id = new.swimmer_id;
  if v_swimmer.id is null then
    return null;
  end if;
  for v_user in select * from public.family_logins(array[v_swimmer.id]) loop
    perform public.notify_person(
      v_user, new.club_id, 'results',
      'results:' || new.swimmer_id || ':' || new.meet_name || ':' || txid_current(),
      jsonb_build_object('result', new.result_id, 'first', v_swimmer.first_name,
                         'meet', new.meet_name, 'pb', new.is_pb),
      p_swimmer => new.swimmer_id);
  end loop;
  return null;
end;
$$;

drop trigger if exists result_notifications_notify on public.result_notifications;
create trigger result_notifications_notify
  after insert on public.result_notifications
  for each row execute function public.notify_new_result();

-- New or changed events (when "Notify families" is ticked).
create or replace function public.notify_event()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_swimmers uuid[];
  v_user uuid;
begin
  select * into v_event from public.events where id = new.event_id;
  if v_event.id is null or v_event.end_date < public.club_today(v_event.club_id) then
    return null;
  end if;
  select coalesce(array_agg(s.id), '{}') into v_swimmers
    from public.swimmers s
   where s.club_id = v_event.club_id and s.status = 'active'
     and (v_event.whole_club
          or s.current_group_id in (select group_id from public.event_groups where event_id = v_event.id));
  for v_user in select * from public.family_logins(v_swimmers) loop
    perform public.notify_person(
      v_user, v_event.club_id, 'event',
      'event:' || v_event.id || ':' || txid_current(),
      jsonb_build_object('title', v_event.title, 'reason', new.reason,
                         'date', v_event.start_date::text, 'end', v_event.end_date::text,
                         'start', v_event.start_time::text, 'venue', v_event.venue),
      p_event => v_event.id);
  end loop;
  return null;
end;
$$;

drop trigger if exists event_notifications_notify on public.event_notifications;
create trigger event_notifications_notify
  after insert on public.event_notifications
  for each row execute function public.notify_event();

-- Tells a group's families about one session.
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
  for v_user in select * from public.family_logins(public.group_swimmer_ids(p_session.group_id)) loop
    perform public.notify_person(
      v_user, p_session.club_id, p_kind, p_kind || ':' || txid_current(),
      jsonb_strip_nulls(jsonb_build_object(
        'session', p_session.id, 'group', v_group, 'date', p_session.session_date::text,
        'start', p_session.start_time::text, 'venue', p_session.venue, 'why', p_why)));
  end loop;
end;
$$;

-- Cancelled, back on, or a one-off session added.
create or replace function public.notify_session_change()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_why text;
begin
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

drop trigger if exists sessions_notify on public.sessions;
create trigger sessions_notify
  after insert or update of status on public.sessions
  for each row execute function public.notify_session_change();

-- A new line in a group's weekly schedule.
create or replace function public.notify_weekly_session()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_group text;
  v_first date;
  v_user uuid;
begin
  select name into v_group from public.groups where id = new.group_id and archived_at is null;
  if v_group is null then
    return null;
  end if;
  -- The first day it runs.
  v_first := new.starts_on + ((new.weekday - extract(isodow from new.starts_on)::integer + 7) % 7);
  if new.ends_on is not null and v_first > new.ends_on then
    return null;
  end if;
  for v_user in select * from public.family_logins(public.group_swimmer_ids(new.group_id)) loop
    perform public.notify_person(
      v_user, new.club_id, 'session_added', 'session_added:' || txid_current(),
      jsonb_build_object('weekly', true, 'line', new.id, 'group', v_group,
                         'date', v_first::text, 'start', new.start_time::text));
  end loop;
  return null;
end;
$$;

drop trigger if exists weekly_sessions_notify on public.weekly_sessions;
create trigger weekly_sessions_notify
  after insert on public.weekly_sessions
  for each row execute function public.notify_weekly_session();

-- ---------- For the app -----------------------------------------------

-- How many unread notifications the signed-in person has.
create or replace function public.unread_notifications_count()
returns integer language sql stable security definer set search_path = public as $$
  select count(*)::integer from public.notifications where user_id = auth.uid() and read_at is null
$$;

-- Marks notifications as read (all of them if p_ids is left out).
create or replace function public.mark_notifications_read(p_ids bigint[] default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  update public.notifications set read_at = now()
   where user_id = auth.uid() and read_at is null
     and (p_ids is null or id = any (p_ids));
end;
$$;

-- The public push key the browser needs to turn on notifications. Empty
-- until the send-push function has run once.
create or replace function public.push_public_key()
returns text language sql stable security definer set search_path = public as $$
  select public_key from public.push_keys where id = 1
$$;

-- Remembers this browser/phone for the signed-in person.
create or replace function public.save_push_subscription(
  p_endpoint text, p_p256dh text, p_auth text, p_user_agent text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
begin
  if coalesce(p_endpoint, '') !~ '^https://' or coalesce(p_p256dh, '') = '' or coalesce(p_auth, '') = '' then
    raise exception 'That device can''t get notifications.';
  end if;
  insert into public.push_subscriptions (user_id, endpoint, p256dh, auth, user_agent)
  values (v_user, p_endpoint, p_p256dh, p_auth, left(p_user_agent, 300))
  on conflict (endpoint) do update
    set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth,
        user_agent = excluded.user_agent;
end;
$$;

-- Forgets this browser/phone (when notifications are turned off, or on
-- sign-out).
create or replace function public.remove_push_subscription(p_endpoint text)
returns void language plpgsql security definer set search_path = public as $$
begin
  delete from public.push_subscriptions where endpoint = p_endpoint and user_id = auth.uid();
end;
$$;

-- ---------- For the send-push function (service role only) -----------

create or replace function public.get_push_keys()
returns table (public_key text, private_key text)
language sql stable security definer set search_path = public as $$
  select public_key, private_key from public.push_keys where id = 1
$$;

-- Saves the keys the first time. Keeps the old ones if they exist.
create or replace function public.set_push_keys(p_public_key text, p_private_key text)
returns void language sql security definer set search_path = public as $$
  insert into public.push_keys (id, public_key, private_key) values (1, p_public_key, p_private_key)
  on conflict (id) do nothing
$$;

-- Takes the next notifications to push and marks them as pushed, so two
-- runs never send the same one. Ones older than 6 hours are skipped
-- (marked, not sent), so turning push on doesn't send a pile of old news.
-- Returns each notification with the devices to send it to (empty when
-- there are none, or it is too old). No rows back = nothing left to send.
create or replace function public.claim_push_batch(p_limit integer default 200)
returns table (id bigint, title text, body text, kind text, devices jsonb)
language plpgsql security definer set search_path = public as $$
begin
  -- Tidy up: read notifications are kept for 90 days.
  delete from public.notifications n where n.read_at is not null and n.created_at < now() - interval '90 days';

  return query
  with picked as (
    select n.id from public.notifications n
     where n.push_sent_at is null
     order by n.id
     limit greatest(coalesce(p_limit, 200), 1)
     for update skip locked
  ), marked as (
    update public.notifications n set push_sent_at = now()
      from picked where n.id = picked.id
    returning n.id, n.user_id, n.title, n.body, n.kind, n.created_at
  )
  select m.id, m.title, m.body, m.kind,
         case when m.created_at > now() - interval '6 hours' then
           jsonb_agg(jsonb_build_object('endpoint', s.endpoint, 'p256dh', s.p256dh, 'auth', s.auth))
             filter (where s.endpoint is not null)
         end
    from marked m
    left join public.push_subscriptions s on s.user_id = m.user_id
   group by m.id, m.title, m.body, m.kind, m.created_at
   order by m.id;
end;
$$;

-- Forgets devices the push service says are gone.
create or replace function public.remove_dead_push_subscriptions(p_endpoints text[])
returns void language sql security definer set search_path = public as $$
  delete from public.push_subscriptions where endpoint = any (p_endpoints)
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.notify_person(uuid, uuid, text, text, jsonb, uuid, uuid),
  public.family_logins(uuid[]),
  public.group_swimmer_ids(uuid),
  public.notify_new_result(),
  public.notify_event(),
  public.notify_session(public.sessions, text, text),
  public.notify_session_change(),
  public.notify_weekly_session(),
  public.get_push_keys(),
  public.set_push_keys(text, text),
  public.claim_push_batch(integer),
  public.remove_dead_push_subscriptions(text[])
from public, anon, authenticated;

grant execute on function
  public.get_push_keys(),
  public.set_push_keys(text, text),
  public.claim_push_batch(integer),
  public.remove_dead_push_subscriptions(text[])
to service_role;

revoke execute on function
  public.unread_notifications_count(),
  public.mark_notifications_read(bigint[]),
  public.push_public_key(),
  public.save_push_subscription(text, text, text, text),
  public.remove_push_subscription(text)
from public, anon;

grant execute on function
  public.unread_notifications_count(),
  public.mark_notifications_read(bigint[]),
  public.push_public_key(),
  public.save_push_subscription(text, text, text, text),
  public.remove_push_subscription(text)
to authenticated;
