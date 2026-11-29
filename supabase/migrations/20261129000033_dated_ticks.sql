-- =====================================================================
-- SwimHQ update: ticks on "some swimmers" sessions start from a date
-- =====================================================================
-- Plain-English summary:
--   * When a coach ticks or unticks a swimmer for a "some swimmers only"
--     session (e.g. varsity AM), it now applies FROM A DATE. Sessions
--     before that date keep counting under who was ticked back then.
--   * The date is picked when saving. The first time a session is made
--     "some swimmers", it defaults to the day the session started (so
--     old Absents of swimmers who were never meant to come stop
--     counting). After that it defaults to today.
--   * Making a session "whole group" again also works from a date.
--   * Ticks saved by the last update keep working as before (they count
--     from the day the session started).
--
-- Run this once in the Supabase SQL Editor (after the "some swimmers"
-- update). Running it again is safe.
-- =====================================================================

-- When the "some swimmers" rule applies to a weekly session. Before
-- selected_from, and after selected_until, the whole group is expected.
alter table public.weekly_sessions add column if not exists selected_from date;
alter table public.weekly_sessions add column if not exists selected_until date;
update public.weekly_sessions set selected_from = starts_on
 where for_selected and selected_from is null;

-- Each tick now has a first day and (once unticked) a last day.
alter table public.weekly_session_swimmers add column if not exists id uuid not null default gen_random_uuid();
alter table public.weekly_session_swimmers add column if not exists starts_on date;
alter table public.weekly_session_swimmers add column if not exists ends_on date;
update public.weekly_session_swimmers x set starts_on = w.starts_on
  from public.weekly_sessions w
 where w.id = x.weekly_session_id and x.starts_on is null;
alter table public.weekly_session_swimmers alter column starts_on set not null;
alter table public.weekly_session_swimmers drop constraint if exists weekly_session_swimmers_pkey;
alter table public.weekly_session_swimmers add primary key (id);
alter table public.weekly_session_swimmers drop constraint if exists weekly_session_swimmers_dates_check;
alter table public.weekly_session_swimmers add constraint weekly_session_swimmers_dates_check
  check (ends_on is null or ends_on >= starts_on);
create index if not exists weekly_session_swimmers_line_idx
  on public.weekly_session_swimmers (weekly_session_id, swimmer_id);

-- ---------- Helpers ---------------------------------------------------

-- Is this swimmer expected at this session? True for every normal
-- session; for a "some swimmers only" one, only if ticked on that day.
create or replace function public.expected_at_session(p_session_id uuid, p_swimmer_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select w.selected_from is null
           or s.session_date < w.selected_from
           or (w.selected_until is not null and s.session_date > w.selected_until)
           or exists (select 1 from public.weekly_session_swimmers x
                      where x.weekly_session_id = w.id and x.swimmer_id = p_swimmer_id
                        and x.starts_on <= s.session_date
                        and (x.ends_on is null or x.ends_on >= s.session_date))
    from public.sessions s
    join public.weekly_sessions w on w.id = s.weekly_session_id
    where s.id = p_session_id), true)
$$;

-- From p_from on, the swimmer is ticked (p_on) or not. Earlier days stay
-- as they were.
create or replace function public.set_tick_from(
  p_line public.weekly_sessions, p_swimmer_id uuid, p_on boolean, p_from date
)
returns void language plpgsql security definer set search_path = public as $$
begin
  delete from public.weekly_session_swimmers
   where weekly_session_id = p_line.id and swimmer_id = p_swimmer_id and starts_on >= p_from;
  update public.weekly_session_swimmers set ends_on = p_from - 1
   where weekly_session_id = p_line.id and swimmer_id = p_swimmer_id
     and (ends_on is null or ends_on >= p_from);
  if p_on then
    -- Join onto a tick that ended the day before, if there is one.
    update public.weekly_session_swimmers set ends_on = null
     where weekly_session_id = p_line.id and swimmer_id = p_swimmer_id and ends_on = p_from - 1;
    if not found then
      insert into public.weekly_session_swimmers
        (weekly_session_id, swimmer_id, club_id, added_by, starts_on)
      values (p_line.id, p_swimmer_id, p_line.club_id, auth.uid(), p_from);
    end if;
  end if;
end;
$$;

-- ---------- Choosing the swimmers -------------------------------------

drop function if exists public.set_weekly_session_swimmers(uuid, uuid[]);

