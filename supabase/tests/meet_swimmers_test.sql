-- Checks "swimmers going" to a meet and their automatic Competition marks
-- (runs last and reuses the people, clubs and helpers of the earlier
-- tests). In club A: asst1 is head coach, hc1 an assistant, swim3 a
-- swimmer. hc2 runs club B.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up (as the database owner) =====
-- A Meeters group with Mia, Max and Moe, and sessions around today,
-- written directly so the tests work on any day of the week.
insert into public.groups (club_id, name, level) values (tests.v('clubA'), 'Meeters', 9);
select tests.set_v('meeters', (select id from public.groups where name = 'Meeters'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('clubA'), 'Mia', 'Go', '2012-01-10', 'female', tests.v('meeters'), tests.today() - 30),
       (tests.v('clubA'), 'Max', 'Go', '2012-02-10', 'male', tests.v('meeters'), tests.today() - 30),
       (tests.v('clubA'), 'Moe', 'Stay', '2012-03-10', 'male', tests.v('meeters'), tests.today() - 30);
select tests.set_v('mia', (select id from public.swimmers where first_name = 'Mia'));
select tests.set_v('max', (select id from public.swimmers where first_name = 'Max'));
select tests.set_v('moe', (select id from public.swimmers where first_name = 'Moe'));
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label, status) values
  (tests.v('clubA'), tests.v('meeters'), tests.today() - 2, '05:00', '06:00', 'M day1', 'scheduled'),
  (tests.v('clubA'), tests.v('meeters'), tests.today() - 1, '05:00', '06:00', 'M day2', 'scheduled'),
  (tests.v('clubA'), tests.v('meeters'), tests.today(),     '05:00', '06:00', 'M day3', 'scheduled'),
  (tests.v('clubA'), tests.v('meeters'), tests.today() + 1, '05:00', '06:00', 'M day4', 'scheduled'),
  (tests.v('clubA'), tests.v('meeters'), tests.today() + 5, '05:00', '06:00', 'M after', 'scheduled');
select tests.set_v('m1', (select id from public.sessions where label = 'M day1'));
select tests.set_v('m2', (select id from public.sessions where label = 'M day2'));
select tests.set_v('m3', (select id from public.sessions where label = 'M day3'));
select tests.set_v('m4', (select id from public.sessions where label = 'M day4'));

create function tests.mark(p_session text, p_swimmer text) returns text language sql stable as $$
  select status::text from public.attendance
  where session_id = tests.v(p_session) and swimmer_id = tests.v(p_swimmer)
$$;
grant execute on function tests.mark(text, text) to authenticated;

-- ===== An assistant ticks who is going =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
-- Day 1 was already taken: Mia Absent (she was at the meet), Max Present.
select public.save_attendance(tests.v('m1'),
  tests.marks(array['mia', 'absent', null, null, 'max', 'present', null, null, 'moe', 'absent', null, null]));
select tests.set_v('meet', public.save_event(
  null, tests.v('clubA'), 'Long weekend meet', 'meet', tests.today() - 2, tests.today() + 1,
  p_group_ids => array[tests.v('meeters')]));
select public.save_meet_swimmers(tests.v('meet'), array[tests.v('mia'), tests.v('max')]);
select tests.eq('the list is saved',
  (select count(*) from public.event_swimmers where event_id = tests.v('meet')), 2);
select tests.ok('a newly added swimmer''s Absent becomes Competition', tests.mark('m1', 'mia') = 'competition');
select tests.ok('a coach''s Present is kept', tests.mark('m1', 'max') = 'present');
select tests.ok('a swimmer not going keeps their mark', tests.mark('m1', 'moe') = 'absent');
select tests.ok('not-taken days are filled (yesterday)', tests.mark('m2', 'max') = 'competition');
select tests.ok('not-taken days are filled (today)', tests.mark('m3', 'mia') = 'competition');
select tests.ok('future days wait for the day', tests.mark('m4', 'mia') is null);
select tests.ok('swimmers not going get nothing', tests.mark('m2', 'moe') is null);
select tests.eq('automatic marks alone don''t make a session "Taken"',
  (select marked from public.club_attendance_overview(tests.v('clubA'), tests.today() - 1, tests.today() - 1)
    where session_id = tests.v('m2')), 0);
