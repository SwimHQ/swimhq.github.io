-- =====================================================================
-- SwimHQ update: parents can enter unofficial times
-- =====================================================================
-- Plain-English summary:
--   * A parent can type in a time for their own child (for example from
--     a meet the club didn't upload). It is saved as UNOFFICIAL.
--   * Unofficial times are kept in their own list (unofficial_times), not
--     with the club's real times (swim_results). So they never count for
--     personal bests, Team Rankings, the Hall of Fame, leaderboards or
--     "new results" alerts.
--   * Who sees an unofficial time: the club's coaches, the swimmer, and
--     the swimmer's parents. Teammates and other families don't.
--   * Coaches see every parent-entered time and who typed it in. A coach
--     can "Make official" (it then moves into the real times, as if the
--     coach had typed it) or delete it. Only times uploaded or entered by
--     coaches are official.
--   * Parents can fix or delete the unofficial times of their children
--     until a coach makes them official.
--
-- Run this once in the Supabase SQL Editor. It is safe to run twice.
-- =====================================================================

create table if not exists public.unofficial_times (
  id          uuid primary key default gen_random_uuid(),
  club_id     uuid not null,
  swimmer_id  uuid not null,
  course      public.pool_course not null,
  stroke      public.swim_stroke not null,
  distance    integer not null,
  -- The time in hundredths of a second: 1:05.42 is stored as 6542.
  time_cs     integer not null check (time_cs > 0 and time_cs < 360000),
  meet_name   text not null check (length(trim(meet_name)) > 0),
  swim_date   date not null,
  -- The parent who typed it in, and their name at the time (kept even if
  -- the parent's login is later removed).
  entered_by       uuid references auth.users (id) on delete set null,
  entered_by_name  text not null default '',
  created_at  timestamptz not null default now(),
  edited_at   timestamptz,
  check (public.is_swim_event(stroke, distance, course)),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists unofficial_times_swimmer_idx on public.unofficial_times (swimmer_id, created_at);
create index if not exists unofficial_times_club_idx on public.unofficial_times (club_id, created_at);

alter table public.unofficial_times enable row level security;

-- Coaches of the club, the swimmer and the swimmer's parents.
drop policy if exists "Coaches and the family see unofficial times" on public.unofficial_times;
create policy "Coaches and the family see unofficial times" on public.unofficial_times
  for select to authenticated using (
    public.is_coach(club_id) or public.is_self_or_parent_of(swimmer_id) or public.is_superadmin()
  );

-- Reading only. Every change goes through the functions below.
revoke all on public.unofficial_times from anon;
revoke insert, update, delete on public.unofficial_times from authenticated;
grant select on public.unofficial_times to authenticated;

-- Is the signed-in person a parent of this swimmer?
create or replace function public.is_parent_of(p_swimmer_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.parent_links
                  where swimmer_id = p_swimmer_id and parent_user_id = auth.uid())
$$;

-- The same checks a coach's time goes through.
create or replace function public.check_unofficial_time(
  p_swimmer public.swimmers, p_course public.pool_course, p_stroke public.swim_stroke,
  p_distance integer, p_time_cs integer, p_meet_name text, p_swim_date date)
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if p_course is null or p_stroke is null or p_distance is null then
    raise exception 'Pick the course and the event.';
  end if;
  if not public.is_swim_event(p_stroke, p_distance, p_course) then
    raise exception 'That event isn''t swum in this course.';
  end if;
  if p_time_cs is null or p_time_cs <= 0 or p_time_cs >= 360000 then
    raise exception 'Type the time, like 1:05.42.';
  end if;
  if nullif(trim(p_meet_name), '') is null then
    raise exception 'Type the meet name.';
  end if;
  if p_swim_date is null then
    raise exception 'Pick the date of the swim.';
  end if;
  if p_swim_date > public.club_today(p_swimmer.club_id) then
    raise exception 'The date can''t be in the future.';
  end if;
  if p_swim_date < p_swimmer.birth_date then
    raise exception 'The date is before the swimmer was born.';
  end if;
end;
$$;

-- A parent adds an unofficial time (p_id empty) or fixes one. Returns
-- the time's id.
create or replace function public.save_unofficial_time(
  p_id         uuid,
  p_swimmer_id uuid,
  p_course     public.pool_course,
  p_stroke     public.swim_stroke,
  p_distance   integer,
  p_time_cs    integer,
  p_meet_name  text,
  p_swim_date  date
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_old public.unofficial_times;
  v_id uuid;
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id;
  if v_swimmer.id is null or not public.is_parent_of(p_swimmer_id) then
    raise exception 'Only a parent of this swimmer can add unofficial times.' using errcode = '42501';
  end if;
  perform public.check_unofficial_time(v_swimmer, p_course, p_stroke, p_distance, p_time_cs, p_meet_name, p_swim_date);

  if p_id is null then
    insert into public.unofficial_times
      (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date,
       entered_by, entered_by_name)
    values
      (v_swimmer.club_id, p_swimmer_id, p_course, p_stroke, p_distance, p_time_cs,
       trim(p_meet_name), p_swim_date, auth.uid(),
       coalesce((select nullif(trim(full_name), '') from public.profiles where id = auth.uid()),
                (select email from public.profiles where id = auth.uid()), 'A parent'))
    returning id into v_id;
  else
    select * into v_old from public.unofficial_times where id = p_id for update;
    if v_old.id is null or v_old.swimmer_id <> p_swimmer_id then
      raise exception 'That time no longer exists.';
    end if;
    update public.unofficial_times set
      course = p_course, stroke = p_stroke, distance = p_distance, time_cs = p_time_cs,
      meet_name = trim(p_meet_name), swim_date = p_swim_date, edited_at = now()
    where id = p_id;
    v_id := p_id;
  end if;
  return v_id;
end;
$$;

-- A parent of the swimmer, or a coach of the club, deletes one.
create or replace function public.delete_unofficial_time(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_row public.unofficial_times;
begin
  perform public.require_signed_in();
  select * into v_row from public.unofficial_times where id = p_id;
  if v_row.id is null then
    raise exception 'That time no longer exists.';
  end if;
  if not (public.is_parent_of(v_row.swimmer_id) or public.is_coach(v_row.club_id)) then
    raise exception 'Only the swimmer''s parents or a coach can delete this time.' using errcode = '42501';
  end if;
  delete from public.unofficial_times where id = p_id;
  if public.is_coach(v_row.club_id) then
    insert into public.audit_log (club_id, actor_id, action, details)
    values (v_row.club_id, auth.uid(), 'unofficial_time_deleted',
            to_jsonb(v_row) - 'club_id');
  end if;
end;
$$;

-- A coach makes a parent's time official, after checking (and maybe
-- fixing) it. It is saved like any time a coach types in, so it counts
-- for PBs, Team Rankings and the Hall of Fame, and the family gets the
-- usual "new results" alert. Returns the new official time's id.
create or replace function public.make_time_official(
  p_id         uuid,
  p_course     public.pool_course,
  p_stroke     public.swim_stroke,
  p_distance   integer,
  p_time_cs    integer,
  p_meet_name  text,
  p_swim_date  date,
  p_event_id   uuid default null
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_row public.unofficial_times;
  v_id uuid;
begin
  perform public.require_signed_in();
  select * into v_row from public.unofficial_times where id = p_id for update;
  if v_row.id is null then
    raise exception 'That time no longer exists.';
  end if;
  if not public.is_coach(v_row.club_id) then
    raise exception 'Only coaches can make a time official.' using errcode = '42501';
  end if;
  -- save_swim_result does all the checks (and the coach check again).
  v_id := public.save_swim_result(null, v_row.swimmer_id, p_course, p_stroke, p_distance,
                                  p_time_cs, p_meet_name, p_swim_date, p_event_id);
  delete from public.unofficial_times where id = p_id;
  insert into public.audit_log (club_id, actor_id, action, details)
  values (v_row.club_id, auth.uid(), 'unofficial_time_made_official',
          (to_jsonb(v_row) - 'club_id') || jsonb_build_object('result_id', v_id));
  return v_id;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function
  public.is_parent_of(uuid),
  public.check_unofficial_time(public.swimmers, public.pool_course, public.swim_stroke, integer, integer, text, date),
  public.save_unofficial_time(uuid, uuid, public.pool_course, public.swim_stroke, integer, integer, text, date),
  public.delete_unofficial_time(uuid),
  public.make_time_official(uuid, public.pool_course, public.swim_stroke, integer, integer, text, date, uuid)
from public, anon;

revoke execute on function
  public.check_unofficial_time(public.swimmers, public.pool_course, public.swim_stroke, integer, integer, text, date)
from authenticated;

grant execute on function
  public.is_parent_of(uuid),
  public.save_unofficial_time(uuid, uuid, public.pool_course, public.swim_stroke, integer, integer, text, date),
  public.delete_unofficial_time(uuid),
  public.make_time_official(uuid, public.pool_course, public.swim_stroke, integer, integer, text, date, uuid)
to authenticated;
