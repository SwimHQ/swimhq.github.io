-- Checks schools (organizations above clubs): sign-up and approval,
-- school admins acting as head coach in their clubs only, extra admins,
-- clubs joining and leaving, and one club per coach inside a school.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n)
  from unnest(array['sadmin','sadmin2','coachs','bhc','outsider']) n;

-- ===== A school signs up and waits for approval =====
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.set_v('school', public.register_school('Bert Lozada Swim School'));
select tests.eq('the new school is waiting for approval',
  (select count(*) from public.schools where id = tests.v('school') and status = 'pending'), 1);
select tests.eq('the person who signed up is its admin',
  (select count(*) from public.school_admins where school_id = tests.v('school')), 1);
select tests.fails('only one school waiting per person',
  $$select public.register_school('Another School')$$);
select tests.set_v('alabang', public.create_school_club(tests.v('school'), 'BL Alabang'));
select tests.eq('a club added before approval waits too',
  (select count(*) from public.clubs where id = tests.v('alabang') and status = 'pending'), 1);
select tests.fails('the school can''t approve itself',
  format('select public.approve_school(%L)', tests.v('school')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('outsider')::text, false);
set role authenticated;
select tests.eq('others can''t see the school',
  (select count(*) from public.schools where id = tests.v('school')), 0);
select tests.fails('others can''t add clubs to the school',
  format('select public.create_school_club(%L, %L)', tests.v('school'), 'Fake Club'));
select tests.fails('others can''t make school codes',
  format('select public.create_school_code(%L, %L)', tests.v('school'), 'admin'));
reset role;

select set_config('request.jwt.claim.sub', '', false);
set role anon;
select tests.fails('signed-out visitors can''t register schools',
  $$select public.register_school('Ghost School')$$);
reset role;

-- ===== The app owner approves; its clubs go live =====
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_school(tests.v('school'));
select tests.eq('the school is approved',
  (select count(*) from public.schools where id = tests.v('school') and status = 'approved'), 1);
select tests.eq('its waiting club is approved with it',
  (select count(*) from public.clubs where id = tests.v('alabang') and status = 'approved'), 1);
reset role;

-- ===== School admin works like a head coach in the school's clubs =====
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.set_v('makati', public.create_school_club(tests.v('school'), 'BL Makati'));
select tests.eq('a club added after approval is live at once',
  (select count(*) from public.clubs where id = tests.v('makati') and status = 'approved'), 1);
select tests.eq('the admin sees both clubs',
  (select count(*) from public.clubs where school_id = tests.v('school')), 2);
insert into public.groups (club_id, name, level) values (tests.v('alabang'), 'BL Gold', 3);
select tests.set_v('blgold', (select id from public.groups where club_id = tests.v('alabang') and name = 'BL Gold'));
with s as (
  insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
  values (tests.v('alabang'), 'Ana', 'Alabang', '2012-02-02', 'female', tests.v('blgold'))
  returning id)
select tests.set_v('ana', id) from s;
select tests.eq('the admin can add groups and swimmers',
  (select count(*) from public.swimmers where club_id = tests.v('alabang')), 1);
create temp table codes (name text primary key, code text);
grant all on codes to authenticated;
insert into codes values ('coach_alabang', public.create_invite_code(tests.v('alabang'), 'assistant_coach'));
insert into codes values ('coach_makati', public.create_invite_code(tests.v('makati'), 'assistant_coach'));
select tests.eq('the admin can''t see another school''s or club''s swimmers',
  (select count(*) from public.swimmers where club_id = tests.v('clubA')), 0);
select tests.fails('the admin can''t add a swimmer to a club outside the school',
  format('insert into public.swimmers (club_id, first_name, last_name, birth_date, gender) values (%L, %L, %L, %L, %L)',
    tests.v('clubA'), 'X', 'Y', '2012-01-01', 'male'));
reset role;

-- A coach joins BL Alabang; the admin makes them head coach.
select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from codes where name = 'coach_alabang'));
select tests.fails('a coach can''t join a second club of the same school',
  format('select public.redeem_invite_code(%L)', (select code from codes where name = 'coach_makati')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select public.transfer_head_coach(tests.v('alabang'), tests.who('coachs'));
reset role;
select tests.eq('the club now has its own head coach',
  (select count(*) from public.club_members
    where club_id = tests.v('alabang') and role = 'head_coach' and user_id = tests.who('coachs')), 1);

-- ===== Other clubs can't see inside the school =====
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('another club''s coach can''t see the school''s swimmers',
  (select count(*) from public.swimmers where club_id = tests.v('alabang')), 0);
select tests.eq('another club''s coach can''t see the school',
  (select count(*) from public.schools where id = tests.v('school')), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.who('coachs')::text, false);
set role authenticated;
select tests.eq('the club''s head coach sees the school''s name',
  (select count(*) from public.schools where id = tests.v('school')), 1);
select tests.eq('a club''s head coach is not a school admin',
  (select count(*) from public.clubs where id = tests.v('makati')), 0);
select tests.fails('a club''s head coach can''t add clubs to the school',
  format('select public.create_school_club(%L, %L)', tests.v('school'), 'BL Pasig'));
reset role;

-- ===== More admins =====
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
insert into codes values ('admin', public.create_school_code(tests.v('school'), 'admin'));
select tests.fails('the last admin can''t be removed... until there are two',
  format('select public.remove_school_admin(%L, %L)', tests.v('school'), tests.who('sadmin')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('sadmin2')::text, false);
set role authenticated;
select public.join_school_as_admin((select code from codes where name = 'admin'));
select tests.eq('the second admin sees both admins',
  (select count(*) from public.school_admins where school_id = tests.v('school')), 2);
select tests.fails('a used code can''t be used again',
  format('select public.join_school_as_admin(%L)', (select code from codes where name = 'admin')));
select public.remove_school_admin(tests.v('school'), tests.who('sadmin2'));
reset role;
select tests.eq('an admin can step down when another admin is left',
  (select count(*) from public.school_admins where school_id = tests.v('school')), 1);

-- ===== An existing club joins the school =====
select set_config('request.jwt.claim.sub', tests.who('bhc')::text, false);
set role authenticated;
select tests.set_v('indie', public.register_club('Indie Swim Club'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
insert into codes values ('join1', public.create_school_code(tests.v('school'), 'club_join'));
select tests.eq('the admin can''t see the club before it joins',
  (select count(*) from public.clubs where id = tests.v('indie')), 0);
select tests.fails('a school admin can''t pull a club in with its own code',
  format('select public.join_school_with_club(%L, %L)', tests.v('indie'), (select code from codes where name = 'join1')));
reset role;

-- A coach of the indie club already coaches in the school: blocked.
insert into public.club_members (club_id, user_id, role)
values (tests.v('indie'), tests.who('coachs'), 'assistant_coach');
select set_config('request.jwt.claim.sub', tests.who('bhc')::text, false);
set role authenticated;
select tests.fails('a club can''t join if a coach would be in two of its clubs',
  format('select public.join_school_with_club(%L, %L)', tests.v('indie'), (select code from codes where name = 'join1')));
reset role;
delete from public.club_members where club_id = tests.v('indie') and user_id = tests.who('coachs');

select set_config('request.jwt.claim.sub', tests.who('bhc')::text, false);
set role authenticated;
select public.join_school_with_club(tests.v('indie'), (select code from codes where name = 'join1'));
reset role;
select tests.eq('the joined club is in the school and approved',
  (select count(*) from public.clubs
    where id = tests.v('indie') and school_id = tests.v('school') and status = 'approved'), 1);

-- ===== Leaving =====
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.fails('a club with no head coach can''t leave',
  format('select public.leave_school(%L)', tests.v('makati')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('bhc')::text, false);
set role authenticated;
select public.leave_school(tests.v('indie'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.eq('after leaving, the admin can''t see the club',
  (select count(*) from public.clubs where id = tests.v('indie')), 0);
reset role;

-- ===== A suspended school gives no rights =====
update public.schools set status = 'suspended' where id = tests.v('school');
select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.eq('a suspended school''s admin sees no swimmers',
  (select count(*) from public.swimmers where club_id = tests.v('alabang')), 0);
reset role;
update public.schools set status = 'approved' where id = tests.v('school');

\echo All school tests passed.
