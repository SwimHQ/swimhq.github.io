-- =====================================================================
-- SwimBase update: coaches can edit a training session
-- =====================================================================
-- Plain-English summary:
--   * Tapping a session on a group's weekly schedule lets a coach change
--     its time, name, pool and NOTES (e.g. "Bring fins"). The change
--     applies from today to every week. Sessions in the past, sessions
--     that already have attendance, and days that were changed one by one
--     keep what they had.
--   * One day can also be edited on its own (time, name, pool, notes).
--   * Swimmers and parents see the notes on their training list.
--   * Who can edit: the same coaches who can change the group's schedule.
--
-- Run this once in the Supabase SQL Editor.
-- =====================================================================

alter table public.weekly_sessions add column notes text;
alter table public.sessions        add column notes text;

-- Same as before, but new sessions also copy the weekly line's notes.
create or replace function public.fill_sessions(p_group_id uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_today date;
  v_count integer;
begin
  select club_id into v_club from public.groups where id = p_group_id and archived_at is null;
  if v_club is null then
    return 0;
  end if;
  v_today := public.club_today(v_club);

  with candidates as (
    select w.*, d::date as on_date
    from public.weekly_sessions w
    cross join generate_series(v_today, v_today + public.schedule_horizon_days(), interval '1 day') d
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
           c.created_by
    from candidates c
    left join lateral (select public.rest_day_for(c.club_id, c.group_id, c.on_date) as id) r on true
    on conflict (weekly_session_id, session_date) do nothing
    returning 1
  )
  select count(*) into v_count from added;
  return v_count;
end;
$$;

-- Same as before, but the notes are copied too.
create or replace function public.copy_weekly_schedule(p_from_group_id uuid, p_to_group_id uuid, p_starts_on date default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_club uuid := public.require_schedule_editor(p_to_group_id);
  v_start date;
  v_count integer;
begin
  if not exists (select 1 from public.groups where id = p_from_group_id and club_id = v_club) then
    raise exception 'Pick a group from the same club.';
  end if;
  v_start := greatest(coalesce(p_starts_on, public.club_today(v_club)), public.club_today(v_club));
  insert into public.weekly_sessions
    (club_id, group_id, weekday, start_time, end_time, label, venue, notes, starts_on, created_by)
  select v_club, p_to_group_id, weekday, start_time, end_time, label, venue, notes, v_start, auth.uid()
  from public.weekly_sessions
  where group_id = p_from_group_id and (ends_on is null or ends_on >= v_start);
  get diagnostics v_count = row_count;
  perform public.fill_sessions(p_to_group_id);
  return v_count;
end;
$$;

-- Edits one line of the weekly schedule. Its sessions from today on are
-- updated too, except ones with attendance already taken, and except a
-- detail that was changed for that one day (it keeps its own value).
create function public.edit_weekly_session(
  p_weekly_session_id uuid,
  p_start_time time,
  p_end_time time,
  p_label text default null,
  p_venue text default null,
  p_notes text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_old public.weekly_sessions;
  v_label text := nullif(trim(p_label), '');
  v_venue text := nullif(trim(p_venue), '');
  v_notes text := nullif(trim(p_notes), '');
begin
  select * into v_old from public.weekly_sessions where id = p_weekly_session_id for update;
  if v_old.id is null then
    raise exception 'That weekly session no longer exists.';
  end if;
  perform public.require_schedule_editor(v_old.group_id);
  if p_end_time <= p_start_time then
    raise exception 'The end time must be after the start time.';
  end if;

  update public.weekly_sessions
     set start_time = p_start_time, end_time = p_end_time,
         label = v_label, venue = v_venue, notes = v_notes
   where id = v_old.id;

  update public.sessions s
     set start_time = case when s.start_time = v_old.start_time and s.end_time = v_old.end_time
                           then p_start_time else s.start_time end,
         end_time   = case when s.start_time = v_old.start_time and s.end_time = v_old.end_time
                           then p_end_time else s.end_time end,
         label = case when s.label is not distinct from v_old.label then v_label else s.label end,
         venue = case when s.venue is not distinct from v_old.venue then v_venue else s.venue end,
         notes = case when s.notes is not distinct from v_old.notes then v_notes else s.notes end
   where s.weekly_session_id = v_old.id
     and s.session_date >= public.club_today(v_old.club_id)
     and not exists (select 1 from public.attendance a where a.session_id = s.id);
end;
$$;

-- Edits one session on one day only. The weekly schedule stays.
create function public.edit_session(
  p_session_id uuid,
  p_start_time time,
  p_end_time time,
  p_label text default null,
  p_venue text default null,
  p_notes text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_session public.sessions;
begin
  select * into v_session from public.sessions where id = p_session_id for update;
  if v_session.id is null then
    raise exception 'That session no longer exists.';
  end if;
  perform public.require_schedule_editor(v_session.group_id);
  if p_end_time <= p_start_time then
    raise exception 'The end time must be after the start time.';
  end if;
  update public.sessions
     set start_time = p_start_time, end_time = p_end_time,
         label = nullif(trim(p_label), ''), venue = nullif(trim(p_venue), ''),
         notes = nullif(trim(p_notes), '')
   where id = p_session_id;
end;
$$;

-- A swimmer's calendar now also gives each session's notes.
drop function public.swimmer_schedule(uuid, date, date);
create function public.swimmer_schedule(p_swimmer_id uuid, p_from date, p_to date)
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
    where not exists (select 1 from with_sessions ws where ws.day = ig.day)
  )
  select * from with_sessions
  union all
  select * from rest_only
  order by 1, 5 nulls first;
end;
$$;

revoke execute on function
  public.edit_weekly_session(uuid, time, time, text, text, text),
  public.edit_session(uuid, time, time, text, text, text),
  public.swimmer_schedule(uuid, date, date)
from public, anon;

grant execute on function
  public.edit_weekly_session(uuid, time, time, text, text, text),
  public.edit_session(uuid, time, time, text, text, text),
  public.swimmer_schedule(uuid, date, date)
to authenticated;
