-- Checks that the head coach can delete Hall of Fame records (reuses the
-- Records Club R from team_records_test.sql).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person('rasst');
insert into public.club_members (club_id, user_id, role)
values (tests.v('clubR'), tests.who('rasst'), 'assistant_coach');
select tests.set_v('relay4', (select id from public.relay_results where meet_name = 'Relay 4'));
select tests.set_v('relay1', (select id from public.relay_results where meet_name = 'Relay 1'));

-- ===== Who can't delete =====
select set_config('request.jwt.claim.sub', tests.who('rasst')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t delete a relay',
  format('select public.delete_relay_result(%L)', tests.v('relay4')));
select tests.fails('an assistant coach can''t delete a time',
  format('select public.delete_record_swim(%L, ''lcm'', ''free'', 50, 3300, ''2024-06-01'')', tests.v('fay')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('rparent')::text, false);
set role authenticated;
select tests.fails('a parent can''t delete a relay',
  format('select public.delete_relay_result(%L)', tests.v('relay4')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('rbea')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t delete a time',
  format('select public.delete_record_swim(%L, ''lcm'', ''free'', 50, 3300, ''2024-06-01'')', tests.v('fay')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t delete',
  format('select public.delete_relay_result(%L)', tests.v('relay4')));
reset role;

-- ===== The head coach deletes =====
select set_config('request.jwt.claim.sub', tests.who('rcoach')::text, false);
set role authenticated;
select public.delete_relay_result(tests.v('relay1'));
select tests.eq('the relay is gone', (select count(*) from public.relay_results where id = tests.v('relay1')), 0);
select tests.eq('its swimmers went with it', (select count(*) from public.relay_legs where relay_id = tests.v('relay1')), 0);
select tests.fails('deleting it again says it''s already gone',
  format('select public.delete_relay_result(%L)', tests.v('relay1')));

select tests.eq('one time deleted',
  public.delete_record_swim(tests.v('fay'), 'lcm', 'free', 50, 3300, '2024-06-01'), 1);
select tests.eq('Fay''s time is gone',
  (select count(*) from public.swim_results where swimmer_id = tests.v('fay')), 0);
select tests.eq('Fay is no longer in Hall of Fame',
  (select count(*) from public.team_records(tests.v('clubR')) where swimmer_name = 'Fay Go'), 0);
select tests.ok('Gia moves up into the age 12 top 3',
  exists (select 1 from public.team_records(tests.v('clubR')) where swimmer_name = 'Gia Uy' and age = 12));
select tests.fails('a time that isn''t there can''t be deleted',
  format('select public.delete_record_swim(%L, ''lcm'', ''free'', 50, 3300, ''2024-06-01'')', tests.v('fay')));
reset role;

select tests.eq('both deletes are in the club''s log',
  (select count(*) from public.audit_log where club_id = tests.v('clubR')
     and action in ('relay_deleted', 'record_swim_deleted')), 2);
select tests.eq('the deleted time is kept in the time history',
  (select count(*) from public.swim_result_changes where swimmer_id = tests.v('fay') and action = 'deleted'), 1);

\echo 'All delete record tests passed.'
