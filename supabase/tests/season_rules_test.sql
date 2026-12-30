-- Checks that only the head coach can change the season start and the age
-- groups, and that the leaderboards follow the club's season straight away.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['sehead', 'seasst', 'separent', 'seoutsider']) n;
insert into public.clubs (name, status) values ('Season Club', 'approved'), ('Season Club Two', 'approved');
select tests.set_v('seclub', (select id from public.clubs where name = 'Season Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('seclub'), tests.who('sehead'), 'head_coach'),
  (tests.v('seclub'), tests.who('seasst'), 'assistant_coach'),
  (tests.v('seclub'), tests.who('separent'), 'parent'),
  ((select id from public.clubs where name = 'Season Club Two'), tests.who('seoutsider'), 'head_coach');
insert into public.groups (club_id, name, level) values (tests.v('seclub'), 'SEGold', 1);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('seclub'), 'Sea', 'Sons', '2012-01-01', 'male',
        (select id from public.groups where name = 'SEGold'), '2025-01-01');
select tests.set_v('sekid', (select id from public.swimmers where last_name = 'Sons'));
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('seclub'), tests.v('sekid'), tests.who('separent'));
-- One swim on each side of 1 August, and on the last day of July.
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, seed_cs, meet_name, swim_date, source)
select tests.v('seclub'), tests.v('sekid'), 'lcm', 'free', 100, 7000, 7000 + x.drop_cs, 'Cup ' || x.day, x.day, 'manual'
  from (values (date '2025-08-01', 100), (date '2026-07-31', 200), (date '2026-08-01', 400)) x(day, drop_cs);
-- Present in July, absent in August.
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label)
select tests.v('seclub'), (select id from public.groups where name = 'SEGold'), d, '05:00', '06:00', 'SE ' || d
  from unnest(array[date '2026-07-31', date '2026-08-01']) d;
insert into public.attendance (club_id, session_id, swimmer_id, status, marked_by)
select tests.v('seclub'), s.id, tests.v('sekid'),
       (case when s.session_date < '2026-08-01' then 'present' else 'absent' end)::public.attendance_status, tests.who('sehead')
  from public.sessions s where s.club_id = tests.v('seclub');

create function tests.se_points(p_year integer) returns numeric language sql as $$
  select coalesce(sum(points), 0) from public.season_improvement_leaderboard(tests.v('seclub'), p_year)
$$;
create function tests.se_percent(p_year integer) returns numeric language sql as $$
  select percent from public.season_attendance_leaderboard(tests.v('seclub'), p_year)
$$;
create function tests.save_season(p_month integer, p_tops text) returns text language sql as $$
  select format('select public.set_season_rules(%L, %L, %L)', tests.v('seclub'), p_month, p_tops)
$$;
grant execute on function tests.se_points(integer), tests.se_percent(integer), tests.save_season(integer, text) to authenticated;

select set_config('request.jwt.claim.sub', tests.who('separent')::text, false);
set role authenticated;
select tests.ok('without rules: the calendar year', tests.se_points(2026) = 6 and tests.se_points(2025) = 1);
select tests.ok('...also for attendance', tests.se_percent(2026) = 50);
select tests.fails('a parent can''t change the season', tests.save_season(8, '{12}'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('seasst')::text, false);
set role authenticated;
select tests.fails('nor can an assistant coach', tests.save_season(8, '{12}'));
select tests.fails('nor by writing the table', format(
  'insert into public.club_season_rules (club_id) values (%L)', tests.v('seclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('seoutsider')::text, false);
set role authenticated;
select tests.fails('nor another club''s head coach', tests.save_season(8, '{12}'));
reset role;

select set_config('request.jwt.claim.sub', tests.who('sehead')::text, false);
set role authenticated;
select tests.fails('no month 13', tests.save_season(13, '{12}'));
select tests.fails('at least one age group', tests.save_season(8, '{}'));
select tests.fails('ages go up', tests.save_season(8, '{12,10}'));
select tests.fails('no age twice', tests.save_season(8, '{12,12}'));
select tests.fails('no age 120', tests.save_season(8, '{12,120}'));
select public.set_season_rules(tests.v('seclub'), 8, '{9,12}');
select tests.ok('August to July, on the leaderboard straight away',
  tests.se_points(2025) = 3 and tests.se_points(2026) = 4);
select tests.ok('...also for attendance', tests.se_percent(2025) = 100 and tests.se_percent(2026) = 0);
select tests.fails('the app can''t ask for a club''s first day', format(
  'select public.season_start(%L, 2026)', tests.v('seclub')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('separent')::text, false);
set role authenticated;
select tests.eq('a parent reads the rules', (select count(*) from public.club_season_rules where age_tops = '{9,12}'), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('seoutsider')::text, false);
set role authenticated;
select tests.eq('someone outside the club can''t', (select count(*) from public.club_season_rules), 0);
reset role;
\echo 'All season rules tests passed.'
