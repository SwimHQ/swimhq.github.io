-- Checks "This time is right" on the Check times list (reuses the Records
-- Club R from team_records_test.sql).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.set_v('ctime', (select id from public.swim_results
                              where club_id = tests.v('clubR') order by id limit 1));

-- ===== Who can't =====
select set_config('request.jwt.claim.sub', tests.who('rparent')::text, false);
set role authenticated;
select tests.fails('a parent can''t mark a time as right',
  format('select public.mark_time_checked(%L)', tests.v('ctime')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t mark a time as right',
  format('select public.mark_time_checked(%L)', tests.v('ctime')));
reset role;

-- ===== A coach of the club can =====
select set_config('request.jwt.claim.sub', tests.who('rcoach')::text, false);
set role authenticated;
select public.mark_time_checked(tests.v('ctime'));
reset role;
select tests.ok('the time is marked as right',
  (select checked_ok from public.swim_results where id = tests.v('ctime')));

-- ===== Changing the time lists it again =====
update public.swim_results set time_cs = time_cs + 1 where id = tests.v('ctime');
select tests.ok('a changed time is checked again',
  not (select checked_ok from public.swim_results where id = tests.v('ctime')));
