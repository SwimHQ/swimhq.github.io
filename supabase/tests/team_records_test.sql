-- Checks Team Records (runs last and reuses the helpers of the earlier
-- tests). Sets up its own club R so the earlier tests' times don't mix in.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up (as the database owner) =====
select tests.add_person(n) from unnest(array['rcoach', 'rparent', 'rbea', 'rcara']) n;
insert into public.clubs (name, status) values ('Records Club', 'approved');
select tests.set_v('clubR', (select id from public.clubs where name = 'Records Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubR'), tests.who('rcoach'), 'head_coach'),
  (tests.v('clubR'), tests.who('rparent'), 'parent'),
  (tests.v('clubR'), tests.who('rbea'), 'swimmer'),
  (tests.v('clubR'), tests.who('rcara'), 'swimmer');

insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, user_id) values
  (tests.v('clubR'), 'Ana', 'Reyes', '2012-05-01', 'female', null),
  (tests.v('clubR'), 'Bea', 'Santos', '2012-11-30', 'female', tests.who('rbea')),
  (tests.v('clubR'), 'Cara', 'Lim', '2013-01-01', 'female', tests.who('rcara')),
  (tests.v('clubR'), 'Fay', 'Go', '2012-02-02', 'female', null),
  (tests.v('clubR'), 'Gia', 'Uy', '2012-03-03', 'female', null),
  (tests.v('clubR'), 'Ivy', 'Yap', '2012-04-04', 'female', null),
  (tests.v('clubR'), 'Joy', 'Sy', '2012-05-05', 'female', null),
  (tests.v('clubR'), 'Eli', 'Cruz', '2011-04-04', 'male', null);
select tests.set_v(n, (select id from public.swimmers where club_id = tests.v('clubR') and first_name = initcap(n)))
  from unnest(array['ana', 'bea', 'cara', 'fay', 'gia', 'ivy', 'joy', 'eli']) n;
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubR'), tests.v('ana'), tests.who('rparent'));
-- Cara left the club on 1 Jan 2025.
update public.swimmers set status = 'left', left_on = '2025-01-01' where id = tests.v('cara');

insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date) values
  (tests.v('clubR'), tests.v('ana'),  'lcm', 'free', 50, 3200, 'Meet A', '2024-06-01'),  -- age 12
  (tests.v('clubR'), tests.v('ana'),  'lcm', 'free', 50, 3100, 'Meet B', '2025-03-01'),  -- age 13
  (tests.v('clubR'), tests.v('bea'),  'lcm', 'free', 50, 3100, 'Meet C', '2024-12-15'),  -- age 12
  (tests.v('clubR'), tests.v('bea'),  'lcm', 'free', 50, 3300, 'Meet D', '2024-01-15'),  -- age 12, slower
  (tests.v('clubR'), tests.v('cara'), 'lcm', 'free', 50, 3150, 'Meet E', '2024-05-01'),  -- age 11
  (tests.v('clubR'), tests.v('cara'), 'lcm', 'free', 50, 2900, 'Meet F', '2025-06-01'),  -- after she left
  (tests.v('clubR'), tests.v('fay'),  'lcm', 'free', 50, 3300, 'Meet A', '2024-06-01'),  -- age 12
  (tests.v('clubR'), tests.v('gia'),  'lcm', 'free', 50, 3400, 'Meet A', '2024-06-01'),  -- age 12
  (tests.v('clubR'), tests.v('ivy'),  'lcm', 'free', 50, 3500, 'Meet A', '2024-06-01'),  -- age 12
  (tests.v('clubR'), tests.v('joy'),  'lcm', 'free', 50, 3600, 'Meet A', '2024-06-01'),  -- age 12
  (tests.v('clubR'), tests.v('eli'),  'lcm', 'free', 50, 2800, 'Meet A', '2024-06-01'),
  (tests.v('clubR'), tests.v('ana'),  'scm', 'free', 50, 3000, 'Meet G', '2024-09-01');

