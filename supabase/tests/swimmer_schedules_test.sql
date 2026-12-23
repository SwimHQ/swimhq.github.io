-- Checks "selected swimmers only" sessions (runs last and reuses the
-- people, clubs and helpers of the earlier tests). asst1 is head coach of
-- club A.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up: a Seniors group with Vic (varsity, own login), Nia
-- (not varsity, parent nparent) and Ola (not varsity). =====
select tests.add_person(n) from unnest(array['vic', 'nparent']) n;
insert into public.groups (club_id, name, level) values (tests.v('clubA'), 'Seniors', 8);
select tests.set_v('seniors', (select id from public.groups where name = 'Seniors'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('clubA'), 'Vic', 'Varsity', '2008-01-10', 'male', tests.v('seniors'), tests.today() - 60),
       (tests.v('clubA'), 'Nia', 'Notvar', '2009-03-11', 'female', tests.v('seniors'), tests.today() - 60),
       (tests.v('clubA'), 'Ola', 'Notvar', '2009-04-11', 'female', tests.v('seniors'), tests.today() - 60);
select tests.set_v('vic', (select id from public.swimmers where first_name = 'Vic'));
select tests.set_v('nia', (select id from public.swimmers where first_name = 'Nia'));
select tests.set_v('ola', (select id from public.swimmers where first_name = 'Ola'));
update public.swimmers set user_id = tests.who('vic') where id = tests.v('vic');
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubA'), tests.who('vic'), 'swimmer'),
  (tests.v('clubA'), tests.who('nparent'), 'parent');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubA'), tests.v('nia'), tests.who('nparent'));

-- ===== The head coach adds a varsity-only AM session for Vic =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.set_v('am', public.add_weekly_session_for_swimmers(
  tests.v('seniors'), extract(isodow from tests.today() + 1)::integer, '06:00', '07:00',
  array[tests.v('vic')], 'AM'));
select tests.set_v('pm', public.add_weekly_session(
  tests.v('seniors'), extract(isodow from tests.today() + 1)::integer, '16:00', '18:00', null, null));
-- Ticks count from the line's first day (today); move Vic's back a month
-- so the past sessions below are covered.
select public.set_weekly_session_swimmers(tests.v('am'), array[tests.v('vic')], tests.today() - 30);
select tests.fails('needs at least one swimmer',
  format('select public.set_weekly_session_swimmers(%L, array[]::uuid[])', tests.v('am')));
reset role;
select tests.ok('the line is for selected swimmers',
  (select for_selected from public.weekly_sessions where id = tests.v('am')));
select tests.eq('only Vic''s login hears about the AM line',
  (select count(*) from public.notifications where kind = 'session_added' and data -> 'items' @> jsonb_build_array(jsonb_build_object('line', tests.v('am')))), 1);
select tests.eq('everyone hears about the PM line',
  (select count(*) from public.notifications where kind = 'session_added' and data -> 'items' @> jsonb_build_array(jsonb_build_object('line', tests.v('pm')))), 2);

-- A parent can't change it.
select set_config('request.jwt.claim.sub', tests.who('nparent')::text, false);
set role authenticated;
select tests.fails('a parent cannot pick swimmers',
  format('select public.set_weekly_session_swimmers(%L, array[%L]::uuid[])', tests.v('am'), tests.v('nia')));
reset role;

-- Past sessions of both lines, written directly so marks can be taken.
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label, weekly_session_id) values
  (tests.v('clubA'), tests.v('seniors'), tests.today() - 1, '06:00', '07:00', 'AM past', tests.v('am')),
  (tests.v('clubA'), tests.v('seniors'), tests.today() - 1, '16:00', '18:00', 'PM past', tests.v('pm'));
select tests.set_v('am_past', (select id from public.sessions where label = 'AM past'));
select tests.set_v('pm_past', (select id from public.sessions where label = 'PM past'));

-- ===== Attendance =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.eq('AM roster lists only Vic',
  (select count(*) from public.session_roster(tests.v('am_past'))), 1);
select tests.eq('PM roster lists everyone',
  (select count(*) from public.session_roster(tests.v('pm_past'))), 3);
select tests.eq('Today screen counts 1 swimmer for AM',
  (select swimmers from public.club_attendance_overview(tests.v('clubA'), tests.today() - 1, tests.today() - 1)
    where session_id = tests.v('am_past')), 1);
-- An old mark from before: Nia marked Absent at AM, Ola Present at AM.
select public.save_attendance(tests.v('am_past'), tests.marks(array['vic', 'present', null, null]));
reset role;
insert into public.attendance (club_id, session_id, swimmer_id, status) values
  (tests.v('clubA'), tests.v('am_past'), tests.v('nia'), 'absent'),
  (tests.v('clubA'), tests.v('am_past'), tests.v('ola'), 'present');
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.save_attendance(tests.v('pm_past'), tests.marks(array[
  'vic', 'present', null, null, 'nia', 'present', null, null, 'ola', 'absent', null, null]));
