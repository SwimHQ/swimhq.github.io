-- =====================================================================
-- SwimHQ update: saved club lists (faster with many people at once)
-- =====================================================================
-- Plain-English summary:
--   The Hall of Fame and the two season leaderboards are the same for
--   everyone in a club, but the database worked them out again for every
--   person who opened them. Now it works each list out once, saves it, and
--   works it out again only after something it depends on has changed (a
--   time, an attendance mark, a session, a swimmer or a group). So nobody
--   sees an old list. Everything is saved here in the database: nothing
--   is stored on anyone's phone or computer.
--
--   It also stops the database from choosing a slow way to look up one
--   swimmer's attendance.
--
--   Who can see what does NOT change, and the lists show exactly the same
--   as before. Nobody can open the saved copies directly: the same
--   questions ("are you in this club?") are asked first, every time.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- (If you ever run an older file again that makes team_records or one of
-- the leaderboards, run this one after it. The lists stay right either
-- way, only slower.)
-- =====================================================================

begin;

-- ----- 1. Where the saved lists live ---------------------------------

-- One row each time something behind a club's lists changes. A saved list
-- remembers which of these rows it had seen (its "stamp"); when the rows
-- are different now, the list is worked out again. Rows are only ever
-- added while people use the app, so two coaches saving at the same moment
-- never wait for each other.
create table if not exists public.club_list_changes (
  id bigint generated always as identity primary key,
  club_id uuid not null,
  kind text not null check (kind in ('times', 'attendance')),
  tx xid8 not null default pg_current_xact_id(),
  created_at timestamptz not null default now()
);
create index if not exists club_list_changes_club_idx
  on public.club_list_changes (club_id, kind) include (id, tx);

create table if not exists public.club_saved_lists (
  club_id uuid not null references public.clubs (id) on delete cascade,
  list text not null,
  stamp text not null,
  rows jsonb,
  saved_at timestamptz not null default now(),
  primary key (club_id, list)
);

-- Rules on, and no rule that lets anyone in: only the functions below.
alter table public.club_list_changes enable row level security;
alter table public.club_saved_lists enable row level security;
revoke all on public.club_list_changes from public, anon, authenticated;
revoke all on public.club_saved_lists from public, anon, authenticated;

-- ----- 2. Notice every change ----------------------------------------

-- Notes that these clubs' lists are out of date, at most once per save.
create or replace function public.note_club_list_change(p_clubs uuid[], p_kinds text[])
returns void language sql security definer set search_path = '' as $$
  insert into public.club_list_changes (club_id, kind)
  select c.club_id, k.kind
    from (select distinct x as club_id from unnest(p_clubs) x where x is not null) c
    cross join unnest(p_kinds) k(kind)
   where not exists (select 1 from public.club_list_changes o
                      where o.club_id = c.club_id and o.kind = k.kind
                        and o.tx = pg_current_xact_id())
$$;

-- The kinds of list a table matters for are given with the trigger.
create or replace function public.club_list_rows_added()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform public.note_club_list_change(
    array(select distinct n.club_id from new_rows n), tg_argv::text[]);
  return null;
end;
$$;

create or replace function public.club_list_rows_removed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform public.note_club_list_change(
    array(select distinct o.club_id from old_rows o), tg_argv::text[]);
  return null;
end;
$$;

create or replace function public.club_list_rows_changed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform public.note_club_list_change(
    array(select n.club_id from new_rows n union select o.club_id from old_rows o),
    tg_argv::text[]);
  return null;
end;
$$;

do $$
declare
  t record;
