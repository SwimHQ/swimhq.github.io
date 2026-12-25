-- Checks the school features built on top of schools_test.sql: the
-- dashboard numbers, school-wide Hall of Fame, announcements, moving a
-- swimmer between clubs, and branding. Uses the school, BL Alabang,
-- BL Makati, sadmin and Ana from schools_test.sql.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Dashboard numbers =====
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label, status)
values (tests.v('alabang'), tests.v('blgold'), current_date - 2, '05:00', '06:00', 'AM', 'scheduled');
insert into public.attendance (club_id, session_id, swimmer_id, status)
select tests.v('alabang'), id, tests.v('ana'), 'late'
  from public.sessions where club_id = tests.v('alabang') and label = 'AM';
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
values (tests.v('alabang'), tests.v('ana'), 'lcm', 'free', 50, 3500, 'Old Meet', current_date - 400, 'manual'),
       (tests.v('alabang'), tests.v('ana'), 'lcm', 'free', 50, 3150, 'New Meet', current_date - 5, 'manual');

select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.eq('the dashboard lists both clubs',
  (select count(*) from public.school_club_stats(tests.v('school'), current_date - 30, current_date)), 2);
select tests.eq('one swimmer, one session, one mark',
  (select swimmers + sessions + marks from public.school_club_stats(tests.v('school'), current_date - 30, current_date)
    where club_id = tests.v('alabang')), 3);
select tests.eq('a Late counts as half',
  (select attendance_pct::integer from public.school_club_stats(tests.v('school'), current_date - 30, current_date)
    where club_id = tests.v('alabang')), 50);
