-- Checks the 2026-12-05 dues update: "On hold", and swimmers who left.
-- Runs after dues_summary_test.sql (uses its club and people).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t put swimmers on hold',
  format('select public.set_dues_hold(array[%L]::uuid[], ''2027-06-01'', ''2027-07-01'')', tests.v('ben')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dukid')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t put themselves on hold',
  format('select public.set_dues_hold(array[%L]::uuid[], ''2027-06-01'', ''2027-07-01'')', tests.v('ana')));
select tests.fails('a swimmer can''t read holds', 'select * from public.dues_holds');
reset role;

-- Ben is on Varsity-like special amount 3,000; on hold June-July 2027.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.set_swimmer_dues_fee(array[tests.v('ben')], null, 3000);
select tests.fails('a hold can''t end before it starts',
  format('select public.set_dues_hold(array[%L]::uuid[], ''2027-06-01'', ''2027-05-01'')', tests.v('ben')));
select tests.eq('Ben on hold June to July',
  public.set_dues_hold(array[tests.v('ben')], '2027-06-15', '2027-07-01'), 1);
select tests.eq('June list: on hold, pays 0',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-06-01')
    where first_name = 'Ben' and monthly_fee = 0 and fee_name = 'On hold until July 2027'), 1);
select tests.eq('August list: back on his own amount',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-08-01')
    where first_name = 'Ben' and monthly_fee = 3000 and fee_name = 'Special amount'), 1);
select tests.eq('June summary: Ben counted with free/hold, not owing',
  (select count(*) from public.dues_summary(tests.v('duclub'), '2027-06-01')
    where free = 1 and owing = 1), 1);
reset role;

-- Reminders skip him while on hold (Ana pays the club fee 4,500).
select tests.eq('June: only Ana''s parent and Ana herself are reminded',
  public.send_dues_reminders('2027-06-03'), 2);
select tests.eq('the June parent reminder is only about Ana',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and group_key like 'dues-2027-06-01-before%'
      and body like '₱4,500 for Ana, due%'), 1);
select tests.eq('August: Ben is back in the reminder',
  public.send_dues_reminders('2027-08-03'), 2);
select tests.eq('the August parent reminder has both',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and group_key like 'dues-2027-08-01-before%'
      and body like '₱7,500 for Ana (₱4,500) and Ben (₱3,000)%'), 1);

-- Setting a fee ends the hold.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.set_dues_hold(array[tests.v('ben')], '2027-09-01', '2027-12-01');
select public.set_swimmer_dues_fee(array[tests.v('ben')], null, null);
select tests.eq('a new fee ends the hold',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-10-01')
    where first_name = 'Ben' and monthly_fee = 4500), 1);
reset role;

-- Swimmers who left pay nothing.
update public.swimmers set status = 'left', left_on = '2027-09-15' where id = tests.v('ben');
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.eq('a swimmer who left is not on the list (nothing paid)',
  (select count(*) from public.dues_list(tests.v('duclub'), '2027-10-01') where first_name = 'Ben'), 0);
select tests.eq('and not counted as owing',
  (select count(*) from public.dues_summary(tests.v('duclub'), '2027-10-01') where owing = 1), 1);
reset role;
select tests.eq('October: only Ana is reminded', public.send_dues_reminders('2027-10-03'), 2);
update public.swimmers set status = 'active', left_on = null where id = tests.v('ben');

-- A fee that charges only in some months: "Summer Varsity" 2,000 in April-June.
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t set fee months',
  format('select public.save_dues_fee_type(%L, null, ''Summer'', 2000, array[4,5,6])', tests.v('duclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.fails('months must be 1 to 12',
  format('select public.save_dues_fee_type(%L, null, ''Summer'', 2000, array[13])', tests.v('duclub')));
select set_config('tests.summer',
  public.save_dues_fee_type(tests.v('duclub'), null, 'Summer Varsity', 2000, array[6,4,5,5])::text, false);
select tests.eq('months saved sorted, no repeats',
  (select count(*) from public.dues_fee_types_get(tests.v('duclub'))
    where name = 'Summer Varsity' and charge_months = array[4,5,6]), 1);
select public.set_swimmer_dues_fee(array[tests.v('ben')], current_setting('tests.summer')::uuid, null);
select tests.eq('May 2028: Ben pays 2,000',
  (select count(*) from public.dues_list(tests.v('duclub'), '2028-05-01')
    where first_name = 'Ben' and monthly_fee = 2000 and fee_name = 'Summer Varsity'), 1);
select tests.eq('August 2028: Ben is free',
  (select count(*) from public.dues_list(tests.v('duclub'), '2028-08-01')
    where first_name = 'Ben' and monthly_fee = 0 and fee_name = 'Summer Varsity (free this month)'), 1);
select tests.eq('August summary: Ben counted as free',
  (select count(*) from public.dues_summary(tests.v('duclub'), '2028-08-01') where free = 1), 1);
reset role;
select tests.eq('August 2028: only Ana is reminded', public.send_dues_reminders('2028-08-03'), 2);
select tests.eq('May 2028: Ben is in the reminder too',
  public.send_dues_reminders('2028-05-03'), 2);
select tests.eq('the May parent reminder has both',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and group_key like 'dues-2028-05-01-before%'
      and body like '₱6,500 for Ana (₱4,500) and Ben (₱2,000)%'), 1);
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.save_dues_fee_type(tests.v('duclub'), current_setting('tests.summer')::uuid, 'Summer Varsity', 2000, array[1,2,3,4,5,6,7,8,9,10,11,12]);
select tests.eq('all 12 months = every month',
  (select count(*) from public.dues_fee_types_get(tests.v('duclub'))
    where name = 'Summer Varsity' and charge_months is null), 1);
select public.set_swimmer_dues_fee(array[tests.v('ben')], null, null);
select public.delete_dues_fee_type(current_setting('tests.summer')::uuid);
reset role;

\echo All dues hold tests passed.