select tests.eq('Nia''s Absent at AM is not counted',
  (select count(*) from public.swimmer_attendance(tests.v('nia'), tests.today() - 5, tests.today())), 1);
select tests.eq('Ola coming to AM anyway still counts',
  (select count(*) from public.swimmer_attendance(tests.v('ola'), tests.today() - 5, tests.today())), 2);
select tests.eq('coach summary: Nia has no Absent',
  (select sum(absent) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 5, tests.today())
    where swimmer_id = tests.v('nia')), 0);
select tests.eq('coach summary: Vic has 2 Present',
  (select sum(present) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 5, tests.today())
    where swimmer_id = tests.v('vic')), 2);

select tests.eq('Vic''s AM mark is an extra session, the PM one isn''t',
  (select count(*) from public.swimmer_attendance(tests.v('vic'), tests.today() - 5, tests.today())
    where is_extra = (session_id = tests.v('am_past'))), 2);
select tests.eq('coach summary: Vic''s extra session is on its own line',
  (select sum(present) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 5, tests.today())
    where swimmer_id = tests.v('vic') and is_extra), 1);

-- ===== Swimmer page: tick Nia in, then out =====
select tests.eq('Nia''s page lists the AM session, not ticked',
  (select count(*) from public.swimmer_extra_sessions(tests.v('nia')) where not included), 1);
select public.set_swimmer_in_session(tests.v('am'), tests.v('nia'), true, tests.today() - 30);
select tests.eq('Nia now on AM roster',
  (select count(*) from public.session_roster(tests.v('am_past')) where swimmer_id = tests.v('nia')), 1);
select public.set_swimmer_in_session(tests.v('am'), tests.v('nia'), false, tests.today() - 30);
select tests.fails('PM is for everyone, no ticking',
  format('select public.set_swimmer_in_session(%L, %L, true)', tests.v('pm'), tests.v('nia')));
reset role;

-- ===== Families =====
select set_config('request.jwt.claim.sub', tests.who('nparent')::text, false);
set role authenticated;
select tests.eq('Nia''s parent does not see the AM sessions',
  (select count(*) from public.swimmer_schedule(tests.v('nia'), tests.today() - 1, tests.today() + 1)
    where label = 'AM'or label = 'AM past'), 0);
select tests.fails('families cannot read the extra sessions list',
  format('select * from public.swimmer_extra_sessions(%L)', tests.v('nia')));
select tests.eq('families cannot read who is ticked',
  (select count(*) from public.weekly_session_swimmers), 0);
reset role;
select set_config('request.jwt.claim.sub', tests.who('vic')::text, false);
set role authenticated;
select tests.ok('Vic sees the AM sessions',
  (select count(*) from public.swimmer_schedule(tests.v('vic'), tests.today() - 1, tests.today() + 1)
    where label in ('AM', 'AM past')) >= 1);
select tests.ok('the training list says which sessions are extra',
  (select bool_and(is_extra = (label in ('AM', 'AM past')))
     from public.swimmer_schedule(tests.v('vic'), tests.today() - 1, tests.today() + 1)
    where session_id is not null and label is not null));
reset role;

-- ===== Ticks start from a date =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
-- Untick Vic from today: yesterday he was still expected.
select public.set_swimmer_in_session(tests.v('am'), tests.v('vic'), false);
select tests.ok('Vic still expected yesterday',
  public.expected_at_session(tests.v('am_past'), tests.v('vic')));
select tests.eq('Vic''s page shows AM switched off',
  (select count(*) from public.swimmer_extra_sessions(tests.v('vic')) where not included), 1);
-- Tick Nia from today: yesterday's Absent still not counted.
select public.set_weekly_session_swimmers(tests.v('am'), array[tests.v('nia')]);
select tests.ok('Nia not expected yesterday',
  not public.expected_at_session(tests.v('am_past'), tests.v('nia')));
select tests.ok('Vic still expected yesterday after the list changed',
  public.expected_at_session(tests.v('am_past'), tests.v('vic')));
select tests.eq('yesterday''s Absent for Nia still left out',
  (select count(*) from public.swimmer_attendance(tests.v('nia'), tests.today() - 5, tests.today())), 1);
-- Whole group from today: yesterday keeps the old rule.
select public.set_weekly_session_swimmers(tests.v('am'), null);
select tests.ok('whole group from today keeps yesterday as it was',
  not public.expected_at_session(tests.v('am_past'), tests.v('nia')));
select tests.fails('some swimmers again must start after the whole-group date',
  format('select public.set_weekly_session_swimmers(%L, array[%L]::uuid[], %L::date)',
         tests.v('am'), tests.v('vic'), tests.today() - 10));

reset role;

