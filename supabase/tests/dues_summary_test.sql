-- Checks the 2026-12-05 dues update: Free / "care of", and the dues
-- summaries for the Team Dashboard and the school dashboard.
-- Runs after dues_amounts_test.sql (uses its club and people).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- Ben pays the club fee (4,500); Ana is "care of" the school.
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t set care of',
  format('select public.set_swimmer_dues_care_of(array[%L]::uuid[], ''Xavier School'')', tests.v('ana')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.fails('care of needs a name',
  format('select public.set_swimmer_dues_care_of(array[%L]::uuid[], ''  '')', tests.v('ana')));
select tests.eq('the secretary sets care of',
  public.set_swimmer_dues_care_of(array[tests.v('ana')], '  Xavier   School '), 1);
select tests.eq('the list says who covers her',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-05-01')
    where first_name = 'Ana' and monthly_fee = 0 and fee_name = 'Care of Xavier School'), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.eq('the parent''s card says care of',
  (select count(*) from public.child_dues_status(tests.v('ana'))
    where monthly_fee = 0 and care_of = 'Xavier School'), 1);
reset role;
select tests.eq('May: only Ben''s parent is reminded', public.send_dues_reminders('2027-05-03'), 1);

-- Summary on the Team Dashboard.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.set_dues_paid(tests.v('ben'), '2027-05-01', true);
select tests.eq('secretary: 1 of 1 paid, 1 free, amounts shown',
  (select count(*) from public.dues_summary(tests.v('duclub'), '2027-05-01')
    where owing = 1 and paid = 1 and free = 1 and expected = 4500 and collected = 4500), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.eq('a plain assistant sees the counts but no amounts',
  (select count(*) from public.dues_summary(tests.v('duclub'), '2027-05-01')
    where owing = 1 and paid = 1 and expected is null and collected is null), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.fails('a parent can''t see the summary',
  format('select * from public.dues_summary(%L, ''2027-05-01'')', tests.v('duclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dukid')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t see the summary',
  format('select * from public.dues_summary(%L, ''2027-05-01'')', tests.v('duclub')));
select tests.fails('a swimmer can''t set care of',
  format('select public.set_swimmer_dues_care_of(array[%L]::uuid[], ''Me'')', tests.v('ana')));
reset role;

-- Setting a fee again clears care of.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.set_swimmer_dues_fee(array[tests.v('ana')], null, 1000);
select tests.eq('a special amount clears care of',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-05-01')
    where first_name = 'Ana' and monthly_fee = 1000 and fee_name = 'Special amount'), 1);
select public.set_swimmer_dues_fee(array[tests.v('ana')], null, null);
reset role;

-- School dashboard: a school with this club in it.
insert into public.schools (name, status, created_by) values ('Dues Test School', 'approved', tests.who('dunosy'));
insert into public.school_admins (school_id, user_id)
  select id, tests.who('dunosy') from public.schools where name = 'Dues Test School';
update public.clubs set school_id = (select id from public.schools where name = 'Dues Test School')
 where id = tests.v('duclub');
select set_config('request.jwt.claim.sub', tests.who('dunosy')::text, false);
set role authenticated;
select tests.eq('the school admin sees the club''s dues',
  (select count(*) from public.school_dues_summary((select id from public.schools where name = 'Dues Test School'), '2027-05-01')
    where club_name = 'Dumaguete Dolphins' and paid = 1 and owing = 2 and collected = 4500), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a coach can''t see the school''s dues',
  format('select * from public.school_dues_summary(%L, ''2027-05-01'')',
    (select id from public.schools where name = 'Dues Test School')));
reset role;
update public.clubs set school_id = null where id = tests.v('duclub');

\echo All dues summary tests passed.
