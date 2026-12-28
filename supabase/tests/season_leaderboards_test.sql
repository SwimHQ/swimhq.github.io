-- Checks the season leaderboards (runs last and reuses the helpers of the
-- earlier tests). Sets up its own club L so earlier tests don't mix in.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up (as the database owner) =====
select tests.add_person(n) from unnest(array['lcoach', 'lparent', 'lswim']) n;
insert into public.clubs (name, status) values ('Leaderboard Club', 'approved');
select tests.set_v('clubL', (select id from public.clubs where name = 'Leaderboard Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubL'), tests.who('lcoach'), 'head_coach'),
  (tests.v('clubL'), tests.who('lparent'), 'parent'),
  (tests.v('clubL'), tests.who('lswim'), 'swimmer');
insert into public.groups (club_id, name, level) values
  (tests.v('clubL'), 'LGold', 3), (tests.v('clubL'), 'LAlumni', 1);
select tests.set_v('lgold', (select id from public.groups where name = 'LGold'));
select tests.set_v('lalumni', (select id from public.groups where name = 'LAlumni'));
update public.groups set left_out_of_attendance = true where id = tests.v('lalumni');

insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, user_id) values
  (tests.v('clubL'), 'Ana', 'Lee', '2012-01-01', 'female', tests.v('lgold'), null),
  (tests.v('clubL'), 'Ben', 'Lee', '2012-01-01', 'male', tests.v('lgold'), tests.who('lswim')),
  (tests.v('clubL'), 'Cy', 'Lee', '2012-01-01', 'male', tests.v('lgold'), null),
  (tests.v('clubL'), 'Dee', 'Lee', '2012-01-01', 'female', tests.v('lgold'), null),
  (tests.v('clubL'), 'Eve', 'Lee', '2012-01-01', 'female', tests.v('lalumni'), null),
  (tests.v('clubL'), 'Fin', 'Lee', '2012-01-01', 'male', tests.v('lgold'), null);
select tests.set_v('l' || n, (select id from public.swimmers where club_id = tests.v('clubL') and first_name = initcap(n)))
  from unnest(array['ana', 'ben', 'cy', 'dee', 'eve', 'fin']) n;
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubL'), tests.v('lana'), tests.who('lparent'));
update public.swimmers set status = 'left', left_on = '2025-12-01' where id = tests.v('lfin');

-- Five 2025 sessions and one 2024 session.
insert into public.sessions (club_id, group_id, session_date, start_time, end_time)
select tests.v('clubL'), tests.v('lgold'), d, '06:00', '08:00'
  from unnest(array['2025-02-01', '2025-02-02', '2025-02-03', '2025-02-04', '2025-02-05', '2024-06-01']::date[]) d;
create temp table lmarks (who text, day date, status text);
insert into lmarks values
  ('ana', '2025-02-01', 'present'), ('ana', '2025-02-02', 'present'),
  ('ana', '2025-02-03', 'competition'), ('ana', '2025-02-04', 'late'),
  ('ana', '2024-06-01', 'absent'),
  ('ben', '2025-02-01', 'present'), ('ben', '2025-02-02', 'present'),
  ('ben', '2025-02-03', 'present'), ('ben', '2025-02-04', 'present'),
  ('cy', '2025-02-01', 'present'), ('cy', '2025-02-02', 'present'),
  ('cy', '2025-02-03', 'present'), ('cy', '2025-02-04', 'excused'), ('cy', '2025-02-05', 'absent'),
  ('dee', '2025-02-01', 'present'),
  ('eve', '2025-02-01', 'present'), ('eve', '2025-02-02', 'present'),
  ('eve', '2025-02-03', 'present'), ('eve', '2025-02-04', 'present'),
  ('fin', '2025-02-01', 'present'), ('fin', '2025-02-02', 'present'),
  ('fin', '2025-02-03', 'present'), ('fin', '2025-02-04', 'present');
insert into public.attendance (club_id, session_id, swimmer_id, status, excuse_reason)
select tests.v('clubL'), s.id, tests.v('l' || m.who), m.status::public.attendance_status,
       case when m.status = 'excused' then 'school'::public.excuse_reason end
  from lmarks m
  join public.sessions s on s.club_id = tests.v('clubL') and s.session_date = m.day;

insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source) values
  (tests.v('clubL'), tests.v('lana'), 'lcm', 'free', 50, 3200, 'Old Meet', '2024-06-01', 'manual'),
  (tests.v('clubL'), tests.v('lana'), 'lcm', 'free', 50, 3100, 'Meet X', '2025-03-01', 'import'),  -- heat
  (tests.v('clubL'), tests.v('lana'), 'lcm', 'free', 50, 3050, 'Meet X', '2025-03-01', 'import'),  -- final
  (tests.v('clubL'), tests.v('lana'), 'lcm', 'free', 50, 3100, 'Meet Y', '2025-05-01', 'import'),  -- slower
  (tests.v('clubL'), tests.v('lana'), 'lcm', 'back', 100, 8000, 'Meet Y', '2025-05-01', 'import'), -- first swim
  (tests.v('clubL'), tests.v('lben'), 'lcm', 'free', 100, 6000, 'Old Meet', '2024-06-01', 'manual'),
  (tests.v('clubL'), tests.v('lben'), 'lcm', 'free', 100, 5400, 'Meet X', '2025-03-01', 'import'),
  (tests.v('clubL'), tests.v('lcy'), 'lcm', 'free', 50, 3000, 'Meet X', '2025-03-01', 'import'),
  (tests.v('clubL'), tests.v('lfin'), 'lcm', 'free', 50, 4000, 'Old Meet', '2024-06-01', 'manual'),
  (tests.v('clubL'), tests.v('lfin'), 'lcm', 'free', 50, 3000, 'Meet X', '2025-03-01', 'import');

