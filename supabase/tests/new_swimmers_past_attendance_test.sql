-- Checks that swimmers added to the app later can be marked on past days
-- (runs last and reuses the people, clubs and helpers of the earlier
-- tests). In club A: asst1 is head coach; par2 is a parent.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up (as the database owner) =====
-- Group "Newbies" with a session 3 days ago. Ana joined 30 days ago,
-- Ben was added today into Newbies, Cy was added today into Gold, and
-- Dee was added today into Gold then moved to Newbies (so her first
-- group is Gold).
insert into public.groups (club_id, name, level) values (tests.v('clubA'), 'Newbies', 1);
select tests.set_v('newbies', (select id from public.groups where name = 'Newbies'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('clubA'), 'Ana', 'Newb', '2013-01-10', 'female', tests.v('newbies'), tests.today() - 30),
       (tests.v('clubA'), 'Ben', 'Newb', '2013-02-10', 'male', tests.v('newbies'), tests.today()),
       (tests.v('clubA'), 'Cy', 'Newb', '2013-03-10', 'male', tests.v('gold'), tests.today()),
       (tests.v('clubA'), 'Dee', 'Newb', '2013-04-10', 'female', tests.v('gold'), tests.today());
select tests.set_v('ana', (select id from public.swimmers where first_name = 'Ana' and last_name = 'Newb'));
select tests.set_v('ben', (select id from public.swimmers where first_name = 'Ben' and last_name = 'Newb'));
select tests.set_v('cy',  (select id from public.swimmers where first_name = 'Cy' and last_name = 'Newb'));
select tests.set_v('dee', (select id from public.swimmers where first_name = 'Dee' and last_name = 'Newb'));
insert into public.group_moves (club_id, swimmer_id, from_group_id, to_group_id, direction, effective_date)
values (tests.v('clubA'), tests.v('dee'), tests.v('gold'), tests.v('newbies'), 'down', tests.today());
update public.swimmers set current_group_id = tests.v('newbies') where id = tests.v('dee');
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label)
values (tests.v('clubA'), tests.v('newbies'), tests.today() - 3, '06:00', '07:00', 'Newbies past');
select tests.set_v('np', (select id from public.sessions where label = 'Newbies past'));

-- ===== The list =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.eq('Ana and Ben are on the past list',
  (select count(*) from public.session_roster(tests.v('np'))), 2);
select tests.eq('only Ben is shown as joined later',
  (select count(*) from public.session_joined_later(tests.v('np')) j
    where j = tests.v('ben')), 1);
select tests.eq('nobody else is joined later',
  (select count(*) from public.session_joined_later(tests.v('np'))), 1);
select tests.ok('Ben starts not marked',
  (select status is null from public.session_roster(tests.v('np')) where swimmer_id = tests.v('ben')));

-- ===== Saving =====
select tests.eq('Ben can be marked on the past day',
  public.save_attendance(tests.v('np'), jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('ben'), 'status', 'present'))), 1);
select tests.fails('Cy (another group) can''t be marked',
  format('select public.save_attendance(%L, %L::jsonb)', tests.v('np'),
         jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('cy'), 'status', 'present'))));
select tests.fails('Dee (first group Gold) can''t be marked',
  format('select public.save_attendance(%L, %L::jsonb)', tests.v('np'),
         jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('dee'), 'status', 'present'))));
select tests.ok('Ben''s mark is on the list now',
  (select status = 'present' from public.session_roster(tests.v('np')) where swimmer_id = tests.v('ben')));
reset role;

-- A parent can't read or change the list.
select set_config('request.jwt.claim.sub', tests.who('par2')::text, false);
set role authenticated;
select tests.fails('a parent can''t read the list',
  format('select * from public.session_roster(%L)', tests.v('np')));
select tests.fails('a parent can''t read who joined later',
  format('select * from public.session_joined_later(%L)', tests.v('np')));
select tests.fails('a parent can''t mark',
  format('select public.save_attendance(%L, %L::jsonb)', tests.v('np'),
         jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('ben'), 'status', 'absent'))));
reset role;

-- Ben left the club: he no longer shows as joined later (his mark stays).
update public.swimmers set status = 'left' where id = tests.v('ben');
select tests.ok('a swimmer who left is not "joined later"',
  not public.joined_after_session(tests.v('np'), tests.v('ben')));
update public.swimmers set status = 'active' where id = tests.v('ben');
