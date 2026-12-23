-- Checks a club in several organizations: the main one keeps full rights,
-- extra ones only look, and the club counts in all of them.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n)
  from unnest(array['mo_a','mo_b','mo_c','mo_hc','mo_kid','mo_par','mo_other']) n;

-- Two organizations (A and B) and a third (C), all approved.
insert into public.schools (name, status) values ('MO Alpha', 'approved'), ('MO Beta', 'approved'), ('MO Gamma', 'approved');
select tests.set_v('moA', (select id from public.schools where name = 'MO Alpha'));
select tests.set_v('moB', (select id from public.schools where name = 'MO Beta'));
select tests.set_v('moC', (select id from public.schools where name = 'MO Gamma'));
insert into public.school_admins (school_id, user_id) values
  (tests.v('moA'), tests.who('mo_a')), (tests.v('moB'), tests.who('mo_b')), (tests.v('moC'), tests.who('mo_c'));

-- One club with a group, a swimmer (own login, one parent), a time and
-- an excused mark that has a note.
insert into public.clubs (name, status) values ('MO Sharks', 'approved');
select tests.set_v('moclub', (select id from public.clubs where name = 'MO Sharks'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('moclub'), tests.who('mo_hc'), 'head_coach'),
  (tests.v('moclub'), tests.who('mo_kid'), 'swimmer'),
  (tests.v('moclub'), tests.who('mo_par'), 'parent');
insert into public.groups (club_id, name, level) values (tests.v('moclub'), 'MO Gold', 2);
select tests.set_v('mogold', (select id from public.groups where name = 'MO Gold'));
insert into public.swimmers (club_id, user_id, first_name, last_name, birth_date, gender, current_group_id)
values (tests.v('moclub'), tests.who('mo_kid'), 'Mo', 'Swimmer', '2012-05-05', 'male', tests.v('mogold'));
select tests.set_v('mo', (select id from public.swimmers where first_name = 'Mo' and last_name = 'Swimmer'));
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('moclub'), tests.v('mo'), tests.who('mo_par'));
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date)
values (tests.v('moclub'), tests.v('mo'), 'lcm', 'free', 50, 2900, 'MO Meet', current_date - 5);
insert into public.sessions (club_id, group_id, session_date, start_time, end_time)
values (tests.v('moclub'), tests.v('mogold'), current_date, '05:00', '06:00');
insert into public.attendance (club_id, session_id, swimmer_id, status, excuse_reason, note)
select s.club_id, s.id, tests.v('mo'), 'excused', 'medical', 'private note'
  from public.sessions s where s.club_id = tests.v('moclub');