insert into public.relay_results (club_id, course, stroke, distance, leg_distance, gender, relay_letter, time_cs, meet_name, swim_date) values
  (tests.v('clubR'), 'lcm', 'free', 200, 50, 'female', 'A', 12000, 'Relay 1', '2024-06-01'),
  (tests.v('clubR'), 'lcm', 'free', 200, 50, 'female', 'B', 12000, 'Relay 2', '2024-07-01'),
  (tests.v('clubR'), 'lcm', 'free', 200, 50, 'female', 'A', 12500, 'Relay 3', '2024-08-01'),
  (tests.v('clubR'), 'lcm', 'free', 200, 50, 'female', 'A', 13000, 'Relay 4', '2024-09-01'),
  (tests.v('clubR'), 'lcm', 'free', 200, 50, 'female', 'A', 13500, 'Relay 5', '2024-10-01'),
  (tests.v('clubR'), 'lcm', 'free', 200, 50, 'female', 'A', 14000, 'Relay 6', '2024-11-01'),
  (tests.v('clubR'), 'lcm', 'free', 200, 50, 'female', 'A', 14500, 'Relay 7', '2024-12-01');
insert into public.relay_legs (relay_id, leg, swimmer_id, printed_name)
select r.id, l.leg, l.sid, l.printed
  from public.relay_results r,
       (values (1, tests.v('ana'), 'Reyes, Ana'), (2, null::uuid, 'Guest, Kim'),
               (3, tests.v('bea'), 'Santos, Bea'), (4, tests.v('fay'), 'Go, Fay')) l(leg, sid, printed)
 where r.meet_name = 'Relay 1';

-- ===== A parent sees the whole club's records =====
select set_config('request.jwt.claim.sub', tests.who('rparent')::text, false);
set role authenticated;
create temp table rec as select * from public.team_records(tests.v('clubR'));
create temp table rel as select * from public.team_relay_records(tests.v('clubR'));
create temp table cat as select * from public.team_relay_category_records(tests.v('clubR'));
reset role;

select tests.eq('all-time girls 50 Free LCM: ties share a place: 1, 1, 2, 3, 4, 5 (Joy is 6th, left out)',
  (select count(*) from rec where course = 'lcm' and gender = 'female' and age is null), 6);
select tests.ok('Ana and Bea share 1st on 31.00',
  (select array_agg(swimmer_name order by swimmer_name) from rec
    where course = 'lcm' and gender = 'female' and age is null and place = 1) = array['Ana Reyes', 'Bea Santos']);
select tests.ok('the next place after a tie is 2 (not 3)',
  (select swimmer_name from rec where course = 'lcm' and gender = 'female' and age is null and place = 2) = 'Cara Lim');
select tests.eq('a time after leaving the club does not count',
  (select count(*) from rec where time_cs = 2900), 0);
select tests.eq('each swimmer is listed once with their best',
  (select count(*) from rec where swimmer_name = 'Bea Santos' and age is null), 1);
select tests.ok('age 12 list: Bea, Ana, Fay, Gia, Ivy (Joy is 6th, left out)',
  (select array_agg(swimmer_name order by place) from rec
    where course = 'lcm' and gender = 'female' and age = 12) = array['Bea Santos', 'Ana Reyes', 'Fay Go', 'Gia Uy', 'Ivy Yap']);
select tests.ok('Ana''s 2025 swim counts at age 13 (age on Dec 31)',
  (select time_cs from rec where gender = 'female' and age = 13 and course = 'lcm') = 3100);
select tests.ok('Bea born 30 Nov 2012 is 12 for her Dec 2024 swim',
  exists (select 1 from rec where swimmer_name = 'Bea Santos' and age = 12 and time_cs = 3100));
select tests.ok('Cara''s 2024 swim is at age 11',
  exists (select 1 from rec where swimmer_name = 'Cara Lim' and age = 11 and time_cs = 3150));
