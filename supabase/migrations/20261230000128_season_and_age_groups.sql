-- =====================================================================
-- SwimHQ update: each club sets its season start and its age groups
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can set:
--       1. The month the season starts in, now January. Season
--          leaderboards then count from the 1st of that month for a year.
--       2. The age groups of Team Rankings, now 10 & under, 11-12, 13-14,
--          15-17 and 18 & over.
--   * Until they do, the club keeps what it has now. Nothing changes by
--     running this, and no mark or time is ever changed by it.
--
-- Run improvement_points_rule.sql before this one. Run this once in the
-- Supabase SQL Editor. Running it again is safe. It is all or nothing: if
-- any line fails, nothing changes.
-- (If you ever run saved_club_lists.sql,
-- most_improved_leaves_out_groups.sql or improvement_points_rule.sql
-- again, run this one after it.)
-- =====================================================================

begin;

do $$
begin
  if to_regclass('public.club_improvement_rules') is null then
    raise exception 'Run the file ending in improvement_points_rule.sql first, then this one.';
  end if;
end $$;

-- ----- 1. The rules ---------------------------------------------------

-- No row = the season and age groups every club started with.
create table if not exists public.club_season_rules (
  club_id     uuid primary key references public.clubs (id) on delete cascade,
  start_month integer not null default 1 check (start_month between 1 and 12),
  -- The oldest age in each group, youngest first. Everyone older is in one
  -- more group.
  age_tops    integer[] not null default '{10,12,14,17}',
  updated_at  timestamptz not null default now(),
  updated_by  uuid references auth.users (id) on delete set null
);

alter table public.club_season_rules enable row level security;

drop policy if exists "Club members read the season rules" on public.club_season_rules;
create policy "Club members read the season rules" on public.club_season_rules
  for select to authenticated using (
    public.is_club_member(club_id) or public.is_superadmin()
    or public.is_school_viewer_of_club(club_id)
  );

-- Reading goes through the rule above; changes only through
-- set_season_rules() below.
revoke all on public.club_season_rules from public, anon, authenticated;
grant select on public.club_season_rules to authenticated;

create or replace function public.set_season_rules(
  p_club_id uuid, p_start_month integer, p_age_tops integer[])
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change the season and age groups.' using errcode = '42501';
  end if;
  if p_start_month is null or p_start_month not between 1 and 12 then
    raise exception 'Pick the month the season starts in.';
  end if;
  if coalesce(cardinality(p_age_tops), 0) not between 1 and 10
     or exists (select 1 from unnest(p_age_tops) a where a is null or a not between 4 and 99)
     or p_age_tops <> array(select distinct a from unnest(p_age_tops) a order by a) then
    raise exception 'Something is wrong with the age groups.';
  end if;

  insert into public.club_season_rules (club_id, start_month, age_tops, updated_at, updated_by)
  values (p_club_id, p_start_month, p_age_tops, now(), v_user)
  on conflict (club_id) do update
    set start_month = excluded.start_month, age_tops = excluded.age_tops,
        updated_at = now(), updated_by = v_user;

  -- The saved leaderboards of this club are out of date now.
  perform public.note_club_list_change(array[p_club_id], array['attendance', 'times']);
end;
$$;

revoke execute on function public.set_season_rules(uuid, integer, integer[]) from public, anon;
grant execute on function public.set_season_rules(uuid, integer, integer[]) to authenticated;

-- The first day of the club's season that starts in a year.
create or replace function public.season_start(p_club_id uuid, p_year integer)
returns date language sql stable security definer set search_path = public as $$
  select make_date(p_year, coalesce(
    (select r.start_month from public.club_season_rules r where r.club_id = p_club_id), 1), 1)
$$;

revoke execute on function public.season_start(uuid, integer) from public, anon, authenticated;

-- ----- 2. The leaderboards --------------------------------------------
-- Same as before, from the club's own first day. p_year is the year the
-- season starts in.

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
       and s.session_date between public.season_start(p_club_id, p_year)
                              and public.season_start(p_club_id, p_year + 1) - 1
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
declare
  v_method text;
  v_seconds jsonb;
begin
  select r.method, r.seconds into v_method, v_seconds
    from public.club_improvement_rules r where r.club_id = p_club_id;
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
     where swim_date between public.season_start(p_club_id, p_year)
                       and public.season_start(p_club_id, p_year + 1) - 1
  ),
  totals as (
    select swimmer_id,
           coalesce(sum(event_points), 0) as points,
           count(distinct (meet_name, swim_date))::integer as meets,
           (count(*) filter (where event_points > 0))::integer as improved_swims
      from (
        -- Every swim (heats and finals each). No seed or slower = 0.
        -- The app does the same sum in lib/improvement_rule.dart.
        select x.*,
               case
                 when x.seed_cs is null or x.seed_cs <= x.time_cs then 0
                 when v_method = 'percent' then
                   round((x.seed_cs - x.time_cs) * 100::numeric / x.seed_cs, 2)
                 else
                   -- hundredths dropped / hundredths needed for 1 point;
                   -- without a number of its own: 1 s for every 100 m
                   round((x.seed_cs - x.time_cs)::numeric
                         / coalesce((v_seconds->>x.distance::text)::numeric * 100, x.distance), 2)
               end as event_points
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
       -- groups left out of rankings (e.g. Alumni / Masters) aren't listed
       and not coalesce(g.left_out_of_attendance, false)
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

revoke execute on function public.work_out_season_attendance(uuid, integer, boolean) from public, anon, authenticated;
revoke execute on function public.work_out_season_improvement(uuid, integer, boolean) from public, anon, authenticated;

commit;

notify pgrst, 'reload schema';

-- ===== Check: this should say the update worked =====
select case
  when to_regprocedure('public.set_season_rules(uuid, integer, integer[])') is not null
    then 'Clubs can now set their own season start and age groups'
  else 'Something is missing. Please run the file again.'
end as result;