select tests.eq('the new best time counts as a PB',
  (select pb_swims from public.school_club_stats(tests.v('school'), current_date - 30, current_date)
    where club_id = tests.v('alabang')), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
select tests.fails('a club''s head coach can''t see the school dashboard',
  format('select * from public.school_club_stats(%L, current_date - 30, current_date)', tests.v('school')));
reset role;
-- ===== School-wide Hall of Fame =====
with s as (
  insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
  values (tests.v('makati'), 'Bea', 'Makati', '2012-03-03', 'female') returning id)
select tests.set_v('bea', id) from s;
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
values (tests.v('makati'), tests.v('bea'), 'lcm', 'free', 50, 3100, 'New Meet', current_date - 5, 'manual');
select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
select tests.eq('the school''s 50 free record is Bea''s, from the other club',
  (select count(*) from public.school_team_records(tests.v('school'))
    where course = 'lcm' and stroke = 'free' and distance = 50 and age is null
      and place = 1 and swimmer_name = 'Bea Makati (BL Makati)'), 1);
select tests.eq('Ana is second, counted once',
  (select count(*) from public.school_team_records(tests.v('school'))
    where course = 'lcm' and stroke = 'free' and distance = 50 and age is null
      and swimmer_name like 'Ana Alabang%'), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('other clubs can''t see the school''s Hall of Fame',
  format('select * from public.school_team_records(%L)', tests.v('school')));
reset role;
-- A parent in one of the school's clubs can see it too.
select tests.add_person('beamom');
insert into public.club_members (club_id, user_id, role) values (tests.v('makati'), tests.who('beamom'), 'parent');
insert into public.parent_links (club_id, swimmer_id, parent_user_id) values (tests.v('makati'), tests.v('bea'), tests.who('beamom'));
select set_config('request.jwt.claim.sub', tests.who('beamom')::text, false);
set role authenticated;
select tests.eq('a parent in a school club sees the school''s Hall of Fame',
  (select count(*) from public.school_team_records(tests.v('school'))
    where swimmer_name = 'Bea Makati (BL Makati)' and age is null), 1);
reset role;
-- Top 10, not top 3.
with s as (
  insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
  select tests.v('makati'), 'Girl' || n, 'Makati', '2012-01-01', 'female' from generate_series(1, 4) n
  returning id)
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
select tests.v('makati'), id, 'lcm', 'free', 50, 3500 + row_number() over (), 'Meet', current_date - 3, 'manual' from s;
select set_config('request.jwt.claim.sub', tests.who('beamom')::text, false);
set role authenticated;
select tests.eq('the school Hall of Fame lists more than 3 places',
  (select count(*) from public.school_team_records(tests.v('school'))
    where course = 'lcm' and stroke = 'free' and distance = 50 and gender = 'female' and age is null and place > 3), 3);
reset role;
delete from public.parent_links where parent_user_id = tests.who('beamom');
delete from public.club_members where user_id = tests.who('beamom');

-- ===== Coach roster =====
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.eq('the admin sees the coaches of the school''s clubs',
  (select count(*) from public.club_members
    where club_id = tests.v('alabang') and role in ('head_coach', 'assistant_coach')), 1);
select tests.eq('the admin sees their names',
  (select count(*) from public.profiles where id = tests.who('coachs')), 1);
reset role;

-- ===== Announcements =====
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.eq('the announcement reaches the one member of the school''s clubs',
  public.post_school_announcement(tests.v('school'), 'Pool closed Friday', 'No training.'), 1);
select tests.eq('the school keeps a list of what it sent',
  (select count(*) from public.school_announcements where school_id = tests.v('school')), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
select tests.eq('the coach finds it in their notifications',
  (select count(*) from public.notifications where kind = 'announcement' and title = 'Pool closed Friday'), 1);
select tests.fails('a club coach can''t send school announcements',
  format('select public.post_school_announcement(%L, %L)', tests.v('school'), 'Hi'));
select tests.eq('a club coach can''t read the school''s list',
  (select count(*) from public.school_announcements), 0);
reset role;

-- ===== School events go into each club's calendar =====
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select public.save_event(null, tests.v('makati'), 'School Champs', 'meet', current_date + 20, current_date + 21,
  p_group_ids => '{}'::uuid[]);
select tests.eq('the admin can add an event to a school club',
  (select count(*) from public.events where club_id = tests.v('makati') and title = 'School Champs'), 1);
reset role;

-- ===== Moving a swimmer to another club =====
insert into public.groups (club_id, name, level) values (tests.v('makati'), 'BL Silver', 2);
select tests.set_v('blsilver', (select id from public.groups where club_id = tests.v('makati') and name = 'BL Silver'));
select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
select tests.fails('a club coach can''t move swimmers between clubs',
  format('select public.move_swimmer_to_club(%L, %L, %L)', tests.v('ana'), tests.v('makati'), tests.v('blsilver')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.fails('the group must be in the new club',
  format('select public.move_swimmer_to_club(%L, %L, %L)', tests.v('ana'), tests.v('makati'), tests.v('blgold')));
update public.swimmers set nickname = 'Annie' where id = tests.v('ana');
select tests.set_v('ana2', public.move_swimmer_to_club(tests.v('ana'), tests.v('makati'), tests.v('blsilver')));
reset role;
select tests.eq('Ana is now in BL Makati, in BL Silver',
  (select count(*) from public.swimmers where id = tests.v('ana2')
    and club_id = tests.v('makati') and current_group_id = tests.v('blsilver') and moved_from_id = tests.v('ana')), 1);
select tests.eq('her nickname came with her',
  (select count(*) from public.swimmers where id = tests.v('ana2') and nickname = 'Annie'), 1);
select tests.eq('her old record shows she left',
  (select count(*) from public.swimmers where id = tests.v('ana') and status = 'left'), 1);
select tests.eq('her two times came with her',
  (select count(*) from public.swim_results where swimmer_id = tests.v('ana2') and source = 'transfer'), 2);
select tests.eq('her old club keeps her times',
  (select count(*) from public.swim_results where swimmer_id = tests.v('ana')), 2);
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.eq('copied times don''t count in the new club''s Hall of Fame',
  (select count(*) from public.team_records(tests.v('makati')) where swimmer_id = tests.v('ana2')), 0);
select tests.eq('the old club''s Hall of Fame still has her',
  (select case when count(*) > 0 then 1 else 0 end from public.team_records(tests.v('alabang')) where swimmer_id = tests.v('ana')), 1);
reset role;

-- School colour ---------------------------------------------------------
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
update public.schools set brand_colour = '#0B7A3E' where id = tests.v('school');
select tests.fails('a colour must look like #RRGGBB',
  format('update public.schools set brand_colour = %L where id = %L', 'green', tests.v('school')));
reset role;
select tests.eq('the admin set the school colour',
  (select count(*) from public.schools where id = tests.v('school') and brand_colour = '#0B7A3E'), 1);
select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
update public.schools set brand_colour = '#000000' where id = tests.v('school');
reset role;
select tests.eq('a club coach can''t change it',
  (select count(*) from public.schools where id = tests.v('school') and brand_colour = '#0B7A3E'), 1);

-- School short name -----------------------------------------------------
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
update public.schools set short_name = 'BLSS' where id = tests.v('school');
select tests.fails('a short name is at most 4 letters',
  format('update public.schools set short_name = %L where id = %L', 'BLSSX', tests.v('school')));
reset role;
select tests.eq('the admin set the short name',
  (select count(*) from public.schools where id = tests.v('school') and short_name = 'BLSS'), 1);
select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
update public.schools set short_name = 'XX' where id = tests.v('school');
reset role;
select tests.eq('a club coach can''t change it',
  (select count(*) from public.schools where id = tests.v('school') and short_name = 'BLSS'), 1);

\echo All school feature tests passed.
