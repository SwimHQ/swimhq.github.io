-- Checks parent-entered unofficial times (runs last and reuses the
-- people, clubs and helpers of the earlier tests).
-- In club A: asst1 is head coach, hc1 an assistant, Vic (login vic) a
-- swimmer. Here Vic gets a parent (upar) and a teammate with a login
-- (Uma, login umate). Nia is someone else's child. hc2 runs club B.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['upar', 'umate']) n;
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on, user_id)
values (tests.v('clubA'), 'Uma', 'Mate', '2009-05-05', 'female', tests.v('seniors'), tests.today() - 60, tests.who('umate'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubA'), tests.who('upar'), 'parent'),
  (tests.v('clubA'), tests.who('umate'), 'swimmer');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubA'), tests.v('vic'), tests.who('upar'));

create temp table counts as
  select (select count(*) from public.swim_results where swimmer_id = tests.v('vic')) as official,
         (select count(*) from public.result_notifications) as alerts;
grant select on counts to authenticated;

-- ===== A parent adds an unofficial time =====
select set_config('request.jwt.claim.sub', tests.who('upar')::text, false);
set role authenticated;
select tests.set_v('u1', public.save_unofficial_time(
  null, tests.v('vic'), 'scm', 'free', 50, 2500, ' Summer Splash ', tests.today() - 3));
select tests.set_v('u2', public.save_unofficial_time(
  null, tests.v('vic'), 'lcm', 'back', 50, 3300, 'Summer Splash', tests.today() - 3));
select tests.eq('the parent sees their unofficial times',
  (select count(*) from public.unofficial_times where swimmer_id = tests.v('vic')), 2);
select tests.ok('meet name is trimmed',
  (select meet_name from public.unofficial_times where id = tests.v('u1')) = 'Summer Splash');
select tests.ok('who entered it is kept',
  (select entered_by from public.unofficial_times where id = tests.v('u1')) = tests.who('upar'));
select tests.fails('100 IM is SCM only',
  format('select public.save_unofficial_time(null, %L, ''lcm'', ''im'', 100, 7000, ''X'', %L)', tests.v('vic'), tests.today()));
select tests.fails('date can''t be in the future',
  format('select public.save_unofficial_time(null, %L, ''scm'', ''free'', 50, 3000, ''X'', %L)', tests.v('vic'), tests.today() + 1));
select tests.fails('a parent can''t add times for someone else''s child',
  format('select public.save_unofficial_time(null, %L, ''scm'', ''free'', 50, 3000, ''X'', %L)', tests.v('nia'), tests.today()));
select tests.fails('cannot write unofficial times directly',
  format('insert into public.unofficial_times (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date)
          values (%L, %L, ''scm'', ''free'', 50, 3000, ''X'', current_date)', tests.v('clubA'), tests.v('vic')));
select tests.fails('a parent can''t make it official',
  format('select public.make_time_official(%L, ''scm'', ''free'', 50, 2500, ''X'', %L)', tests.v('u1'), tests.today()));
-- The parent fixes a typo.
select public.save_unofficial_time(tests.v('u1'), tests.v('vic'), 'scm', 'free', 50, 2510, 'Summer Splash', tests.today() - 3);
select tests.ok('the parent can fix it',
  (select time_cs from public.unofficial_times where id = tests.v('u1')) = 2510);
reset role;

select tests.eq('unofficial times are not official times',
  (select count(*) from public.swim_results where swimmer_id = tests.v('vic')), (select official from counts));
select tests.eq('unofficial times send no alerts',
  (select count(*) from public.result_notifications), (select alerts from counts));

-- ===== The swimmer sees their own; teammates and other clubs don't =====
select set_config('request.jwt.claim.sub', tests.who('vic')::text, false);
set role authenticated;
select tests.eq('the swimmer sees their own unofficial times',
  (select count(*) from public.unofficial_times where swimmer_id = tests.v('vic')), 2);
select tests.fails('the swimmer can''t add them (parents only)',
  format('select public.save_unofficial_time(null, %L, ''scm'', ''free'', 50, 3000, ''X'', %L)', tests.v('vic'), tests.today()));
reset role;
select set_config('request.jwt.claim.sub', tests.who('umate')::text, false);
set role authenticated;
select tests.eq('a teammate doesn''t see them', (select count(*) from public.unofficial_times), 0);
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('another club''s coach doesn''t see them', (select count(*) from public.unofficial_times), 0);
select tests.fails('another club''s coach can''t delete them',
  format('select public.delete_unofficial_time(%L)', tests.v('u2')));
reset role;

-- ===== A coach reviews them =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('a coach sees parent-entered times with who entered them',
  (select count(*) from public.unofficial_times where club_id = tests.v('clubA') and entered_by = tests.who('upar')), 2);
select tests.eq('unofficial times are not in the Hall of Fame',
  (select count(*) from public.team_records(tests.v('clubA')) where time_cs in (2510, 3300)), 0);
select tests.fails('a coach can''t add unofficial times',
  format('select public.save_unofficial_time(null, %L, ''scm'', ''free'', 50, 3000, ''X'', %L)', tests.v('vic'), tests.today()));
select tests.set_v('r_off', public.make_time_official(
  tests.v('u1'), 'scm', 'free', 50, 2510, 'Summer Splash', tests.today() - 3));
select tests.eq('making it official moves it into the real times',
  (select count(*) from public.swim_results where id = tests.v('r_off') and time_cs = 2510
     and entered_by = tests.who('hc1')), 1);
select tests.eq('and it is no longer unofficial',
  (select count(*) from public.unofficial_times where id = tests.v('u1')), 0);
select public.delete_unofficial_time(tests.v('u2'));
select tests.eq('a coach can delete one', (select count(*) from public.unofficial_times), 0);
reset role;
select tests.eq('the coach''s choices are in the audit log',
  (select count(*) from public.audit_log
    where action in ('unofficial_time_made_official', 'unofficial_time_deleted')), 2);
select tests.eq('an official time alerts the family as usual',
  (select count(*) from public.result_notifications), (select alerts from counts) + 1);

-- ===== A parent deletes their own =====
select set_config('request.jwt.claim.sub', tests.who('upar')::text, false);
set role authenticated;
select tests.set_v('u3', public.save_unofficial_time(
  null, tests.v('vic'), 'scm', 'fly', 50, 3100, 'Club fun day', tests.today()));
select public.delete_unofficial_time(tests.v('u3'));
select tests.eq('the parent can delete it', (select count(*) from public.unofficial_times), 0);
reset role;

drop table counts;
\echo 'All unofficial time tests passed.'
