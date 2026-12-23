-- Checks that extra ("some swimmers") sessions count as half when the
-- swimmer comes and not at all when they don't. Has its own school + club.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['xcoach', 'xadmin']) n;
insert into public.superadmins (user_id) values (tests.who('xadmin'));
insert into public.schools (name) values ('Extra School');
insert into public.clubs (name, status, school_id)
values ('Extra Club', 'approved', (select id from public.schools where name = 'Extra School'));
select tests.set_v('clubX', (select id from public.clubs where name = 'Extra Club'));
insert into public.club_members (club_id, user_id, role)
values (tests.v('clubX'), tests.who('xcoach'), 'head_coach');
insert into public.groups (club_id, name, level) values (tests.v('clubX'), 'XGold', 3);
select tests.set_v('xgold', (select id from public.groups where name = 'XGold'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id) values
  (tests.v('clubX'), 'Came', 'X', '2012-01-01', 'female', tests.v('xgold')),
  (tests.v('clubX'), 'Missed', 'X', '2012-01-01', 'male', tests.v('xgold')),
  (tests.v('clubX'), 'Tardy', 'X', '2012-01-01', 'male', tests.v('xgold'));

-- Ten normal sessions and two extra ones (the line was for the whole group
-- until 10 Feb, so the 9 Feb session is a normal one).
insert into public.weekly_sessions (club_id, group_id, weekday, start_time, end_time, starts_on, ends_on,
                                    for_selected, selected_from)
values (tests.v('clubX'), tests.v('xgold'), 1, '05:00', '06:00', '2025-02-01', '2025-03-01', true, '2025-02-10');
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, weekly_session_id)
select tests.v('clubX'), tests.v('xgold'), d, '05:00', '06:00',
       (select id from public.weekly_sessions where club_id = tests.v('clubX'))
  from unnest(array['2025-02-09', '2025-02-10', '2025-02-17']::date[]) d;
insert into public.sessions (club_id, group_id, session_date, start_time, end_time)
select tests.v('clubX'), tests.v('xgold'), date '2025-03-01' + n, '16:00', '18:00' from generate_series(1, 9) n;

-- Everyone: 8 of the 10 normal sessions. Then the two extra ones.
insert into public.attendance (club_id, session_id, swimmer_id, status)
select tests.v('clubX'), s.id, sw.id,
       (case when s.session_date in ('2025-02-10', '2025-02-17')
             then case sw.first_name when 'Came' then 'present' when 'Missed' then 'absent' else 'late' end
             when s.session_date in ('2025-02-09', '2025-03-02') then 'absent'
             else 'present' end)::public.attendance_status
  from public.sessions s cross join public.swimmers sw
 where s.club_id = tests.v('clubX') and sw.club_id = tests.v('clubX');

select set_config('request.jwt.claim.sub', tests.who('xcoach')::text, false);
set role authenticated;
create temp table xboard as select * from public.season_attendance_leaderboard(tests.v('clubX'), 2025);
select tests.ok('coming to 2 extra sessions makes 8 of 10 into 9 of 11',
  (select on_time = 9 and counted = 11 and percent = 81.8 and place = 1 from xboard where swimmer_name = 'Came X'));
select tests.ok('missing them, or being late to them, leaves it at 8 of 10',
  (select bool_and(on_time = 8 and counted = 10 and percent = 80 and place = 2) and count(*) = 2
     from xboard where swimmer_name in ('Missed X', 'Tardy X')));
select tests.eq('the day before the session became extra still counts in full',
  (select count(*) from public.swimmer_attendance(
     (select id from public.swimmers where club_id = tests.v('clubX') and first_name = 'Missed'),
     '2025-01-01', '2025-12-31') where status = 'absent' and not is_extra), 2);
select tests.fails('the app can''t call the helper directly',
  'select public.is_extra_day(current_date, null, null)');
reset role;

-- School dashboard: (9 + 8 + 9) of (11 + 10 + 11) = 81.3%.
select set_config('request.jwt.claim.sub', tests.who('xadmin')::text, false);
set role authenticated;
select tests.ok('school dashboard counts extra sessions the same way',
  (select marks = 34 and attendance_pct = 81.3
     from public.school_club_stats((select id from public.schools where name = 'Extra School'),
                                   '2025-01-01', '2025-12-31')));
reset role;
delete from public.superadmins where user_id = tests.who('xadmin');

\echo 'All extra session tests passed.'
