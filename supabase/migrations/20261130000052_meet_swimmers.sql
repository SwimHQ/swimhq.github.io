-- =====================================================================
-- SwimHQ update: swimmers going to a meet get "Competition" attendance
-- =====================================================================
-- Plain-English summary:
--   * On a Meet event, coaches tick the swimmers who are going.
--   * Those swimmers are marked "Competition" (counts as 1, like
--     Present) for every training session they would have had on the
--     meet days. Marks are only written on or after the day itself
--     (attendance can't be taken ahead), so for a meet in the future
--     they appear on each meet day, automatically.
--   * A mark a coach already picked is kept (Present, Late, Excused and
--     so on). Only "not taken yet" is filled in, plus Absent for a
--     swimmer who has just been added to the list (they were most
--     likely marked Absent because they were away at the meet).
--   * Taking a swimmer off the list, moving the meet to other days or
--     deleting the meet takes back the Competition marks it added
--     (unless a coach has changed that mark since): back to Absent if
--     the session's attendance was already taken, otherwise blank.
--   * "Cancel training these days": cancelled sessions get no marks,
--     and cancelling a session now quietly removes these automatic
--     marks first instead of refusing.
--   * The Today screen doesn't count a session as "Taken" just because
--     of these automatic marks, so the reminder to take attendance for
--     everyone else still shows.
--   * Same 7-day rule as attendance: after 7 days only the head coach's
--     changes to the list touch the marks.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- ---------- Tables ----------------------------------------------------

-- The swimmers going to a meet.
create table if not exists public.event_swimmers (
  event_id    uuid not null,
  club_id     uuid not null,
  swimmer_id  uuid not null,
  added_by    uuid references auth.users (id) on delete set null,
  added_at    timestamptz not null default now(),
  primary key (event_id, swimmer_id),
  foreign key (event_id, club_id) references public.events (id, club_id) on delete cascade,
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists event_swimmers_swimmer_idx on public.event_swimmers (swimmer_id);

alter table public.event_swimmers enable row level security;
drop policy if exists "Coaches see meet swimmers" on public.event_swimmers;
create policy "Coaches see meet swimmers" on public.event_swimmers
  for select to authenticated using (public.is_coach(club_id) or public.is_superadmin());
revoke all on public.event_swimmers from anon;
revoke insert, update, delete on public.event_swimmers from authenticated;
grant select on public.event_swimmers to authenticated;

-- The meet that added a Competition mark automatically. Empty for marks a
-- coach picked. Deleting the meet removes the marks it added.
alter table public.attendance
  add column if not exists event_id uuid references public.events (id) on delete cascade;
create index if not exists attendance_event_idx on public.attendance (event_id) where event_id is not null;

-- Once a coach changes an automatic mark to anything else, it is theirs:
-- the meet no longer owns it.
create or replace function public.attendance_drop_meet_link()
returns trigger language plpgsql as $$
begin
  if new.status::text <> 'competition' then
    new.event_id := null;
  end if;
  return new;
end;
$$;

drop trigger if exists attendance_drop_meet_link on public.attendance;
create trigger attendance_drop_meet_link
  before insert or update on public.attendance
  for each row execute function public.attendance_drop_meet_link();

-- ---------- Writing the marks -----------------------------------------

-- Marks p_swimmer_ids "Competition" for the meet's sessions between p_from
-- and p_to (and never after today). Fills "not taken"; also replaces
-- Absent when p_replace_absent. Only sessions the swimmer was expected at
-- (their group that day, or ticked for it), never cancelled ones.
create or replace function public.apply_meet_marks(
  p_event_id uuid, p_swimmer_ids uuid[], p_from date, p_to date, p_replace_absent boolean)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_count integer;
begin
  select * into v_event from public.events where id = p_event_id;
  if v_event.id is null or v_event.kind <> 'meet' or coalesce(cardinality(p_swimmer_ids), 0) = 0 then
    return 0;
  end if;

  with added as (
    insert into public.attendance
      (club_id, session_id, swimmer_id, status, marked_by, marked_at, event_id)
    select v_event.club_id, s.id, sw.id, 'competition', auth.uid(), now(), v_event.id
    from public.sessions s
    join public.swimmers sw on sw.club_id = s.club_id
    where s.club_id = v_event.club_id
      and s.status <> 'cancelled'
      and s.session_date between greatest(v_event.start_date, p_from)
                             and least(v_event.end_date, p_to, public.club_today(v_event.club_id))
      and sw.id = any (p_swimmer_ids)
      and sw.status <> 'left'
      and ((public.swimmer_group_on(sw.id, s.session_date) = s.group_id
            and public.expected_at_session(s.id, sw.id))
           or public.ticked_at_session(s.id, sw.id))
    on conflict (session_id, swimmer_id) do update
      set status = 'competition', excuse_reason = null, marked_by = excluded.marked_by,
          marked_at = excluded.marked_at, event_id = excluded.event_id
      where p_replace_absent and attendance.status = 'absent'
    returning 1
  )
  select count(*) into v_count from added;
  return v_count;
end;
$$;

-- Takes back automatic meet marks. On a session a coach already took,
-- the swimmer goes back to Absent (like everyone else not marked there);
-- otherwise the mark is removed, so the session shows "not taken" again.
create or replace function public.take_back_meet_marks(p_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(cardinality(p_ids), 0) = 0 then
    return;
  end if;
  update public.attendance a
     set status = 'absent', excuse_reason = null, marked_by = auth.uid(), marked_at = now()
   where a.id = any (p_ids)
     and a.event_id is not null
     and exists (select 1 from public.attendance o
                 where o.session_id = a.session_id and o.event_id is null);
  delete from public.attendance where id = any (p_ids) and event_id is not null;
end;
$$;

-- Deleting a meet takes back its marks the same way.
create or replace function public.events_take_back_meet_marks()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.clubs where id = old.club_id) then
    perform public.take_back_meet_marks(array(
      select id from public.attendance where event_id = old.id));
  end if;
  return old;
end;
$$;

drop trigger if exists events_take_back_meet_marks on public.events;
create trigger events_take_back_meet_marks
  before delete on public.events
  for each row execute function public.events_take_back_meet_marks();

-- Saves who is going to a meet (the whole list each time) and updates
-- their Competition marks. Call it after save_event, also when the days
-- changed. Returns how many marks were added or changed.
create or replace function public.save_meet_swimmers(p_event_id uuid, p_swimmer_ids uuid[])
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_ids uuid[];
  v_old uuid[];
  v_today date;
  v_from date;
  v_count integer := 0;
begin
  perform public.require_signed_in();
  select * into v_event from public.events where id = p_event_id;
  if v_event.id is null then
    raise exception 'That event no longer exists.';
  end if;
  if not public.is_coach(v_event.club_id) then
    raise exception 'Only coaches can pick who is going.' using errcode = '42501';
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids
    from unnest(coalesce(p_swimmer_ids, '{}')) x where x is not null;
  if v_event.kind <> 'meet' and cardinality(v_ids) > 0 then
    raise exception 'Only meets have swimmers going.';
  end if;
  if exists (
    select 1 from unnest(v_ids) x
    where not exists (select 1 from public.swimmers
                      where id = x and club_id = v_event.club_id and status <> 'left')
  ) then
    raise exception 'Pick swimmers from this club.';
  end if;

  v_today := public.club_today(v_event.club_id);
  -- The 7-day rule: older marks are left alone unless it's the head coach.
  v_from := case when public.is_head_coach(v_event.club_id) then '-infinity'::date else v_today - 7 end;

  select coalesce(array_agg(swimmer_id), '{}') into v_old
    from public.event_swimmers where event_id = v_event.id;

  -- Take back the meet's marks for swimmers taken off the list, and for
  -- days no longer part of the meet.
  perform public.take_back_meet_marks(array(
    select a.id from public.attendance a
    join public.sessions s on s.id = a.session_id
    where a.event_id = v_event.id
      and s.session_date >= v_from
      and (not (a.swimmer_id = any (v_ids))
           or s.session_date not between v_event.start_date and v_event.end_date)));

  delete from public.event_swimmers where event_id = v_event.id and not (swimmer_id = any (v_ids));
  insert into public.event_swimmers (event_id, club_id, swimmer_id, added_by)
  select v_event.id, v_event.club_id, x, auth.uid() from unnest(v_ids) x
  on conflict do nothing;

  -- Just added: fill "not taken" and replace Absent. Already on the list:
  -- only fill "not taken" (e.g. new days), so a coach's Absent stays.
  v_count := public.apply_meet_marks(v_event.id,
               array(select x from unnest(v_ids) x where not (x = any (v_old))), v_from, v_today, true)
           + public.apply_meet_marks(v_event.id,
               array(select x from unnest(v_ids) x where x = any (v_old)), v_from, v_today, false);
  return v_count;
end;
$$;

-- Run every hour by the scheduler: fills today's Competition marks for
-- meets happening today (in each club's own time zone). Never replaces a
-- mark a coach picked.
create or replace function public.apply_todays_meet_marks()
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_total integer := 0;
  v_today date;
  e record;
begin
  for e in
    select ev.id, ev.club_id, array_agg(es.swimmer_id) as swimmers
    from public.events ev
    join public.event_swimmers es on es.event_id = ev.id
    where ev.kind = 'meet'
      and ev.end_date >= current_date - 1
      and ev.start_date <= current_date + 1
    group by ev.id, ev.club_id
  loop
    v_today := public.club_today(e.club_id);
    v_total := v_total + public.apply_meet_marks(e.id, e.swimmers, v_today, v_today, false);
  end loop;
  return v_total;
end;
$$;

-- ---------- Cancelling sessions ---------------------------------------

-- A session with attendance can't be cancelled or removed, except that the
-- automatic meet marks are simply taken away first.
create or replace function public.protect_marked_sessions()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    if new.status = 'cancelled' and old.status <> 'cancelled' then
      delete from public.attendance where session_id = old.id and event_id is not null;
      if exists (select 1 from public.attendance where session_id = old.id) then
        raise exception 'The % session already has attendance. Clear its attendance first, then cancel it.',
          to_char(old.session_date, 'Dy DD Mon');
      end if;
    end if;
    return new;
  end if;
  if exists (select 1 from public.groups where id = old.group_id) then
    delete from public.attendance where session_id = old.id and event_id is not null;
    if exists (select 1 from public.attendance where session_id = old.id) then
      raise exception 'The % session already has attendance. Clear its attendance first.',
        to_char(old.session_date, 'Dy DD Mon');
    end if;
  end if;
  return old;
end;
$$;

-- ---------- The coach Today screen ------------------------------------

-- Same as before, but a session only counts as taken once a coach marks
-- it (or every swimmer on the list has a mark), not because of the
-- automatic meet marks alone.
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
         (n.swimmers + q.guests)::integer,
         (case when a.by_coach > 0 or a.marked >= n.swimmers + q.guests then a.marked else 0 end)::integer,
         case when a.by_coach > 0 then a.last_at end,
         case when a.by_coach > 0 then nullif(p.full_name, '') end
  from public.sessions s
  join public.groups g on g.id = s.group_id
  left join public.rest_days r on r.id = s.rest_day_id
  left join lateral (
    select count(*) as marked,
           count(*) filter (where x.event_id is null) as by_coach,
           max(x.marked_at) filter (where x.event_id is null) as last_at,
           (array_agg(x.marked_by order by x.marked_at desc) filter (where x.event_id is null))[1] as last_by
    from public.attendance x where x.session_id = s.id
  ) a on true
  left join lateral (
    select count(*) as swimmers from public.swimmers sw
    where sw.club_id = s.club_id
      and public.swimmer_group_on(sw.id, s.session_date) = s.group_id
      and public.expected_at_session(s.id, sw.id)
  ) n on true
  left join lateral (select count(*) as guests from public.session_guests(s.id)) q on true
  left join public.profiles p on p.id = a.last_by
  where s.club_id = p_club_id
    and s.session_date between p_from and p_to
  order by s.session_date, s.start_time, g.level desc, g.name;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.apply_meet_marks(uuid, uuid[], date, date, boolean) from public, anon, authenticated;
revoke execute on function public.apply_todays_meet_marks() from public, anon, authenticated;
revoke execute on function public.take_back_meet_marks(uuid[]) from public, anon, authenticated;
revoke execute on function public.save_meet_swimmers(uuid, uuid[]) from public, anon;
grant execute on function public.save_meet_swimmers(uuid, uuid[]) to authenticated;

-- ---------- Hourly fill-in --------------------------------------------

do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  -- Every hour, five past.
  perform cron.schedule('meet-competition-marks', '5 * * * *', 'select public.apply_todays_meet_marks()');
end
$migration$;
