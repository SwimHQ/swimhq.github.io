-- =====================================================================
-- SwimHQ update: sessions for selected swimmers only
-- =====================================================================
-- Plain-English summary:
--   * A weekly session can be for SOME swimmers in the group, not all.
--     Example: Seniors' Tue and Thu AM sessions are only for varsity
--     swimmers. The coach ticks the swimmers when adding the session
--     (or later by tapping it), or from a swimmer's own page.
--   * Attendance only counts sessions a swimmer is expected at:
--       - the attendance list for that session shows only the ticked
--         swimmers,
--       - an "Absent" for a swimmer who wasn't ticked is not counted in
--         any attendance % (so old marks from before this update stop
--         pulling their % down too),
--       - a swimmer who wasn't ticked but came anyway still counts.
--   * Swimmers and parents only see the sessions meant for them on their
--     training list, and only they get alerts about those sessions.
--   * Who can change it: the same coaches who can change the group's
--     schedule.
--
-- Run this once in the Supabase SQL Editor (after the Notifications
-- update). Running it again is safe.
-- =====================================================================

alter table public.weekly_sessions
  add column if not exists for_selected boolean not null default false;

-- Which swimmers a "selected swimmers only" weekly session is for.
create table if not exists public.weekly_session_swimmers (
  weekly_session_id uuid not null references public.weekly_sessions (id) on delete cascade,
  swimmer_id        uuid not null references public.swimmers (id) on delete cascade,
  club_id           uuid not null references public.clubs (id) on delete cascade,
  added_by          uuid references auth.users (id) on delete set null,
  added_at          timestamptz not null default now(),
  primary key (weekly_session_id, swimmer_id)
);
create index if not exists weekly_session_swimmers_swimmer_idx
  on public.weekly_session_swimmers (swimmer_id);

alter table public.weekly_session_swimmers enable row level security;
drop policy if exists "Coaches see who sessions are for" on public.weekly_session_swimmers;
create policy "Coaches see who sessions are for" on public.weekly_session_swimmers
  for select to authenticated using (public.is_coach(club_id) or public.is_superadmin());
revoke all on public.weekly_session_swimmers from anon;
revoke insert, update, delete on public.weekly_session_swimmers from authenticated;
grant select on public.weekly_session_swimmers to authenticated;

-- ---------- Helper ----------------------------------------------------

-- Is this swimmer expected at this session? True for every normal
-- session; for a "selected swimmers only" one, only for the ticked ones.
create or replace function public.expected_at_session(p_session_id uuid, p_swimmer_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select not w.for_selected
           or exists (select 1 from public.weekly_session_swimmers x
                      where x.weekly_session_id = w.id and x.swimmer_id = p_swimmer_id)
    from public.sessions s
    join public.weekly_sessions w on w.id = s.weekly_session_id
    where s.id = p_session_id), true)
$$;

-- ---------- Choosing the swimmers -------------------------------------