-- Sets who a weekly session is for, from p_from on (today if left out).
-- p_swimmer_ids empty (null) = the whole group again.
create or replace function public.set_weekly_session_swimmers(
  p_weekly_session_id uuid, p_swimmer_ids uuid[], p_from date default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_line public.weekly_sessions;
  v_from date;
  v_swimmer uuid;
begin
  select * into v_line from public.weekly_sessions where id = p_weekly_session_id for update;
  if v_line.id is null then
    raise exception 'That weekly session no longer exists.';
  end if;
  perform public.require_schedule_editor(v_line.group_id);
  v_from := coalesce(p_from, public.club_today(v_line.club_id));

  if p_swimmer_ids is null then
    if not v_line.for_selected then
      return;
    end if;
    if v_from <= v_line.selected_from then
      -- Whole group for its whole life: forget the ticks.
      update public.weekly_sessions
         set for_selected = false, selected_from = null, selected_until = null
       where id = v_line.id;
      delete from public.weekly_session_swimmers where weekly_session_id = v_line.id;
    else
      update public.weekly_sessions
         set for_selected = false, selected_until = v_from - 1
       where id = v_line.id;
      for v_swimmer in select distinct swimmer_id from public.weekly_session_swimmers
                        where weekly_session_id = v_line.id loop
        perform public.set_tick_from(v_line, v_swimmer, false, v_from);
      end loop;
    end if;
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

  if v_line.for_selected then
    update public.weekly_sessions set selected_from = least(selected_from, v_from)
     where id = v_line.id;
  else
    -- Starting (again): an earlier "some swimmers" spell is forgotten.
    if v_line.selected_until is not null and v_from <= v_line.selected_until then
      raise exception 'Pick a date after %, when it went back to the whole group.',
        to_char(v_line.selected_until, 'DD Mon YYYY');
    end if;
    delete from public.weekly_session_swimmers where weekly_session_id = v_line.id;
    update public.weekly_sessions
       set for_selected = true, selected_from = v_from, selected_until = null
     where id = v_line.id;
  end if;
  select * into v_line from public.weekly_sessions where id = v_line.id;

  for v_swimmer in
    select distinct swimmer_id from public.weekly_session_swimmers where weekly_session_id = v_line.id
    union
    select x from unnest(p_swimmer_ids) x
  loop
    perform public.set_tick_from(v_line, v_swimmer, v_swimmer = any (p_swimmer_ids), v_from);
  end loop;
end;
$$;

-- Adds a weekly session for some swimmers only, ticked from its first day.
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
  perform public.set_weekly_session_swimmers(
    v_id, p_swimmer_ids, (select starts_on from public.weekly_sessions where id = v_id));
  return v_id;
end;
$$;

drop function if exists public.set_swimmer_in_session(uuid, uuid, boolean);

-- Ticks or unticks one swimmer from p_from on (today if left out).
create or replace function public.set_swimmer_in_session(
  p_weekly_session_id uuid, p_swimmer_id uuid, p_included boolean, p_from date default null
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
  if coalesce(p_from, public.club_today(v_line.club_id)) < v_line.selected_from then
    update public.weekly_sessions set selected_from = p_from where id = v_line.id;
  end if;
  perform public.set_tick_from(v_line, p_swimmer_id, p_included,
                               coalesce(p_from, public.club_today(v_line.club_id)));
end;
$$;

-- On a swimmer's page: "included" = ticked now (or from a later date).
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
                 where x.weekly_session_id = w.id and x.swimmer_id = p_swimmer_id
                   and x.ends_on is null),
         public.can_edit_schedule(w.group_id)
  from public.weekly_sessions w
  where w.group_id = v_swimmer.current_group_id
    and w.for_selected
    and (w.ends_on is null or w.ends_on >= public.club_today(w.club_id))
  order by w.weekday, w.start_time;
end;
$$;

-- New weekly line alerts: only swimmers ticked now.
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

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.set_tick_from(public.weekly_sessions, uuid, boolean, date)
from public, anon, authenticated;

revoke execute on function
  public.set_weekly_session_swimmers(uuid, uuid[], date),
  public.set_swimmer_in_session(uuid, uuid, boolean, date)
from public, anon;

grant execute on function
  public.set_weekly_session_swimmers(uuid, uuid[], date),
  public.set_swimmer_in_session(uuid, uuid, boolean, date)
to authenticated;
