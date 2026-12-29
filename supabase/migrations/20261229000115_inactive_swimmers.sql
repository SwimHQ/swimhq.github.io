-- =====================================================================
-- SwimHQ update: active and inactive swimmers
-- =====================================================================
-- Plain-English summary:
--   * Automatic, once the head coach or a secretary turns it on for their
--     club: a swimmer who misses 10 training days in a row (the number can
--     be changed) becomes inactive. This is checked every night.
--       - Only days when attendance was taken for their group count. Days
--         with no training, cancelled sessions and extra sessions don't.
--       - An Excused day is skipped: it doesn't count as missed, and it
--         doesn't start the count again either.
--   * The head coach or a secretary can also mark someone inactive, or
--     active again, by hand.
--   * As soon as an inactive swimmer is marked at a training or a meet
--     (Present, Late, Early-Up, Did not finish or Competition), they are
--     active again from that day. If that mark was a mistake and is
--     changed back, they are inactive again.
--   * While inactive, they are left out of the attendance totals: the
--     Attendance summary, the Saturday playday race and the organization
--     dashboard. Their own attendance keeps every mark.
--   * Monthly dues: an inactive swimmer pays nothing from the next month,
--     with the "Inactive" dues option that is already in the app. When
--     they are active again, the month they came back in is charged. If the
--     head coach or secretary changes those dates, their dates stay.
--
--   No marks are changed. Every rule is checked on the server.
-- Run this once in the Supabase SQL Editor (after dues_inactive.sql and
-- saturday_playday.sql, which you already ran). Running it again is safe.
-- It is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- ---------- 1. When each swimmer was inactive --------------------------

