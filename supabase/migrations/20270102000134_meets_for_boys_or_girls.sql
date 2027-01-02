-- =====================================================================
-- SwimHQ update: meets for boys only or girls only
-- =====================================================================
-- Plain-English summary:
--   * A meet is for everyone, boys only or girls only. Coaches pick it on
--     the meet.
--   * On a boys only meet, girls can't be on "Swimmers going", don't see
--     the meet and get no alert about it (and the other way around).
--   * Meets that are not over yet and clearly say it in their name ("ALL
--     BOYS", "Girls only") are set that way now. A name with both words,
--     or without "all" or "only", changes nothing.
--   * Swimmers wrongly ticked on those meets come off by themselves. The
--     automatic Competition marks they had from that meet go too; marks a
--     coach picked stay. Nobody gets an alert about it.
--   * Meets that are over keep their list, attendance and results.
--
-- When it is done, the result shows each meet it changed and the swimmers
-- it took off. An empty result means no meet needed changing.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe: it
-- never changes a meet a coach has already picked this for.
-- =====================================================================

-- ---------- Who a meet is for -----------------------------------------

-- Empty = nobody picked yet, which counts as everyone.
alter table public.events add column if not exists meet_for text;
alter table public.events drop constraint if exists events_meet_for_check;
alter table public.events add constraint events_meet_for_check
  check (meet_for in ('everyone', 'male', 'female'));

-- 'male' for a name that clearly says boys only, 'female' for girls only,
-- empty when unclear. The app has the same rule (meetForFromName).
create or replace function public.meet_for_from_name(p_title text)
returns text language sql immutable set search_path = public as $$
  select case
    when p_title ~* '\m(mixed|co-?ed)\M' then null
    when p_title ~* '\m(all|only)[\s-]*boys\M|\mboys[\s-]*only\M'
         and p_title !~* '\m(girls?|womens?|womans?|females?|ladies)\M' then 'male'
    when p_title ~* '\m(all|only)[\s-]*girls\M|\mgirls[\s-]*only\M'
         and p_title !~* '\m(boys?|mens?|mans?|males?)\M' then 'female'
  end
$$;

create or replace function public.meet_is_for(p_meet_for text, p_gender public.swimmer_gender)
returns boolean language sql immutable set search_path = public as $$
  select coalesce(p_meet_for, 'everyone') in ('everyone', p_gender::text)
$$;

-- When a meet that isn't over becomes boys only or girls only, the others
-- come off its list, with the Competition marks it gave them.
create or replace function public.events_meet_for_changed()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_wrong uuid[];
begin
  if coalesce(new.meet_for, 'everyone') = 'everyone'
     or new.end_date < public.club_today(new.club_id) then
    return null;
  end if;
  select coalesce(array_agg(es.swimmer_id), '{}') into v_wrong
    from public.event_swimmers es
    join public.swimmers s on s.id = es.swimmer_id
   where es.event_id = new.id and not public.meet_is_for(new.meet_for, s.gender);
  if cardinality(v_wrong) > 0 then
    perform public.take_back_meet_marks(array(
      select id from public.attendance
       where event_id = new.id and swimmer_id = any (v_wrong)));
    delete from public.event_swimmers where event_id = new.id and swimmer_id = any (v_wrong);
  end if;
  return null;
end;
$$;

drop trigger if exists events_meet_for_changed on public.events;
create trigger events_meet_for_changed
  after update of meet_for on public.events
  for each row execute function public.events_meet_for_changed();

-- ---------- Saving a meet ---------------------------------------------

-- Same as before, plus p_meet_for. The older version goes first, so the
-- app's calls never find two.
drop function if exists public.save_event(uuid, uuid, text, public.event_kind, date, date, time, time,
  text, public.pool_course, text, text, uuid[], boolean, boolean);

create or replace function public.save_event(
  p_event_id        uuid,
  p_club_id         uuid,
  p_title           text,
  p_kind            public.event_kind,
  p_start_date      date,
  p_end_date        date,
  p_start_time      time default null,
  p_end_time        time default null,
  p_venue           text default null,
  p_course          public.pool_course default null,
  p_notes           text default null,
  p_link            text default null,
  p_group_ids       uuid[] default null,
  p_cancel_training boolean default false,
  p_notify          boolean default true,
  p_meet_for        text default null
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_old public.events;
  v_id uuid;
  v_groups uuid[] := coalesce(p_group_ids, '{}');
  v_old_groups uuid[];
  v_had_rest boolean := false;
  v_link text := nullif(trim(p_link), '');
  v_kind public.event_kind := coalesce(p_kind, 'meet');
  v_meet_for text;
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches can add or change events.' using errcode = '42501';
  end if;
  if nullif(trim(p_title), '') is null then
    raise exception 'Give the event a title.';
  end if;
  if p_start_date is null or p_end_date is null then
    raise exception 'Pick the first and last day.';
  end if;
  if p_end_date < p_start_date then
    raise exception 'The last day must be on or after the first day.';
  end if;
  if (p_start_time is null) <> (p_end_time is null) then
    raise exception 'Give both a start and an end time, or tick All day.';
  end if;
  if p_start_time is not null and p_end_date = p_start_date and p_end_time <= p_start_time then
    raise exception 'The end time must be after the start time.';
  end if;
  if v_link is not null and v_link !~* '^https?://' then
    v_link := 'https://' || v_link;
  end if;
  if exists (
    select 1 from unnest(v_groups) g
    where not exists (select 1 from public.groups where id = g and club_id = p_club_id and archived_at is null)
  ) then
    raise exception 'Pick groups from this club.';
  end if;

  if p_meet_for is not null and p_meet_for not in ('everyone', 'male', 'female') then
    raise exception 'A meet is for everyone, boys only or girls only.';
  end if;

  if p_event_id is null then
    v_meet_for := case when v_kind = 'meet'
                       then coalesce(p_meet_for, public.meet_for_from_name(p_title)) end;
    insert into public.events
      (club_id, title, kind, start_date, end_date, start_time, end_time, venue, course,
       notes, link, whole_club, created_by, meet_for)
    values
      (p_club_id, trim(p_title), v_kind, p_start_date, p_end_date, p_start_time, p_end_time,
       nullif(trim(p_venue), ''), case when v_kind = 'meet' then p_course end,
       nullif(trim(p_notes), ''), v_link, cardinality(v_groups) = 0, auth.uid(), v_meet_for)
    returning id into v_id;
  else
    select * into v_old from public.events where id = p_event_id for update;
    if v_old.id is null or v_old.club_id <> p_club_id then
      raise exception 'That event no longer exists.';
    end if;
    v_id := v_old.id;
    -- An older copy of the app doesn't say who the meet is for: keep what
    -- was picked, else go by the name (never for a meet that is over).
    v_meet_for := case when v_kind = 'meet'
                       then coalesce(p_meet_for, v_old.meet_for,
                                     case when p_end_date >= public.club_today(p_club_id)
                                          then public.meet_for_from_name(p_title) end) end;
    select coalesce(array_agg(group_id order by group_id), '{}') into v_old_groups
      from public.event_groups where event_id = v_id;
    v_had_rest := exists (select 1 from public.rest_days where event_id = v_id);

    -- The rest days follow the event: redo them only if the days, groups
    -- or the tick changed, so a small edit doesn't need schedule rights.
    if v_had_rest and (not coalesce(p_cancel_training, false)
                       or v_old.start_date <> p_start_date or v_old.end_date <> p_end_date
                       or v_old_groups <> (select coalesce(array_agg(distinct g order by g), '{}') from unnest(v_groups) g)) then
      perform public.remove_event_rest_days(v_id);
      v_had_rest := false;
    elsif v_had_rest then
      update public.rest_days set title = trim(p_title) where event_id = v_id;
    end if;

    update public.events set
      title = trim(p_title), kind = v_kind, start_date = p_start_date, end_date = p_end_date,
      start_time = p_start_time, end_time = p_end_time, venue = nullif(trim(p_venue), ''),
      course = case when v_kind = 'meet' then p_course end, notes = nullif(trim(p_notes), ''),
      link = v_link, whole_club = cardinality(v_groups) = 0,
      meet_for = v_meet_for,
      updated_by = auth.uid(), updated_at = now()
    where id = v_id;
    delete from public.event_groups where event_id = v_id;
  end if;

  insert into public.event_groups (event_id, club_id, group_id)
  select distinct v_id, p_club_id, g from unnest(v_groups) g;

  if coalesce(p_cancel_training, false) and not v_had_rest then
    perform public.add_rest_days(p_club_id, case when cardinality(v_groups) = 0 then null else v_groups end,
                                 p_start_date, p_end_date, 'rest_day', trim(p_title));
    -- add_rest_days doesn't return the new rest days. Everything written in
    -- this call shares the same now(), which picks them out.
    update public.rest_days set event_id = v_id
     where club_id = p_club_id and created_by = auth.uid() and created_at = now() and event_id is null;
  end if;

  if coalesce(p_notify, true) then
    insert into public.event_notifications (club_id, event_id, reason, created_by)
    values (p_club_id, v_id, case when p_event_id is null then 'new' else 'updated' end, auth.uid());
  end if;
  return v_id;
end;
$$;

-- Same as before, leaving out swimmers the meet isn't for.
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

  -- A boys only or girls only meet: the others are left off the list.
  select coalesce(array_agg(s.id), '{}') into v_ids
    from public.swimmers s
   where s.id = any (v_ids) and public.meet_is_for(v_event.meet_for, s.gender);

  v_today := public.club_today(v_event.club_id);
  -- The club's edit rule: older marks are left alone unless it's the head coach.
  v_from := case when public.is_head_coach(v_event.club_id) then '-infinity'::date else v_today - public.attendance_edit_days(v_event.club_id) end;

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

-- ---------- What families see ------------------------------------------

-- Same as before, without meets for the other gender, and with meet_for.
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
  meet_for    text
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
         e.venue, e.course::text, e.notes, e.link, e.updated_at, e.meet_for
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

-- Same as before, without alerts about meets for the other gender.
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
     and public.meet_is_for(v_event.meet_for, s.gender)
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

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.meet_for_from_name(text) from public, anon, authenticated;
revoke execute on function public.meet_is_for(text, public.swimmer_gender) from public, anon, authenticated;
revoke execute on function public.events_meet_for_changed() from public, anon, authenticated;
revoke execute on function
  public.save_event(uuid, uuid, text, public.event_kind, date, date, time, time, text,
                    public.pool_course, text, text, uuid[], boolean, boolean, text),
  public.swimmer_events(uuid, date, date)
from public, anon;
grant execute on function
  public.save_event(uuid, uuid, text, public.event_kind, date, date, time, time, text,
                    public.pool_course, text, text, uuid[], boolean, boolean, text),
  public.swimmer_events(uuid, date, date)
to authenticated;

-- Tells the app's connection about the new column and functions now.
notify pgrst, 'reload schema';

-- ---------- The meets already in the calendar -------------------------

-- Keep this last: its result is the list of what changed. (The names are
-- read as they were just before the swimmers came off.)
with changed as (
  update public.events
     set meet_for = public.meet_for_from_name(title)
   where kind = 'meet'
     and meet_for is null
     and end_date >= public.club_today(club_id)
     and public.meet_for_from_name(title) is not null
  returning id, club_id, title, start_date, meet_for
)
select c.name as club, x.title as meet, x.start_date as starts,
       case x.meet_for when 'male' then 'Boys only' else 'Girls only' end as now_for,
       coalesce((select string_agg(s.first_name || ' ' || s.last_name, ', ' order by s.last_name, s.first_name)
                   from public.event_swimmers es
                   join public.swimmers s on s.id = es.swimmer_id
                  where es.event_id = x.id and s.gender::text <> x.meet_for), 'nobody') as taken_off
  from changed x
  join public.clubs c on c.id = x.club_id
 order by x.start_date, x.title;