-- Sets who a weekly session is for. p_swimmer_ids empty (null) = the
-- whole group again.
create or replace function public.set_weekly_session_swimmers(p_weekly_session_id uuid, p_swimmer_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare
  v_line public.weekly_sessions;
begin
  select * into v_line from public.weekly_sessions where id = p_weekly_session_id for update;
  if v_line.id is null then
    raise exception 'That weekly session no longer exists.';
  end if;
  perform public.require_schedule_editor(v_line.group_id);

  if p_swimmer_ids is null then
    update public.weekly_sessions set for_selected = false where id = v_line.id;
    delete from public.weekly_session_swimmers where weekly_session_id = v_line.id;
    return;
  end if;
  if cardinality(p_swimmer_ids) = 0 then
    raise exception 'Tick at least one swimmer, or make it for the whole group.';
  end if;
  if exists (select 1 from unnest(p_swimmer_ids) x
             where not exists (select 1 from public.swimmers s
                               where s.id = x and s.club_id = v_line.club_id)) then
    raise exception 'Pick swimmers from this club.';
  end if;

  update public.weekly_sessions set for_selected = true where id = v_line.id;
  delete from public.weekly_session_swimmers
   where weekly_session_id = v_line.id and swimmer_id <> all (p_swimmer_ids);
  insert into public.weekly_session_swimmers (weekly_session_id, swimmer_id, club_id, added_by)
  select v_line.id, x, v_line.club_id, auth.uid() from unnest(p_swimmer_ids) x
  on conflict do nothing;
end;
$$;

-- Adds a weekly session for some swimmers only, in one step, so only
-- their families hear about it.
create or replace function public.add_weekly_session_for_swimmers(
  p_group_id uuid,
  p_weekday integer,
  p_start_time time,
  p_end_time time,
  p_swimmer_ids uuid[],
  p_label text default null,
  p_venue text default null,
  p_starts_on date default null
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
begin
  if p_swimmer_ids is null or cardinality(p_swimmer_ids) = 0 then
    raise exception 'Tick at least one swimmer, or make it for the whole group.';
  end if;
  v_id := public.add_weekly_session(
    p_group_id => p_group_id, p_weekday => p_weekday,
    p_start_time => p_start_time, p_end_time => p_end_time,
    p_label => p_label, p_venue => p_venue, p_starts_on => p_starts_on);
  perform public.set_weekly_session_swimmers(v_id, p_swimmer_ids);
  return v_id;
end;
$$;

-- Adds or takes one swimmer off a "selected swimmers only" session
-- (used from the swimmer's page).
create or replace function public.set_swimmer_in_session(
  p_weekly_session_id uuid, p_swimmer_id uuid, p_included boolean
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_line public.weekly_sessions;
begin
  select * into v_line from public.weekly_sessions where id = p_weekly_session_id for update;
  if v_line.id is null then
    raise exception 'That weekly session no longer exists.';
  end if;
  perform public.require_schedule_editor(v_line.group_id);
  if not v_line.for_selected then
    raise exception 'That session is for the whole group.';
  end if;
  if not exists (select 1 from public.swimmers where id = p_swimmer_id and club_id = v_line.club_id) then
    raise exception 'Pick a swimmer from this club.';
  end if;
  if p_included then
    insert into public.weekly_session_swimmers (weekly_session_id, swimmer_id, club_id, added_by)
    values (v_line.id, p_swimmer_id, v_line.club_id, auth.uid())
    on conflict do nothing;
  else
    delete from public.weekly_session_swimmers
     where weekly_session_id = v_line.id and swimmer_id = p_swimmer_id;
  end if;
end;
$$;

-- The "selected swimmers only" sessions of a swimmer's current group,
-- and whether the swimmer is ticked. Coaches only.
create or replace function public.swimmer_extra_sessions(p_swimmer_id uuid)
returns table (
  weekly_session_id uuid,
  weekday     smallint,
  start_time  time,
  end_time    time,
  label       text,
  included    boolean,
  can_edit    boolean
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
                 where x.weekly_session_id = w.id and x.swimmer_id = p_swimmer_id),
         public.can_edit_schedule(w.group_id)
  from public.weekly_sessions w
  where w.group_id = v_swimmer.current_group_id
    and w.for_selected
    and (w.ends_on is null or w.ends_on >= public.club_today(w.club_id))
  order by w.weekday, w.start_time;
end;
$$;

-- ---------- Attendance only counts sessions a swimmer is expected at ----

-- The list for one session: every swimmer expected there that day (in the
-- group, and ticked if the session is for selected swimmers), plus anyone
-- already marked. Coaches only.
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
         or a.id is not null)
  order by s.last_name, s.first_name;
end;
$$;

-- The coach Today screen: "swimmers" now counts only those expected.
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
         n.swimmers::integer, coalesce(a.marked, 0)::integer, a.last_at, nullif(p.full_name, '')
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

-- One swimmer's marks (used for their attendance %). Absent marks on
-- sessions they weren't expected at are left out.
create or replace function public.swimmer_attendance(p_swimmer_id uuid, p_from date, p_to date)
returns table (
  session_id     uuid,
  session_date   date,
  start_time     time,
  end_time       time,
  label          text,
  group_name     text,
  status         text,
  excuse_reason  text,
  note           text
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_club uuid;
  v_coach boolean;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id;
  if v_club is null or not (public.can_see_swimmer(p_swimmer_id) or public.is_superadmin()) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  -- Teammates can see each other's records, but not each other's attendance.
  v_coach := public.is_coach(v_club) or public.is_superadmin();
  if not (v_coach or public.is_self_or_parent_of(p_swimmer_id)) then
    raise exception 'You can only see your own attendance.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select s.id, s.session_date, s.start_time, s.end_time, s.label, g.name,
         a.status::text, a.excuse_reason::text,
         case when v_coach then a.note end
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  where a.swimmer_id = p_swimmer_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or public.expected_at_session(s.id, p_swimmer_id))
  order by s.session_date desc, s.start_time desc;
end;
$$;

-- The coach attendance summary, with the same rule.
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

-- ---------- Families only see their own sessions -----------------------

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

-- Alerts about one session go only to the families expected there.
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
  loop
    perform public.notify_person(
      v_user, p_session.club_id, p_kind, p_kind || ':' || txid_current(),
      jsonb_strip_nulls(jsonb_build_object(
        'session', p_session.id, 'group', v_group, 'date', p_session.session_date::text,
        'start', p_session.start_time::text, 'venue', p_session.venue, 'why', p_why)));
  end loop;
end;
$$;

-- A new weekly line: now sent at the end of the save, so a "selected
-- swimmers only" line only alerts those swimmers' families.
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
    select coalesce(array_agg(x.swimmer_id), '{}') into v_swimmers
      from public.weekly_session_swimmers x
      join public.swimmers s on s.id = x.swimmer_id
     where x.weekly_session_id = v_line.id
       and s.current_group_id = v_line.group_id and s.status = 'active';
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

drop trigger if exists weekly_sessions_notify on public.weekly_sessions;
create constraint trigger weekly_sessions_notify
  after insert on public.weekly_sessions
  deferrable initially deferred
  for each row execute function public.notify_weekly_session();

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.expected_at_session(uuid, uuid),
  public.set_weekly_session_swimmers(uuid, uuid[]),
  public.add_weekly_session_for_swimmers(uuid, integer, time, time, uuid[], text, text, date),
  public.set_swimmer_in_session(uuid, uuid, boolean),
  public.swimmer_extra_sessions(uuid)
from public, anon;

grant execute on function
  public.expected_at_session(uuid, uuid),
  public.set_weekly_session_swimmers(uuid, uuid[]),
  public.add_weekly_session_for_swimmers(uuid, integer, time, time, uuid[], text, text, date),
  public.set_swimmer_in_session(uuid, uuid, boolean),
  public.swimmer_extra_sessions(uuid)
to authenticated;
