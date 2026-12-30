-- Checks the 2026-12-05 dues update: different amounts, and ticking
-- many swimmers at once.
-- Runs after monthly_dues_test.sql (uses its club and people).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t tick many',
  format('select public.set_dues_paid_many(array[%L, %L]::uuid[], ''2026-11-01'', true)', tests.v('ana'), tests.v('ben')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.eq('the secretary ticks both at once',
  public.set_dues_paid_many(array[tests.v('ana'), tests.v('ben')], '2026-11-01', true), 2);
select tests.eq('both show as paid',
  (select count(*) from public.dues_list(tests.v('duclub'), '2026-11-01') where paid), 2);
select tests.eq('ticking again changes nothing',
  public.set_dues_paid_many(array[tests.v('ana'), tests.v('ben')], '2026-11-01', true), 0);
select tests.eq('untick both',
  public.set_dues_paid_many(array[tests.v('ana'), tests.v('ben')], '2026-11-01', false), 2);
select tests.fails('a swimmer from another club is refused',
  format('select public.set_dues_paid_many(array[%L, %L]::uuid[], ''2026-11-01'', true)',
    tests.v('ana'), (select id from public.swimmers where club_id <> tests.v('duclub') limit 1)));
select tests.fails('a made-up swimmer is refused',
  format('select public.set_dues_paid_many(array[%L, gen_random_uuid()]::uuid[], ''2026-11-01'', true)', tests.v('ana')));
select tests.eq('an empty list does nothing',
  public.set_dues_paid_many(array[]::uuid[], '2026-11-01', true), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.who('dukid')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t tick many',
  format('select public.set_dues_paid_many(array[%L]::uuid[], ''2026-11-01'', true)', tests.v('ana')));
reset role;

-- ===== Different amounts =====
-- Fresh start: nobody paid in March 2027.
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t make fees',
  format('select public.save_dues_fee_type(%L, null, ''Varsity'', 2000)', tests.v('duclub')));
select tests.fails('a plain assistant can''t see fees',
  format('select * from public.dues_fee_types_get(%L)', tests.v('duclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dukid')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t read named fees', 'select * from public.dues_fee_types');
select tests.fails('a swimmer can''t read their own fee row', 'select * from public.dues_swimmer_fees');
select tests.fails('a swimmer can''t see fees',
  format('select * from public.dues_fee_types_get(%L)', tests.v('duclub')));
reset role;

-- The secretary sets it all up.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.save_dues_settings(tests.v('duclub'), 4500, 5, 3, 3, true, true);
select tests.set_v('varsity', public.save_dues_fee_type(tests.v('duclub'), null, 'Varsity', 2000));
select tests.set_v('xavier', public.save_dues_fee_type(tests.v('duclub'), null, ' Xavier  student ', 4000));
select tests.fails('two fees can''t share a name',
  format('select public.save_dues_fee_type(%L, null, ''varsity'', 1000)', tests.v('duclub')));
select tests.fails('a fee needs a name',
  format('select public.save_dues_fee_type(%L, null, ''  '', 1000)', tests.v('duclub')));
select tests.eq('names are tidied',
  (select count(*) from public.dues_fee_types_get(tests.v('duclub')) where name = 'Xavier student'), 1);
select tests.eq('Ana on Varsity', public.set_swimmer_dues_fee(array[tests.v('ana')], tests.v('varsity'), null), 1);
select tests.eq('Ben on Xavier student', public.set_swimmer_dues_fee(array[tests.v('ben')], tests.v('xavier'), null), 1);
select tests.fails('not a named fee and an amount at once',
  format('select public.set_swimmer_dues_fee(array[%L]::uuid[], %L, 100)', tests.v('ana'), tests.v('varsity')));
select tests.eq('the list shows each amount and its name',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-03-01')
    where (first_name = 'Ana' and monthly_fee = 2000 and fee_name = 'Varsity')
       or (first_name = 'Ben' and monthly_fee = 4000 and fee_name = 'Xavier student')), 2);
select tests.eq('one swimmer on each fee',
  (select count(*) from public.dues_fee_types_get(tests.v('duclub')) where swimmers = 1), 2);
reset role;

select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.eq('the parent sees Ana''s own amount',
  (select count(*) from public.child_dues_status(tests.v('ana')) where monthly_fee = 2000), 1);
reset role;
select tests.eq('one March reminder for the parent', public.send_dues_reminders('2027-03-03'), 2);
select tests.eq('it shows each child''s amount and the total',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and group_key like 'dues-2027-03-01-before%'
      and body like '₱6,000 for Ana (₱2,000) and Ben (₱4,000), due Fri 5 Mar.%'), 1);
select tests.eq('the swimmer''s March reminder still has no amount',
  (select count(*) from public.notifications
    where user_id = tests.who('dukid') and group_key like 'dues-2027-03-01-before%' and body not like '%₱%'), 1);

-- A special amount of 0: no dues at all.
select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select public.set_swimmer_dues_fee(array[tests.v('ana')], null, 0);
select tests.eq('special amount shows in the list',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-04-01')
    where first_name = 'Ana' and monthly_fee = 0 and fee_name = 'Free'), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.eq('the card shows a child who pays 0 as free',
  (select count(*) from public.child_dues_status(tests.v('ana')) where monthly_fee = 0), 1);
reset role;
select tests.eq('April: only Ben''s parent is reminded (Ana pays 0, so no swimmer reminder)',
  public.send_dues_reminders('2027-04-03'), 1);
select tests.eq('April reminder is Ben''s amount only',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and group_key like 'dues-2027-04-01-before%'
      and body like '₱4,000 for Ben, due Mon 5 Apr.%'), 1);

-- Deleting a named fee puts its swimmers back on the club fee.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.delete_dues_fee_type(tests.v('xavier'));
select tests.eq('Ben is back on the club fee',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-04-01')
    where first_name = 'Ben' and monthly_fee = 4500 and fee_name is null), 1);
select tests.eq('back to the club fee by hand',
  public.set_swimmer_dues_fee(array[tests.v('ana')], null, null), 1);
reset role;

\echo All dues amount tests passed.