-- One row per break. The newest one says whether they are inactive now.
create table if not exists public.swimmer_breaks (
  id              uuid primary key default gen_random_uuid(),
  swimmer_id      uuid not null,
  club_id         uuid not null,
  -- The first training day they missed.
  missed_from     date not null,
  -- The first day they were inactive.
  inactive_on     date not null,
  -- The first day they are active again. Null = inactive now.
  active_on       date,
  automatic       boolean not null,
  ended_by_coach  boolean not null default false,
  -- The dues dates that belong to this break, and the last end date put
  -- there from here (when it is different now, a person changed it).
  dues_id         uuid references public.dues_inactive (id) on delete set null,
  dues_active_on  date,
  created_at      timestamptz not null default now(),
  created_by      uuid references auth.users (id) on delete set null,
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists swimmer_breaks_swimmer_idx on public.swimmer_breaks (swimmer_id, created_at desc);
create index if not exists swimmer_breaks_club_idx on public.swimmer_breaks (club_id);
create unique index if not exists swimmer_breaks_one_open on public.swimmer_breaks (swimmer_id) where active_on is null;

-- Clubs that turned the automatic rule on.
create table if not exists public.inactive_rules (
  club_id     uuid primary key references public.clubs (id) on delete cascade,
  days        integer not null default 10 check (days between 2 and 100),
  updated_at  timestamptz not null default now(),
  updated_by  uuid references auth.users (id) on delete set null
);

-- Coaches can see both; they only change through the functions below.
alter table public.swimmer_breaks enable row level security;
alter table public.inactive_rules enable row level security;
revoke all on public.swimmer_breaks from public, anon, authenticated;
revoke all on public.inactive_rules from public, anon, authenticated;
grant select (id, swimmer_id, club_id, missed_from, inactive_on, active_on, automatic)
  on public.swimmer_breaks to authenticated;
grant select on public.inactive_rules to authenticated;
drop policy if exists "Coaches see who is inactive" on public.swimmer_breaks;
create policy "Coaches see who is inactive" on public.swimmer_breaks
  for select to authenticated using (
    club_id in (select public.my_coach_club_ids())
    or club_id in (select public.my_view_only_club_ids())
    or (select public.is_superadmin())
  );
drop policy if exists "Coaches see the inactive rule" on public.inactive_rules;
create policy "Coaches see the inactive rule" on public.inactive_rules
  for select to authenticated using (
    club_id in (select public.my_coach_club_ids())
    or club_id in (select public.my_view_only_club_ids())
    or (select public.is_superadmin())
  );

-- Whether a day is left out of the totals. While they are inactive, that
-- includes the missed days that led to it. Once they are back, those days
-- count again and only the days they were inactive stay out.
create or replace function public.in_break(b public.swimmer_breaks, p_day date)
returns boolean language sql immutable as $$
  select case when b.active_on is null then p_day >= b.missed_from
              else p_day >= b.inactive_on and p_day < b.active_on end
$$;

-- Marks that mean the swimmer came.
create or replace function public.came_to_training(p_status public.attendance_status)
returns boolean language sql immutable as $$
  select p_status::text in ('present', 'late', 'early_up', 'dnf', 'competition')
$$;

-- ---------- 2. Becoming inactive, and active again ----------------------

-- Puts a break's dates in the monthly dues. Called when it starts or ends.
create or replace function public.break_to_dues(p_break_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  b public.swimmer_breaks;
  d public.dues_inactive;
  v_today date;
begin
  select * into b from public.swimmer_breaks where id = p_break_id;
  select * into d from public.dues_inactive where id = b.dues_id;
  if d.id is null then
    v_today := public.club_today(b.club_id);
    -- Nothing to do when they are back, or already inactive for dues.
    if b.active_on is not null
       or exists (select 1 from public.dues_inactive i
                   where i.swimmer_id = b.swimmer_id
                     and (i.active_on is null or i.active_on >= v_today)) then
      return;
    end if;
    -- From today, never earlier: months already charged stay charged.
    insert into public.dues_inactive (swimmer_id, club_id, from_date, updated_by)
    values (b.swimmer_id, b.club_id, v_today, auth.uid()) returning * into d;
    update public.swimmer_breaks set dues_id = d.id, dues_active_on = null where id = b.id;
    return;
  end if;
  if d.active_on is distinct from b.dues_active_on then
    return;  -- the head coach or secretary set their own date
  end if;
  if b.active_on <= d.from_date then
    delete from public.dues_inactive where id = d.id;
    update public.swimmer_breaks set dues_active_on = null where id = b.id;
    return;
  end if;
  -- Someone added a later break by hand: leave the dates alone.
  if b.active_on is null
     and exists (select 1 from public.dues_inactive i
                  where i.swimmer_id = b.swimmer_id and i.id <> d.id and i.from_date >= d.from_date) then
    return;
  end if;
  update public.dues_inactive set active_on = b.active_on, updated_at = now(), updated_by = auth.uid()
   where id = d.id;
  update public.swimmer_breaks set dues_active_on = b.active_on where id = b.id;
end;
$$;

-- Looks again at the newest break of these swimmers: it ends on the first
-- day they came. Does nothing when a coach ended it by hand.
create or replace function public.recheck_breaks(p_swimmer_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare
  b record;
begin
  for b in
    select x.id, x.club_id, x.swimmer_id, x.active_on, c.day
      from (select distinct on (swimmer_id) * from public.swimmer_breaks
             where swimmer_id = any (p_swimmer_ids)
             order by swimmer_id, created_at desc) x
      cross join lateral (
        select min(s.session_date) as day
          from public.attendance a
          join public.sessions s on s.id = a.session_id
         where a.swimmer_id = x.swimmer_id and public.came_to_training(a.status)
           and s.session_date between x.missed_from and public.club_today(x.club_id)
      ) c
     where not x.ended_by_coach and c.day is distinct from x.active_on
     order by x.swimmer_id
  loop
    update public.swimmer_breaks set active_on = b.day where id = b.id;
    perform public.break_to_dues(b.id);
    perform public.write_audit(b.club_id, 'swimmer_active_changed',
      jsonb_build_object('swimmer', b.swimmer_id, 'active', b.day is not null, 'automatic', true));
  end loop;
end;
$$;

create or replace function public.attendance_recheck_breaks()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_ids uuid[];
begin
  if tg_op = 'INSERT' then
    select array_agg(distinct swimmer_id) into v_ids from new_rows;
  elsif tg_op = 'DELETE' then
    select array_agg(distinct swimmer_id) into v_ids from old_rows;
  else
    select array_agg(distinct swimmer_id) into v_ids
      from (select swimmer_id from new_rows union all select swimmer_id from old_rows) x;
  end if;
  if exists (select 1 from public.swimmer_breaks where swimmer_id = any (v_ids)) then
    perform public.recheck_breaks(v_ids);
  end if;
  return null;
end;
$$;
drop trigger if exists breaks_marks_added on public.attendance;
create trigger breaks_marks_added after insert on public.attendance
  referencing new table as new_rows for each statement execute function public.attendance_recheck_breaks();
drop trigger if exists breaks_marks_changed on public.attendance;
create trigger breaks_marks_changed after update on public.attendance
  referencing old table as old_rows new table as new_rows for each statement execute function public.attendance_recheck_breaks();
drop trigger if exists breaks_marks_removed on public.attendance;
create trigger breaks_marks_removed after delete on public.attendance
  referencing old table as old_rows for each statement execute function public.attendance_recheck_breaks();

-- Active swimmers who missed p_days training days in a row or more, up to
-- today: the first day missed, and the day the count was reached.
create or replace function public.work_out_absent_swimmers(p_club_id uuid, p_days integer)
returns table (swimmer_id uuid, missed_from date, reached_on date, missed integer)
language sql stable security definer set search_path = public as $$
  with today as (
    select public.club_today(p_club_id) as d
  ), taken as (
    -- Sessions with attendance. Competition marks are put in ahead of
    -- time for meets, so they don't mean it was taken.
    select s.id, s.group_id, s.session_date
      from public.sessions s
      cross join today t
      left join public.weekly_sessions w on w.id = s.weekly_session_id
     where s.club_id = p_club_id
       and s.session_date between t.d - 366 and t.d
       and s.status <> 'cancelled'
       and not public.is_extra_day(s.session_date, w.selected_from, w.selected_until)
       and exists (select 1 from public.attendance a
                    where a.session_id = s.id and a.status::text <> 'competition')
  ), people as (
    -- The count starts after the last day they came, or on the day a coach
    -- made them active again.
    select sw.id,
           greatest(sw.joined_on - 1, t.d - 367,
             (select max(s.session_date) from public.attendance a
                join public.sessions s on s.id = a.session_id
               where a.swimmer_id = sw.id and s.session_date <= t.d
                 and public.came_to_training(a.status)),
             (select max(b.active_on) - 1 from public.swimmer_breaks b
               where b.swimmer_id = sw.id)) as since
      from public.swimmers sw
      cross join today t
     where sw.club_id = p_club_id and sw.status = 'active'
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = sw.id and b.active_on is null)
  ), days as (
    select p.id, k.session_date as day
      from people p
      join taken k on k.session_date > p.since
      left join public.attendance a on a.session_id = k.id and a.swimmer_id = p.id
     where a.status = 'absent'
        or (a.id is null and public.swimmer_group_on(p.id, k.session_date) = k.group_id)
     group by p.id, k.session_date
  ), counted as (
    select d.id, d.day, row_number() over (partition by d.id order by d.day) as n,
           min(d.day) over (partition by d.id) as first_day,
           count(*) over (partition by d.id) as total
      from days d
     where not exists (select 1 from public.attendance a
                         join public.sessions s on s.id = a.session_id
                        where a.swimmer_id = d.id and s.session_date = d.day and a.status = 'excused')
  )
  select c.id, c.first_day, c.day, c.total::integer from counted c where c.n = p_days
$$;

-- The nightly check, for one club or for every club that turned it on.
-- Returns how many swimmers became inactive.
create or replace function public.run_inactive_rule(p_club_id uuid default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  r record;
  m record;
  v_break uuid;
  v_n integer := 0;
begin
  for r in
    select i.club_id, i.days from public.inactive_rules i
      join public.clubs c on c.id = i.club_id and c.status = 'approved'
     where p_club_id is null or i.club_id = p_club_id
  loop
    for m in select * from public.work_out_absent_swimmers(r.club_id, r.days) loop
      insert into public.swimmer_breaks (swimmer_id, club_id, missed_from, inactive_on, automatic, created_by, created_at)
      values (m.swimmer_id, r.club_id, m.missed_from, m.reached_on + 1, true, auth.uid(), clock_timestamp())
      returning id into v_break;
      perform public.break_to_dues(v_break);
      perform public.write_audit(r.club_id, 'swimmer_active_changed',
        jsonb_build_object('swimmer', m.swimmer_id, 'active', false, 'automatic', true));
      v_n := v_n + 1;
    end loop;
  end loop;
  return v_n;
end;
$$;

create or replace function public.nightly_inactive_check()
returns void language plpgsql security definer set search_path = public as $$
begin
  -- Marks put in ahead of time (meets) start to count on their day.
  perform public.recheck_breaks(array(
    select distinct swimmer_id from public.swimmer_breaks where active_on is null));
  perform public.run_inactive_rule();
end;
$$;

-- ---------- 3. What the app calls ---------------------------------------

-- Turns the automatic rule on (or changes the number of days) and checks
-- right away. Null = off; those already inactive stay so until they come.
create or replace function public.set_inactive_rule(p_club_id uuid, p_days integer)
returns integer language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can change this.' using errcode = '42501';
  end if;
  if p_days is not null and p_days not between 2 and 100 then
    raise exception 'Pick a number of days from 2 to 100.';
  end if;
  perform public.write_audit(p_club_id, 'inactive_rule_changed', jsonb_build_object('days', p_days));
  if p_days is null then
    delete from public.inactive_rules where club_id = p_club_id;
    return 0;
  end if;
  insert into public.inactive_rules (club_id, days, updated_by) values (p_club_id, p_days, auth.uid())
  on conflict (club_id) do update set days = excluded.days, updated_at = now(), updated_by = excluded.updated_by;
  return public.run_inactive_rule(p_club_id);
end;
$$;

-- Who would become inactive right now, to show before turning it on.
create or replace function public.inactive_rule_preview(p_club_id uuid, p_days integer)
returns table (swimmer_id uuid, missed integer)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can change this.' using errcode = '42501';
  end if;
  return query select w.swimmer_id, w.missed from public.work_out_absent_swimmers(p_club_id, p_days) w;
end;
$$;

-- Marks one swimmer active or inactive by hand, from today.
create or replace function public.set_swimmer_active(p_swimmer_id uuid, p_active boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_today date;
  v_from date;
  v_break uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id for update;
  if v_club is null or not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can change this.' using errcode = '42501';
  end if;
  v_today := public.club_today(v_club);
  select id into v_break from public.swimmer_breaks where swimmer_id = p_swimmer_id and active_on is null;
  if p_active is null or p_active = (v_break is null) then
    return;  -- already so
  end if;
  if p_active then
    update public.swimmer_breaks set active_on = v_today, ended_by_coach = true where id = v_break;
  else
    -- From today, or from tomorrow when they already came today.
    select greatest(v_today, max(s.session_date) + 1) into v_from
      from public.attendance a join public.sessions s on s.id = a.session_id
     where a.swimmer_id = p_swimmer_id and s.session_date <= v_today and public.came_to_training(a.status);
    insert into public.swimmer_breaks (swimmer_id, club_id, missed_from, inactive_on, automatic, created_by, created_at)
    values (p_swimmer_id, v_club, v_from, v_from, false, auth.uid(), clock_timestamp()) returning id into v_break;
  end if;
  perform public.break_to_dues(v_break);
  perform public.write_audit(v_club, 'swimmer_active_changed',
    jsonb_build_object('swimmer', p_swimmer_id, 'active', p_active, 'automatic', false));
end;
$$;

-- ---------- 4. The totals leave inactive days out -----------------------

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
  competition       integer,
  is_extra          boolean   -- these are the marks at extra sessions
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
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
         (count(*) filter (where a.status::text = 'competition'))::integer,
         x.is_extra
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  left join public.weekly_sessions w on w.id = s.weekly_session_id
  cross join lateral (select public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra) x
  join public.swimmers sw on sw.id = a.swimmer_id
  left join public.groups cg on cg.id = sw.current_group_id
  where a.club_id = p_club_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or not x.is_extra)
       -- Days when they were inactive don't count.
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = a.swimmer_id and public.in_break(b, s.session_date))
  group by sw.id, g.id, cg.id, x.is_extra
  order by g.level desc, g.name, sw.last_name, sw.first_name, x.is_extra;
end;
$$;

create or replace function public.school_club_stats(p_school_id uuid, p_from date, p_to date)
returns table (
  club_id        uuid,
  club_name      text,
  club_status    text,
  swimmers       integer,  -- active swimmers today
  groups         integer,  -- groups not archived
  coaches        integer,  -- head + assistant coaches
  sessions       integer,  -- sessions held in the range (not cancelled)
  marks          integer,  -- attendance marks that count (not Excused)
  attendance_pct numeric,  -- Present/Competition = 1, Late/Early-Up/DNF = 1/2; extra sessions half
  pb_swims       integer,  -- swims in the range faster than the old best
  pb_swimmers    integer,  -- swimmers with at least one of those
  avg_drop_pct   numeric   -- average % faster on those swims
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only the school''s admins can see this.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  with clubs as (
    select c.id, c.name, c.status::text as status
      from public.clubs c where c.id in (select public.school_club_ids(p_school_id))
  ),
  marks as (
    select a.club_id,
           count(*) filter (where a.status <> 'excused') as counted,
           -- An extra session they came to adds half to both sides.
           sum(case when x.is_extra then 0.5 else 1 end) filter (where a.status <> 'excused') as out_of,
           sum(case when x.is_extra then 0.5
                    when a.status::text in ('present', 'competition') then 1.0
                    when a.status::text in ('late', 'early_up', 'dnf') then 0.5
                    else 0 end) filter (where a.status <> 'excused') as score
      from public.attendance a
      join public.sessions s on s.id = a.session_id
      join public.groups g on g.id = s.group_id
      left join public.weekly_sessions w on w.id = s.weekly_session_id
      cross join lateral (select public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra) x
     where a.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and not g.left_out_of_attendance
       and (a.status <> 'absent' or not x.is_extra)
       -- Days when they were inactive don't count.
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = a.swimmer_id and public.in_break(b, s.session_date))
     group by a.club_id
  ),
  held as (
    select s.club_id, count(*) as n
      from public.sessions s
     where s.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and s.status <> 'cancelled'
     group by s.club_id
  ),
  swims as (
    select r.club_id, r.swimmer_id, r.time_cs,
           (select min(o.time_cs) from public.swim_results o
             where o.swimmer_id = r.swimmer_id and o.course = r.course
               and o.stroke = r.stroke and o.distance = r.distance
               and o.swim_date < r.swim_date) as old_best
      from public.swim_results r
     where r.club_id in (select id from clubs)
       and r.swim_date between p_from and p_to
       and r.source <> 'transfer'  -- times copied over when a swimmer moved clubs
  ),
  pbs as (
    select club_id,
           count(*) as n,
           count(distinct swimmer_id) as people,
           avg((old_best - time_cs) * 100.0 / old_best) as drop
      from swims
     where old_best is not null and time_cs < old_best
     group by club_id
  )
  select c.id, c.name, c.status,
         (select count(*) from public.swimmers sw where sw.club_id = c.id and sw.status = 'active')::integer,
         (select count(*) from public.groups g where g.club_id = c.id and g.archived_at is null)::integer,
         (select count(*) from public.club_members m where m.club_id = c.id
            and m.role in ('head_coach', 'assistant_coach'))::integer,
         coalesce(h.n, 0)::integer,
         coalesce(m.counted, 0)::integer,
         case when coalesce(m.counted, 0) > 0 then round(m.score * 100.0 / m.out_of, 1) end,
         coalesce(p.n, 0)::integer,
         coalesce(p.people, 0)::integer,
         round(p.drop, 2)
    from clubs c
    left join marks m on m.club_id = c.id
    left join held h on h.club_id = c.id
    left join pbs p on p.club_id = c.id
   order by c.name;
end;
$$;

create or replace function public.work_out_playday(p_club_id uuid, p_team_id uuid default null)
returns table (
  team_id      uuid,
  group_ids    uuid[],
  group_names  text[],
  goal         integer,
  always_fun   boolean,
  percent      integer,  -- rounded down, so 59.9 never looks like 60. Null: nothing marked yet
  is_final     boolean,  -- the week's score won't grow any more
  is_playday   boolean,  -- the goal is reached (or always fun)
  saturday     date,
  saturday_group_ids uuid[]  -- the groups with training that Saturday
)
language sql stable security definer set search_path = public as $$
  with days as (
    select d.today, date_trunc('week', d.today)::date as monday
      from (select public.club_today(p_club_id) as today) d
  ), teams as (
    select t.id, t.goal, t.always_fun,
           array_agg(g.id order by g.level desc, g.name) as group_ids,
           array_agg(g.name order by g.level desc, g.name) as group_names
      from public.playday_teams t
      join public.playday_team_groups tg on tg.team_id = t.id
      join public.groups g on g.id = tg.group_id and g.archived_at is null
     where t.club_id = p_club_id and (p_team_id is null or t.id = p_team_id)
     group by t.id
  )
  select t.id, t.group_ids, t.group_names, t.goal, t.always_fun,
         case when m.counted > 0 then floor(m.points * 100 / m.counted)::integer end,
         d.today >= d.monday + 5 or (m.counted > 0 and not w.waiting),
         t.always_fun or (m.counted > 0 and m.points * 100 >= t.goal * m.counted),
         d.monday + 5,
         array(select distinct s.group_id from public.sessions s
                where s.group_id = any (t.group_ids) and s.session_date = d.monday + 5
                  and s.status <> 'cancelled')
    from teams t
    cross join days d
    cross join lateral (
      select coalesce(sum(case when x.is_extra then 0.5 else 1 end), 0) as counted,
             coalesce(sum(case when x.is_extra then 0.5
                               when a.status::text in ('present', 'competition') then 1
                               when a.status::text in ('late', 'early_up', 'dnf') then 0.5
                               else 0 end), 0) as points
        from public.sessions s
        join public.attendance a on a.session_id = s.id
        left join public.weekly_sessions ws on ws.id = s.weekly_session_id
        cross join lateral (
          select public.is_extra_day(s.session_date, ws.selected_from, ws.selected_until) as is_extra) x
       where s.group_id = any (t.group_ids)
         and s.session_date between d.monday and least(d.monday + 4, d.today)
         and a.status <> 'excused'
         and (a.status <> 'absent' or not x.is_extra)
         and not exists (select 1 from public.training_elsewhere e where e.swimmer_id = a.swimmer_id)
       -- Days when they were inactive don't count.
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = a.swimmer_id and public.in_break(b, s.session_date))
    ) m
    cross join lateral (
      -- Is attendance still to be taken this week? (Competition marks are
      -- put in ahead of time for meets, so they don't mean it was taken.)
      select exists (
        select 1 from public.sessions s
         where s.group_id = any (t.group_ids)
           and s.session_date between d.monday and d.monday + 4
           and s.status <> 'cancelled'
           and not exists (select 1 from public.attendance a
                            where a.session_id = s.id and a.status::text <> 'competition')
      ) as waiting
    ) w
$$;

-- ---------- 5. Who may call what ----------------------------------------

revoke execute on function public.in_break(public.swimmer_breaks, date) from public, anon, authenticated;
revoke execute on function public.came_to_training(public.attendance_status) from public, anon, authenticated;
revoke execute on function public.break_to_dues(uuid) from public, anon, authenticated;
revoke execute on function public.recheck_breaks(uuid[]) from public, anon, authenticated;
revoke execute on function public.attendance_recheck_breaks() from public, anon, authenticated;
revoke execute on function public.work_out_absent_swimmers(uuid, integer) from public, anon, authenticated;
revoke execute on function public.run_inactive_rule(uuid) from public, anon, authenticated;
revoke execute on function public.nightly_inactive_check() from public, anon, authenticated;
revoke execute on function public.set_inactive_rule(uuid, integer) from public, anon;
revoke execute on function public.inactive_rule_preview(uuid, integer) from public, anon;
revoke execute on function public.set_swimmer_active(uuid, boolean) from public, anon;
grant execute on function public.set_inactive_rule(uuid, integer) to authenticated;
grant execute on function public.inactive_rule_preview(uuid, integer) to authenticated;
grant execute on function public.set_swimmer_active(uuid, boolean) to authenticated;

-- ---------- 6. Check every night (3:20 AM in Manila) --------------------
do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  perform cron.schedule('inactive-swimmers', '20 19 * * *', 'select public.nightly_inactive_check()');
end
$migration$;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.set_swimmer_active(uuid, boolean)', 'execute')
             and has_function_privilege('authenticated', 'public.set_inactive_rule(uuid, integer)', 'execute')
             and not has_function_privilege('authenticated', 'public.run_inactive_rule(uuid)', 'execute')
             and not has_table_privilege('anon', 'public.swimmer_breaks', 'select')
             and (select count(*) from pg_trigger where tgname in
                   ('breaks_marks_added', 'breaks_marks_changed', 'breaks_marks_removed')) = 3
            then 'Active and inactive swimmers are ready'
            else 'Something is missing - send a screenshot to Claude' end as result;