begin
  for t in
    select * from (values
      ('swim_results',    '''times'''),
      ('attendance',      '''attendance'''),
      ('sessions',        '''attendance'''),
      ('weekly_sessions', '''attendance'''),
      ('swimmers',        '''times'', ''attendance'''),
      ('groups',          '''times'', ''attendance''')
    ) x(tbl, kinds)
  loop
    execute format('drop trigger if exists saved_lists_added on public.%I', t.tbl);
    execute format('drop trigger if exists saved_lists_changed on public.%I', t.tbl);
    execute format('drop trigger if exists saved_lists_removed on public.%I', t.tbl);
    execute format('create trigger saved_lists_added after insert on public.%I
      referencing new table as new_rows for each statement
      execute function public.club_list_rows_added(%s)', t.tbl, t.kinds);
    execute format('create trigger saved_lists_changed after update on public.%I
      referencing old table as old_rows new table as new_rows for each statement
      execute function public.club_list_rows_changed(%s)', t.tbl, t.kinds);
    execute format('create trigger saved_lists_removed after delete on public.%I
      referencing old table as old_rows for each statement
      execute function public.club_list_rows_removed(%s)', t.tbl, t.kinds);
  end loop;
end
$$;

-- ----- 3. Working the lists out (same sums as before) ----------------
-- These three do not ask who you are, so the app can't call them. The
-- functions in part 5 ask first.

create or replace function public.work_out_team_records(p_club_id uuid)
returns table (course text, stroke text, distance integer, gender text, age integer,
               place integer, swimmer_id uuid, swimmer_name text, time_cs integer,
               meet_name text, swim_date date, end_date date)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  return query
  with swims as (
    select r.course::text as course, r.stroke::text as stroke, r.distance,
           s.gender::text as gender, r.swimmer_id,
           trim(s.first_name) || ' ' || trim(s.last_name) as swimmer_name,
           (extract(year from r.swim_date) - extract(year from s.birth_date))::integer as age,
           r.time_cs, r.meet_name, r.swim_date, r.end_date
      from public.swim_results r
      join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
     where r.club_id = p_club_id
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best_ever as (
    select distinct on (course, stroke, distance, swimmer_id)
           course, stroke, distance, gender, null::integer as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, time_cs, swim_date
  ),
  -- Each swimmer's best in each event at each age.
  best_at_age as (
    select distinct on (course, stroke, distance, swimmer_id, age)
           course, stroke, distance, gender, age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, age, time_cs, swim_date
  ),
  ranked as (
    select b.*,
           dense_rank() over (partition by course, stroke, distance, gender, age
                              order by time_cs)::integer as place
      from (select * from best_ever union all select * from best_at_age) b
  )
  select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name,
         time_cs, meet_name, swim_date, end_date
    from ranked
   where place <= 3
   order by course, stroke, distance, gender, age nulls first, place, swim_date, swimmer_name;
end;
$$;

create or replace function public.work_out_season_attendance(p_club_id uuid, p_year integer, p_names boolean)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               on_time numeric, counted numeric, percent numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  return query
  with marks as (
    select a.swimmer_id,
           coalesce(sum(x.worth) filter (where a.status::text in ('present', 'competition')), 0) as on_time,
           coalesce(sum(x.worth), 0) as counted,
           count(*) as marks
      from public.attendance a
      join public.sessions s on s.id = a.session_id
      left join public.weekly_sessions w on w.id = s.weekly_session_id
      cross join lateral (
        select public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra,
               case when public.is_extra_day(s.session_date, w.selected_from, w.selected_until)
                    then 0.5 else 1 end as worth
      ) x
     where a.club_id = p_club_id
       and s.session_date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)
       and a.status <> 'excused'
       -- an extra session only counts if they came on time: it's optional,
       -- so it can never lower anyone's percentage
       and (not x.is_extra or a.status::text in ('present', 'competition'))
     group by a.swimmer_id
  ),
  current_swimmers as (
    select m.*, sw.first_name, sw.last_name, sw.gender::text as gender, g.name as group_name
      from marks m
      join public.swimmers sw on sw.id = m.swimmer_id and sw.club_id = p_club_id
      left join public.groups g on g.id = sw.current_group_id
     where sw.status = 'active'
       and not coalesce(g.left_out_of_attendance, false)
       and m.counted > 0
  ),
  -- Fewest marks to be ranked: half of the middle swimmer's, at least 1.
  enough as (
    select greatest(1, floor(coalesce(
             percentile_disc(0.5) within group (order by marks), 0) / 2))::integer as min_marks
      from current_swimmers
  ),
  scored as (
    select c.*, round(c.on_time * 100.0 / c.counted, 1) as percent
      from current_swimmers c, enough e
     where c.marks >= e.min_marks
  ),
  ranked as (
    -- Same % : more on-time sessions ranks higher (more proof).
    select s.*, dense_rank() over (order by s.percent desc, s.on_time desc)::integer as place
      from scored s
  )
  select r.place,
         case when p_names then r.swimmer_id end,
         case when p_names then trim(r.first_name) || ' ' || trim(r.last_name) end,
         case when p_names then r.group_name end,
         r.gender,
         r.on_time, r.counted, r.percent
    from ranked r
   order by r.place, case when p_names then r.last_name end, case when p_names then r.first_name end,
            r.swimmer_id;
end;
$$;

create or replace function public.work_out_season_improvement(p_club_id uuid, p_year integer, p_names boolean)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               points numeric, meets integer, improved_swims integer)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  return query
  with swims as (
    -- Official times only: swim_results holds only coach-entered and
    -- uploaded times (parents' unofficial times are kept elsewhere).
    select r.swimmer_id, r.course, r.stroke, r.distance, r.time_cs, r.seed_cs,
           r.meet_name, r.swim_date
      from public.swim_results r
      join public.swimmers sw on sw.id = r.swimmer_id and sw.club_id = r.club_id
     where r.club_id = p_club_id
       and r.source in ('manual', 'import')
       and sw.status = 'active'
  ),
  season_swims as (
    select * from swims
     where swim_date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)
  ),
  totals as (
    select swimmer_id,
           coalesce(sum(event_points), 0) as points,
           count(distinct (meet_name, swim_date))::integer as meets,
           (count(*) filter (where event_points > 0))::integer as improved_swims
      from (
        -- Every swim (heats and finals each): (seed - time) in seconds /
        -- (distance / 100) = hundredths / distance. No seed or slower = 0.
        select x.*,
               round(greatest(0, coalesce(x.seed_cs - x.time_cs, 0))::numeric
                     / x.distance, 2) as event_points
          from season_swims x
      ) p
     group by swimmer_id
  ),
  ranked as (
    select t.*, sw.first_name, sw.last_name, sw.gender::text as gender, g.name as group_name,
           dense_rank() over (order by t.points desc)::integer as place
      from totals t
      join public.swimmers sw on sw.id = t.swimmer_id
      left join public.groups g on g.id = sw.current_group_id
     where t.points > 0
  )
  select r.place,
         case when p_names then r.swimmer_id end,
         case when p_names then trim(r.first_name) || ' ' || trim(r.last_name) end,
         case when p_names then r.group_name end,
         r.gender,
         r.points, r.meets, r.improved_swims
    from ranked r
   order by r.place, case when p_names then r.last_name end, case when p_names then r.first_name end,
            r.swimmer_id;
end;
$$;

-- ----- 4. Use the saved list, or make a new one ----------------------

create or replace function public.club_list_stamp(p_club_id uuid, p_kind text)
returns text language sql stable security definer set search_path = '' as $$
  select count(*) || ':' || coalesce(sum(c.id), 0)
    from public.club_list_changes c
   where c.club_id = p_club_id and c.kind = p_kind
$$;

create or replace function public.saved_club_list(
  p_club_id uuid, p_list text, p_year integer default null, p_names boolean default true)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  v_kind text := case p_list when 'attendance' then 'attendance' else 'times' end;
  v_key text := concat_ws(' ', p_list, p_year, case when not p_names then 'no names' end);
  v_this_year integer := extract(year from now())::integer;
  v_save boolean;
  v_stamp text;
  v_rows jsonb;
begin
  -- Don't save lists for odd years or clubs that aren't there, nor in the
  -- middle of a save that is still changing things.
  v_save := (p_year is null or p_year between v_this_year - 5 and v_this_year + 1)
    and exists (select 1 from public.clubs c where c.id = p_club_id)
    and not exists (select 1 from public.club_list_changes c
                     where c.club_id = p_club_id and c.kind = v_kind
                       and c.tx = pg_current_xact_id_if_assigned());

  if v_save then
    v_stamp := public.club_list_stamp(p_club_id, v_kind);
    select s.rows into v_rows from public.club_saved_lists s
     where s.club_id = p_club_id and s.list = v_key and s.stamp = v_stamp;
    if found then
      return v_rows;
    end if;

    -- When many people ask at once, one works it out and the rest wait for
    -- that answer.
    perform pg_advisory_xact_lock(hashtextextended('saved_club_list ' || p_club_id || v_key, 0));
    -- The stamp is read BEFORE the sums: a change made in between only
    -- means the list is worked out once more next time.
    v_stamp := public.club_list_stamp(p_club_id, v_kind);
    select s.rows into v_rows from public.club_saved_lists s
     where s.club_id = p_club_id and s.list = v_key and s.stamp = v_stamp;
    if found then
      return v_rows;
    end if;
  end if;

  if p_list = 'records' then
    select jsonb_agg(to_jsonb(r)) into v_rows
      from public.work_out_team_records(p_club_id) r;
  elsif p_list = 'attendance' then
    select jsonb_agg(to_jsonb(r)) into v_rows
      from public.work_out_season_attendance(p_club_id, p_year, p_names) r;
  elsif p_list = 'improvement' then
    select jsonb_agg(to_jsonb(r)) into v_rows
      from public.work_out_season_improvement(p_club_id, p_year, p_names) r;
  else
    raise exception 'Unknown list %', p_list;
  end if;

  if v_save then
    insert into public.club_saved_lists as s (club_id, list, stamp, rows)
    values (p_club_id, v_key, v_stamp, v_rows)
    on conflict (club_id, list) do update
      set stamp = excluded.stamp, rows = excluded.rows, saved_at = now();
  end if;
  return v_rows;
end;
$$;

-- Nightly tidy-up of change notes older than a day. It leaves one new
-- note behind, so a stamp can never look the same as an earlier one. It
-- also clears the saved lists, so the name of a swimmer who was deleted
-- doesn't stay in a copy nobody opened since. The next person to open a
-- list makes a new one.
create or replace function public.tidy_club_list_changes()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_count integer;
begin
  with gone as (
    delete from public.club_list_changes c
     where c.created_at < now() - interval '1 day'
    returning c.club_id, c.kind
  ), kept as (
    insert into public.club_list_changes (club_id, kind)
    select distinct g.club_id, g.kind from gone g
      join public.clubs c on c.id = g.club_id
  )
  select count(*) into v_count from gone;
  delete from public.club_saved_lists where true;
  return v_count;
end;
$$;

-- ----- 5. What the app calls: ask who you are, then give the list ----

create or replace function public.team_records(p_club_id uuid)
returns table (course text, stroke text, distance integer, gender text, age integer,
               place integer, swimmer_id uuid, swimmer_name text, time_cs integer,
               meet_name text, swim_date date, end_date date)
language plpgsql volatile security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;
  return query
  select x.* from jsonb_to_recordset(public.saved_club_list(p_club_id, 'records'))
    as x(course text, stroke text, distance integer, gender text, age integer,
         place integer, swimmer_id uuid, swimmer_name text, time_cs integer,
         meet_name text, swim_date date, end_date date);
end;
$$;

create or replace function public.season_attendance_leaderboard(p_club_id uuid, p_year integer)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               on_time numeric, counted numeric, percent numeric)
language plpgsql volatile security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its leaderboards.' using errcode = '42501';
  end if;
  return query
  select x.* from jsonb_to_recordset(public.saved_club_list(
      p_club_id, 'attendance', p_year, public.leaderboard_shows_names(p_club_id)))
    as x(place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
         on_time numeric, counted numeric, percent numeric);
end;
$$;

create or replace function public.season_improvement_leaderboard(p_club_id uuid, p_year integer)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               points numeric, meets integer, improved_swims integer)
language plpgsql volatile security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its leaderboards.' using errcode = '42501';
  end if;
  return query
  select x.* from jsonb_to_recordset(public.saved_club_list(
      p_club_id, 'improvement', p_year, public.leaderboard_shows_names(p_club_id)))
    as x(place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
         points numeric, meets integer, improved_swims integer);