-- Back to the whole group for good.
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.set_weekly_session_swimmers(tests.v('am'), array[tests.v('vic')], tests.today() + 1);
select public.set_weekly_session_swimmers(tests.v('am'), null, tests.today() - 60);
select tests.ok('whole group for good: forgets the ticks',
  not (select for_selected or selected_from is not null from public.weekly_sessions where id = tests.v('am')));
select tests.eq('whole group again: AM roster lists everyone (plus marks)',
  (select count(*) from public.session_roster(tests.v('am_past'))), 3);
reset role;

-- ===== Swimmers from other groups =====
-- Jo (own login) is varsity but in Juniors 2. Kai is in Juniors 2, not varsity.
select tests.add_person('jo');
insert into public.groups (club_id, name, level) values (tests.v('clubA'), 'Juniors 2', 7);
select tests.set_v('juniors2', (select id from public.groups where name = 'Juniors 2'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('clubA'), 'Jo', 'Guest', '2010-01-10', 'female', tests.v('juniors2'), tests.today() - 60),
       (tests.v('clubA'), 'Kai', 'Junior', '2010-02-10', 'male', tests.v('juniors2'), tests.today() - 60);
select tests.set_v('jo', (select id from public.swimmers where first_name = 'Jo'));
select tests.set_v('kai', (select id from public.swimmers where first_name = 'Kai'));
update public.swimmers set user_id = tests.who('jo') where id = tests.v('jo');
insert into public.club_members (club_id, user_id, role) values (tests.v('clubA'), tests.who('jo'), 'swimmer');

select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.set_v('am2', public.add_weekly_session_for_swimmers(
  tests.v('seniors'), extract(isodow from tests.today() + 2)::integer, '05:30', '06:30',
  array[tests.v('vic'), tests.v('jo')], 'Varsity AM'));
select public.set_weekly_session_swimmers(tests.v('am2'), array[tests.v('vic'), tests.v('jo')], tests.today() - 30);
reset role;
select tests.eq('Jo''s login hears about the varsity line',
  (select count(*) from public.notifications where kind = 'session_added' and user_id = tests.who('jo')
     and data -> 'items' @> jsonb_build_array(jsonb_build_object('line', tests.v('am2')))), 1);
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label, weekly_session_id) values
  (tests.v('clubA'), tests.v('seniors'), tests.today() - 2, '05:30', '06:30', 'Varsity past', tests.v('am2'));
select tests.set_v('v_past', (select id from public.sessions where label = 'Varsity past'));

select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.eq('roster has Vic and Jo from Juniors 2',
  (select count(*) from public.session_roster(tests.v('v_past'))
    where swimmer_id in (tests.v('vic'), tests.v('jo'))), 2);
select tests.eq('roster leaves out Kai and non-varsity Seniors',
  (select count(*) from public.session_roster(tests.v('v_past'))), 2);
select tests.eq('Today screen counts both',
  (select swimmers from public.club_attendance_overview(tests.v('clubA'), tests.today() - 2, tests.today() - 2)
    where session_id = tests.v('v_past')), 2);
select tests.eq('Jo can be marked',
  public.save_attendance(tests.v('v_past'), tests.marks(array['jo', 'absent', null, null])), 1);
select tests.fails('Kai (not ticked, other group) cannot be marked',
  format('select public.save_attendance(%L, %L::jsonb)', tests.v('v_past'),
         tests.marks(array['kai', 'present', null, null])));
select tests.eq('Jo''s Absent at an extra session isn''t counted',
  (select count(*) from public.swimmer_attendance(tests.v('jo'), tests.today() - 5, tests.today())), 0);
select tests.eq('coach summary leaves it out too',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 5, tests.today())
    where swimmer_id = tests.v('jo')), 0);
select tests.ok('Jo''s page lists the Seniors session with its group',
  (select group_name = 'Seniors' and included from public.swimmer_extra_sessions(tests.v('jo'))
    where weekly_session_id = tests.v('am2')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('jo')::text, false);
set role authenticated;
select tests.eq('Jo sees the Seniors varsity session on her training list',
  (select count(*) from public.swimmer_schedule(tests.v('jo'), tests.today() - 2, tests.today() + 7)
    where group_id = tests.v('seniors')), 2);
reset role;

-- Untick Jo from today: her past session stays, future ones go.
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.set_swimmer_in_session(tests.v('am2'), tests.v('jo'), false);
select tests.eq('Jo still on the past roster',
  (select count(*) from public.session_roster(tests.v('v_past')) where swimmer_id = tests.v('jo')), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('jo')::text, false);
set role authenticated;
select tests.eq('Jo no longer sees future Seniors sessions',
  (select count(*) from public.swimmer_schedule(tests.v('jo'), tests.today(), tests.today() + 7)
    where group_id = tests.v('seniors')), 0);
reset role;

\echo 'All selected-swimmer session tests passed.'
