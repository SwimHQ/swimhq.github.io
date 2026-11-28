-- Checks the coaches in charge of a group. In club A asst1 is head coach
-- and hc1 an assistant. Adds a new assistant (coachx), a swimmer login
-- (kid) in Silver and her parent (mom).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['coachx','kid','mom']) n;
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubA'), tests.who('coachx'), 'assistant_coach'),
  (tests.v('clubA'), tests.who('kid'), 'swimmer'),
  (tests.v('clubA'), tests.who('mom'), 'parent');
with s as (
  insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, user_id)
  values (tests.v('clubA'), 'Kim', 'Kid', '2013-04-01', 'female', tests.v('silver'), tests.who('kid'))
  returning id)
select tests.set_v('kim', id) from s;
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubA'), tests.v('kim'), tests.who('mom'));
delete from public.group_coaches where group_id = tests.v('silver');

-- ===== The head coach puts two coaches in charge of Silver =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
insert into public.group_coaches (group_id, club_id, user_id) values
  (tests.v('silver'), tests.v('clubA'), tests.who('hc1')),
  (tests.v('silver'), tests.v('clubA'), tests.who('coachx'));
select tests.eq('head coach puts two coaches in charge',
  (select count(*) from public.group_coaches where group_id = tests.v('silver')), 2);
select tests.fails('a swimmer can''t be put in charge',
  format('insert into public.group_coaches (group_id, club_id, user_id) values (%L, %L, %L)',
    tests.v('silver'), tests.v('clubA'), tests.who('kid')));
select tests.fails('another club''s coach can''t be put in charge',
  format('insert into public.group_coaches (group_id, club_id, user_id) values (%L, %L, %L)',
    tests.v('silver'), tests.v('clubA'), tests.who('hc2')));
reset role;

-- ===== Swimmers and parents see who is in charge =====
select set_config('request.jwt.claim.sub', tests.who('kid')::text, false);
set role authenticated;
select tests.eq('the swimmer sees her group''s coaches',
  (select count(*) from public.group_coaches where group_id = tests.v('silver')), 2);
select tests.eq('the swimmer sees the coaches'' names',
  (select count(*) from public.profiles where id in (tests.who('hc1'), tests.who('coachx'))), 2);
select tests.fails('a swimmer can''t change who is in charge',
  format('insert into public.group_coaches (group_id, club_id, user_id) values (%L, %L, %L)',
    tests.v('silver'), tests.v('clubA'), tests.who('asst1')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('mom')::text, false);
set role authenticated;
select tests.eq('the parent sees the group''s coaches',
  (select count(*) from public.group_coaches where group_id = tests.v('silver')), 2);
select tests.eq('the parent sees the coaches'' names',
  (select count(*) from public.profiles where id in (tests.who('hc1'), tests.who('coachx'))), 2);
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('another club can''t see who is in charge',
  (select count(*) from public.group_coaches where club_id = tests.v('clubA')), 0);
reset role;

-- ===== Only the head coach chooses, not assistants with "create groups" =====
update public.club_members set can_create_groups = true
where club_id = tests.v('clubA') and user_id = tests.who('hc1');
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.fails('an assistant with "create groups" can''t assign coaches',
  format('insert into public.group_coaches (group_id, club_id, user_id) values (%L, %L, %L)',
    tests.v('gold'), tests.v('clubA'), tests.who('hc1')));
delete from public.group_coaches where group_id = tests.v('silver');
reset role;
select tests.eq('an assistant with "create groups" can''t unassign coaches',
  (select count(*) from public.group_coaches where group_id = tests.v('silver')), 2);

-- ===== A coach who leaves comes off the group =====
select set_config('request.jwt.claim.sub', tests.who('coachx')::text, false);
set role authenticated;
delete from public.club_members where club_id = tests.v('clubA') and user_id = tests.who('coachx');
reset role;
select tests.eq('a coach who leaves comes off their groups',
  (select count(*) from public.group_coaches where user_id = tests.who('coachx')), 0);
select tests.eq('the other coach stays in charge',
  (select count(*) from public.group_coaches where group_id = tests.v('silver')), 1);

\echo 'All group coach tests passed.'