-- The coach's upload gives the Meet X swims their seed times: Cy seeded
-- 31.00; Ana's heats seeded 32.50, and her finals line shows her heats
-- time (31.00) as its seed; Ben seeded 61.00.
select set_config('request.jwt.claim.sub', tests.who('lcoach')::text, false);
set role authenticated;
select tests.eq('the coach saves seed times read from the PDF',
  public.set_seed_times(tests.v('clubL'), '2025-03-01', null, jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('lcy'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 3000, 'seed_cs', 3100),
    jsonb_build_object('swimmer_id', tests.v('lcy'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 2999, 'seed_cs', 3100),
    jsonb_build_object('swimmer_id', tests.v('lana'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 3100, 'seed_cs', 3250),
    jsonb_build_object('swimmer_id', tests.v('lana'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 3050, 'seed_cs', 3100),
    jsonb_build_object('swimmer_id', tests.v('lben'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 100, 'time_cs', 5400, 'seed_cs', 6100))), 4);
reset role;
select set_config('request.jwt.claim.sub', tests.who('lparent')::text, false);
set role authenticated;
select tests.fails('a parent can''t save seed times',
  format('select public.set_seed_times(%L, %L, null, %L)', tests.v('clubL'), '2025-03-01', '[]'));
reset role;

-- Eve is in LAlumni, a group left out of rankings: her drop of 10 seconds
-- would be 1st.
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, seed_cs, meet_name, swim_date, source)
values (tests.v('clubL'), tests.v('leve'), 'lcm', 'free', 50, 3000, 4000, 'Meet X', '2025-03-01', 'import');

-- Places for the meet report: Cy won Division A; a row with no place is
-- skipped; a second upload doesn't change a place already saved.
select set_config('request.jwt.claim.sub', tests.who('lcoach')::text, false);
set role authenticated;
select tests.eq('the coach saves places read from the PDF',
  public.set_result_places(tests.v('clubL'), '2025-03-01', null, jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('lcy'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 3000, 'place', 1, 'division', 'a'),
    jsonb_build_object('swimmer_id', tests.v('lben'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 100, 'time_cs', 5400, 'place', null),
    jsonb_build_object('swimmer_id', tests.v('lana'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 3050, 'place', 2, 'division', 'AB'))), 2);
select tests.eq('a place already saved stays',
  public.set_result_places(tests.v('clubL'), '2025-03-01', null, jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('lcy'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 3000, 'place', 5))), 0);
reset role;
select tests.ok('place and division saved; a bad division is left empty',
  (select place = 1 and division = 'A' from public.swim_results
    where swimmer_id = tests.v('lcy') and time_cs = 3000)
  and (select place = 2 and division is null from public.swim_results
    where swimmer_id = tests.v('lana') and time_cs = 3050));
select set_config('request.jwt.claim.sub', tests.who('lcoach')::text, false);
set role authenticated;
select tests.eq('age groups fill in later; a saved place stays',
  public.set_result_places(tests.v('clubL'), '2025-03-01', null, jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('lcy'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 50, 'time_cs', 3000, 'place', 4, 'division', 'C',
                       'event_group', '  Women   11-12 '),
    jsonb_build_object('swimmer_id', tests.v('lben'), 'course', 'lcm', 'stroke', 'free',
                       'distance', 100, 'time_cs', 5400, 'place', null,
                       'event_group', 'Men 13 & Over'))), 2);
reset role;
select tests.ok('age group saved, place and division unchanged',
  (select place = 1 and division = 'A' and event_group = 'Women 11-12' from public.swim_results
    where swimmer_id = tests.v('lcy') and time_cs = 3000)
  and (select place is null and event_group = 'Men 13 & Over' from public.swim_results
    where swimmer_id = tests.v('lben') and time_cs = 5400));
select set_config('request.jwt.claim.sub', tests.who('lparent')::text, false);
set role authenticated;
select tests.fails('a parent can''t save places',
  format('select public.set_result_places(%L, %L, null, %L)', tests.v('clubL'), '2025-03-01', '[]'));
reset role;

-- ===== A parent, names showing =====
select set_config('request.jwt.claim.sub', tests.who('lparent')::text, false);
set role authenticated;
create temp table latt as select * from public.season_attendance_leaderboard(tests.v('clubL'), 2025);
create temp table limp as select * from public.season_improvement_leaderboard(tests.v('clubL'), 2025);
reset role;

select tests.ok('attendance: Ben 1st on 100%; Ana and Cy share 2nd on 75%',
  (select array_agg(swimmer_name || ':' || place || ':' || percent order by place, swimmer_name) from latt)
  = array['Ben Lee:1:100.0', 'Ana Lee:2:75.0', 'Cy Lee:2:75.0']);
select tests.ok('Late counts as not on time; Excused is left out; the 2024 Absent doesn''t count',
  exists (select 1 from latt where swimmer_name = 'Ana Lee' and on_time = 3 and counted = 4)
  and exists (select 1 from latt where swimmer_name = 'Cy Lee' and on_time = 3 and counted = 4));
select tests.eq('1 of 1 isn''t ranked; Alumni (left out) and left swimmers aren''t listed',
  (select count(*) from latt where swimmer_name in ('Dee Lee', 'Eve Lee', 'Fin Lee')), 0);
select tests.ok('group name shows',
  (select group_name from latt where swimmer_name = 'Ben Lee') = 'LGold');
select tests.ok('gender comes with each line (for the Boys / Girls switch)',
  (select array_agg(swimmer_name || ':' || gender order by swimmer_name) from latt)
  = array['Ana Lee:female', 'Ben Lee:male', 'Cy Lee:male']
  and (select array_agg(swimmer_name || ':' || gender order by swimmer_name) from limp)
  = array['Ana Lee:female', 'Ben Lee:male', 'Cy Lee:male']);

-- Points = (seed - time) in seconds / (distance / 100), for every swim.
select tests.ok('most improved: Ben 7.00 (61.00 to 54.00 in a 100), Ana 4.00 (heats 32.50 to 31.00 = 3, finals 31.00 to 30.50 = 1), Cy 2.00',
  (select array_agg(swimmer_name || ':' || place || ':' || points order by place) from limp)
  = array['Ben Lee:1:7.00', 'Ana Lee:2:4.00', 'Cy Lee:3:2.00']);
select tests.ok('Ana: 2 meets, 2 faster swims (no seed / NT and slower swims earn 0)',
  exists (select 1 from limp where swimmer_name = 'Ana Lee' and meets = 2 and improved_swims = 2));
select tests.eq('left swimmers not listed',
  (select count(*) from limp where swimmer_name = 'Fin Lee'), 0);
select tests.eq('Alumni (left out) not listed as most improved',
  (select count(*) from limp where swimmer_name = 'Eve Lee'), 0);
update public.groups set left_out_of_attendance = false where id = tests.v('lalumni');
select tests.ok('unticking the group puts her back on it straight away',
  (select swimmer_name || ':' || points
     from public.work_out_season_improvement(tests.v('clubL'), 2025, true) where place = 1)
  = 'Eve Lee:20.00');
select set_config('request.jwt.claim.sub', tests.who('lparent')::text, false);
set role authenticated;
select tests.ok('also in what the app gets',
  exists (select 1 from public.season_improvement_leaderboard(tests.v('clubL'), 2025)
           where swimmer_name = 'Eve Lee' and place = 1));
reset role;
update public.groups set left_out_of_attendance = true where id = tests.v('lalumni');
select set_config('request.jwt.claim.sub', tests.who('lparent')::text, false);
set role authenticated;
select tests.eq('and ticking it takes her off again',
  (select count(*) from public.season_improvement_leaderboard(tests.v('clubL'), 2025)
    where swimmer_name = 'Eve Lee'), 0);
reset role;
select tests.eq('another season is empty',
  (select count(*) from public.season_improvement_leaderboard(tests.v('clubL'), 2023)), 0);

-- ===== Hiding names =====
select set_config('request.jwt.claim.sub', tests.who('lparent')::text, false);
set role authenticated;
select tests.fails('a parent can''t hide names',
  format('select public.set_leaderboard_names_hidden(%L, true)', tests.v('clubL')));
select tests.fails('nobody can change the setting directly',
  format('update public.clubs set leaderboard_names_hidden = true where id = %L', tests.v('clubL')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('lcoach')::text, false);
set role authenticated;
select public.set_leaderboard_names_hidden(tests.v('clubL'), true);
select tests.eq('coaches still see the names while hidden',
  (select count(*) from public.season_attendance_leaderboard(tests.v('clubL'), 2025) where swimmer_name is not null), 3);
select tests.ok('members can read whether names are hidden',
  (select leaderboard_names_hidden from public.clubs where id = tests.v('clubL')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('lswim')::text, false);
set role authenticated;
select tests.eq('swimmers get places and scores but no names, ids or groups',
  (select count(*) from public.season_attendance_leaderboard(tests.v('clubL'), 2025)
    where swimmer_name is null and swimmer_id is null and group_name is null and percent is not null), 3);
select tests.eq('same for most improved',
  (select count(*) from public.season_improvement_leaderboard(tests.v('clubL'), 2025)
    where swimmer_name is null and swimmer_id is null), 3);
select tests.eq('gender still comes while names are hidden (Boys / Girls switch)',
  (select count(*) from public.season_improvement_leaderboard(tests.v('clubL'), 2025)
    where gender in ('male', 'female')), 3);
reset role;
select set_config('request.jwt.claim.sub', tests.who('lcoach')::text, false);
set role authenticated;
select public.set_leaderboard_names_hidden(tests.v('clubL'), false);
reset role;
select set_config('request.jwt.claim.sub', tests.who('lswim')::text, false);
set role authenticated;
select tests.eq('names come back when shown again',
  (select count(*) from public.season_attendance_leaderboard(tests.v('clubL'), 2025) where swimmer_name is not null), 3);
reset role;

-- ===== Outsiders =====
select set_config('request.jwt.claim.sub', tests.who('rparent')::text, false);
set role authenticated;
select tests.fails('another club''s parent can''t see the leaderboards',
  format('select * from public.season_attendance_leaderboard(%L, 2025)', tests.v('clubL')));
select tests.fails('or most improved',
  format('select * from public.season_improvement_leaderboard(%L, 2025)', tests.v('clubL')));
reset role;
set role anon;
select tests.fails('signed-out visitors can''t call it',
  format('select * from public.season_attendance_leaderboard(%L, 2025)', tests.v('clubL')));
reset role;