end;
$$;

-- ----- 6. One swimmer's attendance -----------------------------------
-- After a few uses the database settled on a plan that reads every club's
-- sessions. This makes it look at the swimmer first, every time.
alter function public.swimmer_attendance(uuid, date, date)
  set plan_cache_mode = force_custom_plan;

-- ----- 7. Who can run what -------------------------------------------

revoke execute on function public.note_club_list_change(uuid[], text[]) from public, anon, authenticated;
revoke execute on function public.club_list_rows_added() from public, anon, authenticated;
revoke execute on function public.club_list_rows_removed() from public, anon, authenticated;
revoke execute on function public.club_list_rows_changed() from public, anon, authenticated;
revoke execute on function public.work_out_team_records(uuid) from public, anon, authenticated;
revoke execute on function public.work_out_season_attendance(uuid, integer, boolean) from public, anon, authenticated;
revoke execute on function public.work_out_season_improvement(uuid, integer, boolean) from public, anon, authenticated;
revoke execute on function public.club_list_stamp(uuid, text) from public, anon, authenticated;
revoke execute on function public.saved_club_list(uuid, text, integer, boolean) from public, anon, authenticated;
revoke execute on function public.tidy_club_list_changes() from public, anon, authenticated;
revoke execute on function public.team_records(uuid) from public, anon;
revoke execute on function public.season_attendance_leaderboard(uuid, integer) from public, anon;
revoke execute on function public.season_improvement_leaderboard(uuid, integer) from public, anon;
grant execute on function public.team_records(uuid) to authenticated;
grant execute on function public.season_attendance_leaderboard(uuid, integer) to authenticated;
grant execute on function public.season_improvement_leaderboard(uuid, integer) to authenticated;

-- Start fresh when this file is run again.
delete from public.club_saved_lists where true;

-- ----- 8. Tidy up every night (3:40 AM in Manila) --------------------
do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  perform cron.schedule('tidy-club-list-changes', '40 19 * * *', 'select public.tidy_club_list_changes()');
end
$migration$;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
-- Shows "Saved club lists are ready" when everything above is in place.
select case when (select count(*) from pg_trigger
                   where tgname in ('saved_lists_added', 'saved_lists_changed', 'saved_lists_removed')) = 18
             and has_function_privilege('authenticated', 'public.team_records(uuid)', 'execute')
             and not has_function_privilege('authenticated', 'public.saved_club_list(uuid, text, integer, boolean)', 'execute')
             and not has_function_privilege('authenticated', 'public.work_out_team_records(uuid)', 'execute')
             and not has_table_privilege('authenticated', 'public.club_saved_lists', 'select')
             and not has_table_privilege('anon', 'public.club_saved_lists', 'select')
            then 'Saved club lists are ready' else 'Something is missing - send a screenshot to Claude' end as result;