select tests.ok('boys are listed separately',
  (select array_agg(swimmer_name) from rec where gender = 'male' and age is null) = array['Eli Cruz']);
select tests.ok('SCM records are separate',
  (select array_agg(swimmer_name) from rec where course = 'scm' and age is null) = array['Ana Reyes']);
select tests.ok('the meet and date come with each record',
  exists (select 1 from rec where swimmer_name = 'Ana Reyes' and age is null and course = 'lcm'
           and meet_name = 'Meet B' and swim_date = '2025-03-01'));

select tests.ok('relays: 1, 1, 2, 3, 4, 5 (the 6th fastest time is left out)',
  (select array_agg(place order by place, swim_date) from rel) = array[1, 1, 2, 3, 4, 5]);
select tests.ok('13 & Over relays show 5 places too',
  (select array_agg(place order by place, swim_date) from cat where category = '13O') = array[1, 1, 2, 3, 4, 5]);
select tests.ok('relay swimmers in order, app names first, printed names for guests',
  (select swimmers from rel where meet_name = 'Relay 1') = array['Ana Reyes', 'Guest, Kim', 'Bea Santos', 'Fay Go']);
select tests.ok('a relay with no swimmers listed has an empty list',
  (select swimmers from rel where meet_name = 'Relay 2') = '{}');

-- ===== Who can open Team Records =====
select set_config('request.jwt.claim.sub', tests.who('rbea')::text, false);
set role authenticated;
select tests.ok('a swimmer sees Team Records', (select count(*) from public.team_records(tests.v('clubR'))) > 0);
reset role;

select set_config('request.jwt.claim.sub', tests.who('rcoach')::text, false);
set role authenticated;
select tests.ok('the coach sees Team Records', (select count(*) from public.team_relay_records(tests.v('clubR'))) > 0);
reset role;

select set_config('request.jwt.claim.sub', tests.who('rcara')::text, false);
set role authenticated;
select tests.fails('a swimmer who left can''t see Team Records',
  format('select * from public.team_records(%L)', tests.v('clubR')));
select tests.fails('a swimmer who left can''t see relay records',
  format('select * from public.team_relay_records(%L)', tests.v('clubR')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t see them',
  format('select * from public.team_records(%L)', tests.v('clubR')));
reset role;

-- ===== A coach fixes a relay the PDF named wrongly =====
select tests.set_v('relay3', (select id from public.relay_results where meet_name = 'Relay 3'));
select set_config('request.jwt.claim.sub', tests.who('rbea')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t change a relay',
  format('select public.update_relay_type(%L, ''medley'', ''mixed'')', tests.v('relay3')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t change a relay',
  format('select public.update_relay_type(%L, ''medley'', ''mixed'')', tests.v('relay3')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('rcoach')::text, false);
set role authenticated;
select tests.fails('only real relay strokes are allowed',
  format('select public.update_relay_type(%L, ''im'', ''mixed'')', tests.v('relay3')));
select tests.fails('only Female, Male or Mixed are allowed',
  format('select public.update_relay_type(%L, ''medley'', ''x'')', tests.v('relay3')));
select public.update_relay_type(tests.v('relay3'), 'medley', 'mixed');
select tests.ok('the relay moves to Mixed Medley in Team Records',
  exists (select 1 from public.team_relay_records(tests.v('clubR'))
           where relay_id = tests.v('relay3') and stroke = 'medley' and gender = 'mixed' and place = 1));
select tests.ok('the other free relays move up',
  (select array_agg(place order by place, swim_date) from public.team_relay_records(tests.v('clubR'))
    where stroke = 'free' and gender = 'female') = array[1, 1, 2, 3, 4, 5]);
reset role;
select tests.ok('the change is in the club''s log',
  exists (select 1 from public.audit_log where club_id = tests.v('clubR') and action = 'relay_changed'));

\echo 'All Team Records tests passed.'