create temp table mo_codes (name text primary key, code text);
grant all on mo_codes to authenticated;
select set_config('request.jwt.claim.sub', tests.who('mo_a')::text, false);
set role authenticated;
insert into mo_codes values ('a', public.create_school_code(tests.v('moA'), 'club_join'));
insert into mo_codes values ('a2', public.create_school_code(tests.v('moA'), 'club_join'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('mo_b')::text, false);
set role authenticated;
insert into mo_codes values ('b', public.create_school_code(tests.v('moB'), 'club_join'));
select tests.eq('before joining, B sees nothing of the club',
  (select count(*) from public.swimmers where club_id = tests.v('moclub')), 0);
reset role;

-- ===== Joining: first is main, second is an extra =====
select set_config('request.jwt.claim.sub', tests.who('mo_hc')::text, false);
set role authenticated;
select public.join_school_with_club(tests.v('moclub'), (select code from mo_codes where name = 'a'));
select public.join_school_with_club(tests.v('moclub'), (select code from mo_codes where name = 'b'));
select tests.fails('can''t join the same organization twice',
  format('select public.join_school_with_club(%L, %L)', tests.v('moclub'), (select code from mo_codes where name = 'a2')));
select tests.eq('the club is in two organizations',
  (select count(*) from public.list_club_schools(tests.v('moclub'))), 2);
select tests.ok('the first one is the main one',
  (select school_id = tests.v('moA') from public.list_club_schools(tests.v('moclub')) where is_main));
select tests.fails('the table can''t be written directly',
  format('insert into public.club_extra_schools (club_id, school_id) values (%L, %L)', tests.v('moclub'), tests.v('moC')));
reset role;

-- ===== The app owner sees every link =====
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.eq('the app owner sees the extra organization',
  (select count(*) from public.club_extra_schools where club_id = tests.v('moclub')), 1);
reset role;

-- ===== The main organization still edits =====
select set_config('request.jwt.claim.sub', tests.who('mo_a')::text, false);
set role authenticated;
select tests.ok('A has head coach rights', public.is_head_coach(tests.v('moclub')));
select tests.ok('A sees the club as its own',
  (select not view_only from public.list_school_clubs(tests.v('moA')) where id = tests.v('moclub')));
select tests.fails('A can''t pick the main organization',
  format('select public.set_main_school(%L, %L)', tests.v('moclub'), tests.v('moB')));
reset role;

-- ===== The extra organization only looks =====
select set_config('request.jwt.claim.sub', tests.who('mo_b')::text, false);
set role authenticated;
select tests.ok('B sees the club marked view only',
  (select view_only from public.list_school_clubs(tests.v('moB')) where id = tests.v('moclub')));
select tests.eq('B sees the club itself', (select count(*) from public.clubs where id = tests.v('moclub')), 1);
select tests.eq('B sees its swimmers', (select count(*) from public.swimmers where club_id = tests.v('moclub')), 1);
select tests.eq('B sees its groups', (select count(*) from public.groups where club_id = tests.v('moclub')), 1);
select tests.eq('B sees its times', (select count(*) from public.swim_results where club_id = tests.v('moclub')), 1);
select tests.eq('B sees the club''s Hall of Fame',
  (select count(*) from public.team_records(tests.v('moclub')) where age is null), 1);
select tests.eq('B sees the attendance summary',
  (select sum(excused) from public.club_attendance_summary(tests.v('moclub'), current_date - 7, current_date)), 1);
select tests.eq('B sees a swimmer''s attendance',
  (select count(*) from public.swimmer_attendance(tests.v('mo'), current_date - 7, current_date)), 1);
select tests.eq('but not the note or the excuse reason',
  (select count(*) from public.swimmer_attendance(tests.v('mo'), current_date - 7, current_date)
    where note is not null or excuse_reason is not null), 0);
select tests.eq('B can''t read raw attendance', (select count(*) from public.attendance where club_id = tests.v('moclub')), 0);
select tests.eq('B can''t see parents', (select count(*) from public.parent_links where club_id = tests.v('moclub')), 0);
select tests.eq('B can''t see people''s contact details',
  (select count(*) from public.profiles where id in (tests.who('mo_hc'), tests.who('mo_par'), tests.who('mo_kid'))), 0);
select tests.eq('B can''t see invite codes', (select count(*) from public.invite_codes where club_id = tests.v('moclub')), 0);
select tests.eq('B can''t see the change log', (select count(*) from public.audit_log where club_id = tests.v('moclub')), 0);
select tests.ok('B is not a coach there', not public.is_coach(tests.v('moclub')));
select tests.ok('B is not a member there', not public.is_club_member(tests.v('moclub')));
select tests.ok('B can''t manage groups or move swimmers',
  not public.can_manage_groups(tests.v('moclub')) and not public.can_move_swimmers(tests.v('moclub')));
select tests.fails('B can''t add a swimmer',
  format('insert into public.swimmers (club_id, first_name, last_name, birth_date, gender) values (%L, %L, %L, %L, %L)',
    tests.v('moclub'), 'X', 'Y', '2012-01-01', 'male'));
select tests.fails('B can''t make invite codes',
  format('select public.create_invite_code(%L, %L)', tests.v('moclub'), 'assistant_coach'));
select tests.fails('B can''t hand over the head coach role',
  format('select public.transfer_head_coach(%L, %L)', tests.v('moclub'), tests.who('mo_b')));
select tests.fails('B can''t take the club out of its main organization',
  format('select public.leave_school(%L)', tests.v('moclub')));
select tests.fails('B can''t make itself the main organization',
  format('select public.set_main_school(%L, %L)', tests.v('moclub'), tests.v('moB')));
update public.swimmers set first_name = 'Hacked' where id = tests.v('mo');
select tests.fails('B can''t change a time',
  format('update public.swim_results set time_cs = 1 where club_id = %L', tests.v('moclub')));
select tests.fails('B can''t delete a time',
  format('delete from public.swim_results where club_id = %L', tests.v('moclub')));
select tests.fails('B can''t delete a group',
  format('delete from public.groups where club_id = %L', tests.v('moclub')));
select tests.eq('B counts the club on its dashboard',
  (select count(*) from public.school_club_stats(tests.v('moB'), current_date - 30, current_date) where club_id = tests.v('moclub')), 1);
select tests.eq('B doesn''t see the club''s dues',
  (select count(*) from public.school_dues_summary(tests.v('moB'), current_date) where club_id = tests.v('moclub')), 0);
select tests.eq('the club is in B''s Hall of Fame',
  (select count(*) from public.school_hall_of_fame(tests.v('moB'), 'lcm')), 1);
select tests.eq('B can send the club news (coach, swimmer, parent)',
  public.post_school_announcement(tests.v('moB'), 'Hello from Beta'), 3);
reset role;
select tests.ok('B''s tries changed nothing',
  (select first_name = 'Mo' from public.swimmers where id = tests.v('mo'))
  and (select time_cs = 2900 from public.swim_results where club_id = tests.v('moclub'))
  and exists (select 1 from public.groups where id = tests.v('mogold')));

-- ===== Families see both organizations; strangers see nothing =====
select set_config('request.jwt.claim.sub', tests.who('mo_kid')::text, false);
set role authenticated;
select tests.eq('a swimmer sees both organizations'' names',
  (select count(*) from public.schools where id in (tests.v('moA'), tests.v('moB'), tests.v('moC'))), 2);
select tests.eq('a swimmer sees the extra organization''s Hall of Fame',
  (select count(*) from public.school_team_records(tests.v('moB')) where age is null), 1);
select tests.fails('a swimmer can''t leave an organization',
  format('select public.leave_extra_school(%L, %L)', tests.v('moclub'), tests.v('moB')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('mo_c')::text, false);
set role authenticated;
select tests.eq('an organization the club isn''t in sees no swimmers',
  (select count(*) from public.swimmers where club_id = tests.v('moclub')), 0);
select tests.fails('nor its attendance',
  format('select * from public.club_attendance_summary(%L, current_date, current_date)', tests.v('moclub')));
select tests.fails('nor its list of organizations',
  format('select * from public.list_club_schools(%L)', tests.v('moclub')));
select tests.fails('and can''t take it out of B',
  format('select public.leave_extra_school(%L, %L)', tests.v('moclub'), tests.v('moB')));
reset role;

-- ===== A suspended extra organization loses its view =====
update public.schools set status = 'suspended' where id = tests.v('moB');
select set_config('request.jwt.claim.sub', tests.who('mo_b')::text, false);
set role authenticated;
select tests.eq('a suspended organization sees nothing',
  (select count(*) from public.swimmers where club_id = tests.v('moclub')), 0);
reset role;
update public.schools set status = 'approved' where id = tests.v('moB');

-- ===== The head coach swaps the main one =====
select set_config('request.jwt.claim.sub', tests.who('mo_hc')::text, false);
set role authenticated;
select tests.fails('can''t pick one the club hasn''t joined',
  format('select public.set_main_school(%L, %L)', tests.v('moclub'), tests.v('moC')));
select public.set_main_school(tests.v('moclub'), tests.v('moB'));
select tests.eq('still in two organizations',
  (select count(*) from public.list_club_schools(tests.v('moclub'))), 2);
reset role;
select set_config('request.jwt.claim.sub', tests.who('mo_b')::text, false);
set role authenticated;
select tests.ok('B now has head coach rights', public.is_head_coach(tests.v('moclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('mo_a')::text, false);
set role authenticated;
select tests.ok('A only looks now', not public.is_coach(tests.v('moclub')) and public.is_school_viewer_of_club(tests.v('moclub')));
-- A takes the club off its own list.
select public.leave_extra_school(tests.v('moclub'), tests.v('moA'));
select tests.eq('A sees nothing after that',
  (select count(*) from public.swimmers where club_id = tests.v('moclub')), 0);
reset role;
select tests.eq('the club is only in B again',
  (select count(*) from public.club_school_ids(tests.v('moclub'))), 1);

\echo All club in many organizations tests passed.