select tests.eq('a session a coach took still shows as taken',
  (select marked from public.club_attendance_overview(tests.v('clubA'), tests.today() - 2, tests.today() - 2)
    where session_id = tests.v('m1')), 3);

-- The coach takes yesterday's attendance and says Mia didn't go after all.
select public.save_attendance(tests.v('m2'),
  tests.marks(array['mia', 'absent', null, null, 'max', 'competition', null, null, 'moe', 'present', null, null]));
select tests.eq('after the coach takes it, the session is taken',
  (select marked from public.club_attendance_overview(tests.v('clubA'), tests.today() - 1, tests.today() - 1)
    where session_id = tests.v('m2')), 3);
select public.save_meet_swimmers(tests.v('meet'), array[tests.v('mia'), tests.v('max')]);
select tests.ok('saving again keeps the coach''s Absent', tests.mark('m2', 'mia') = 'absent');

-- Max is taken off the list.
select public.save_meet_swimmers(tests.v('meet'), array[tests.v('mia')]);
select tests.ok('his automatic Competition marks go', tests.mark('m3', 'max') is null);
select tests.ok('on a session already taken he goes back to Absent', tests.mark('m2', 'max') = 'absent');
select tests.ok('his Present stays', tests.mark('m1', 'max') = 'present');

-- Mistakes.
select tests.fails('swimmers must be from this club',
  format('select public.save_meet_swimmers(%L, array[%L]::uuid[])', tests.v('meet'), tests.v('clubB')));
select tests.set_v('party', public.save_event(
  null, tests.v('clubA'), 'Party', 'social', tests.today() + 3, tests.today() + 3));
select tests.fails('only meets have swimmers going',
  format('select public.save_meet_swimmers(%L, array[%L]::uuid[])', tests.v('party'), tests.v('mia')));
select tests.fails('the app can''t write marks for a meet itself',
  format('select public.apply_meet_marks(%L, array[%L]::uuid[], %L, %L, true)',
         tests.v('meet'), tests.v('moe'), tests.today(), tests.today()));
reset role;

-- ===== Families can't change or see the list =====
select set_config('request.jwt.claim.sub', tests.who('swim3')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t pick who is going',
  format('select public.save_meet_swimmers(%L, array[%L]::uuid[])', tests.v('meet'), tests.v('mia')));
select tests.eq('a swimmer can''t read the list', (select count(*) from public.event_swimmers), 0);
reset role;

-- ===== Cancelling training on a meet day =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.cancel_sessions(array[tests.v('m3')], 'Meet');
select tests.ok('a session with only automatic marks can be cancelled', tests.mark('m3', 'mia') is null);
select public.restore_session(tests.v('m3'));
reset role;
select public.apply_todays_meet_marks();
select tests.ok('the hourly fill-in marks today again', tests.mark('m3', 'mia') = 'competition');

-- ===== Moving and deleting the meet =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.save_event(tests.v('meet'), tests.v('clubA'), 'Long weekend meet', 'meet',
  tests.today() - 1, tests.today() + 1, p_group_ids => array[tests.v('meeters')], p_notify => false);
select public.save_meet_swimmers(tests.v('meet'), array[tests.v('mia')]);
select tests.ok('a day no longer in the meet goes back to Absent', tests.mark('m1', 'mia') = 'absent');
select public.delete_event(tests.v('meet'));
select tests.ok('deleting the meet takes its marks away', tests.mark('m3', 'mia') is null);
select tests.ok('marks coaches picked stay', tests.mark('m2', 'moe') = 'present' and tests.mark('m1', 'max') = 'present');
reset role;
