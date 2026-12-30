-- Checks the 2026-12-28 dues update: "Inactive" from a date until the
-- head coach or secretary sets the date they are active again.
-- Runs after dues_hold_test.sql (uses its club and people).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
-- Everything here is undone at the end.
begin;

-- What Ben is asked to pay in a month, and what the list calls it.
create or replace function tests.ben(p_month date) returns text language sql as $$
  select monthly_fee::int || ' ' || coalesce(fee_name, 'Club fee')
    from public.dues_list(tests.v('duclub'), p_month) where first_name = 'Ben'
$$;
create or replace function tests.is(what text, got text, want text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAILED: % (got %, want %)', what, got, want; end if;
  raise notice 'ok: %', what;
end $$;

grant execute on function tests.ben(date), tests.is(text, text, text) to authenticated;

-- ===== Who can't =====
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t mark inactive',
  format('select public.mark_dues_inactive(array[%L]::uuid[], ''2029-01-15'')', tests.v('ben')));
select tests.fails('a plain assistant can''t list who is inactive',
  format('select * from public.dues_inactive_list(%L)', tests.v('duclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.fails('a parent can''t mark their child inactive',
  format('select public.mark_dues_inactive(array[%L]::uuid[], ''2029-01-15'')', tests.v('ben')));
select tests.fails('a parent can''t read the table', 'select * from public.dues_inactive');
reset role;

-- ===== The secretary marks Ben inactive from 15 January 2029 =====
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.set_swimmer_dues_fee(array[tests.v('ben')], null, 3000);
select public.set_dues_hold(array[tests.v('ben')], '2028-12-01', '2029-04-01');
select tests.fails('a date is needed',
  format('select public.mark_dues_inactive(array[%L]::uuid[], null)', tests.v('ben')));
select tests.eq('marked', public.mark_dues_inactive(array[tests.v('ben')], '2029-01-15'), 1);
select tests.is('the hold still covers December', tests.ben('2028-12-01'), '0 On hold until January 2029');
select tests.is('February is free', tests.ben('2029-02-01'), '0 Inactive since 15 Jan 2029');
select tests.is('still free 2 years later', tests.ben('2031-02-01'), '0 Inactive since 15 Jan 2029');
select tests.eq('counted as free, not owing',
  (select count(*) from public.dues_summary(tests.v('duclub'), '2029-02-01') where free = 1 and owing = 1), 1);
select tests.fails('can''t be marked twice',
  format('select public.mark_dues_inactive(array[%L]::uuid[], ''2029-03-01'')', tests.v('ben')));
select public.set_swimmer_dues_fee(array[tests.v('ben')], null, 2500);
select tests.is('a new fee doesn''t make him active', tests.ben('2029-02-01'), '0 Inactive since 15 Jan 2029');
select tests.set_v('brk', (select id from public.dues_inactive_list(tests.v('duclub'))
  where swimmer_id = tests.v('ben') and active_on is null and custom_fee = 2500));
reset role;
select tests.eq('February: only Ana is reminded', public.send_dues_reminders('2029-02-03'), 2);
select tests.eq('the February parent reminder is only about Ana',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and group_key like 'dues-2029-02-01-before%'
      and body like '₱4,500 for Ana, due%'), 1);

-- ===== Active again on 10 March =====
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t make him active',
  format('select public.change_dues_inactive(array[%L]::uuid[], ''2029-03-10'')', tests.v('brk')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.fails('he can''t return before he stopped',
  format('select public.change_dues_inactive(array[%L]::uuid[], ''2029-01-15'')', tests.v('brk')));
select tests.eq('date set', public.change_dues_inactive(array[tests.v('brk')], '2029-03-10'), 1);
select tests.is('January (active for part) is charged', tests.ben('2029-01-01'), '2500 Special amount');
select tests.is('February stays free', tests.ben('2029-02-01'), '0 Inactive, active again 10 Mar 2029');
select tests.is('March is charged', tests.ben('2029-03-01'), '2500 Special amount');
select tests.is('April too: the old hold is gone', tests.ben('2029-04-01'), '2500 Special amount');
-- Inactive from the 1st and back on the 1st: exactly those months.
select public.change_dues_inactive(array[tests.v('brk')], '2029-04-01', '2029-01-01');
select tests.is('from the 1st: January is free', tests.ben('2029-01-01'), '0 Inactive, active again 1 Apr 2029');
select tests.is('back on the 1st: March is free', tests.ben('2029-03-01'), '0 Inactive, active again 1 Apr 2029');
select tests.is('April is charged', tests.ben('2029-04-01'), '2500 Special amount');
-- A second break leaves the first as it was.
select tests.fails('a second break can''t overlap the first',
  format('select public.mark_dues_inactive(array[%L]::uuid[], ''2029-03-20'')', tests.v('ben')));
select public.mark_dues_inactive(array[tests.v('ben')], '2029-07-01');
select tests.is('first break kept', tests.ben('2029-02-01'), '0 Inactive, active again 1 Apr 2029');
select tests.is('June is charged', tests.ben('2029-06-01'), '2500 Special amount');
select tests.is('July is free', tests.ben('2029-07-01'), '0 Inactive since 1 Jul 2029');
select tests.eq('the list gives only the latest break',
  (select count(*) from public.dues_inactive_list(tests.v('duclub')) where from_date = '2029-07-01'), 1);
-- A mistake can be taken back.
select tests.set_v('brk2', (select id from public.dues_inactive_list(tests.v('duclub'))));
select tests.eq('removed', public.change_dues_inactive(array[tests.v('brk2')], null, null, true), 1);
select tests.is('July is charged again', tests.ben('2029-07-01'), '2500 Special amount');
select tests.fails('a removed break can''t be changed',
  format('select public.change_dues_inactive(array[%L]::uuid[], ''2029-09-01'')', tests.v('brk2')));
select public.change_dues_inactive(array[tests.v('brk')], null, null, true);
reset role;
select tests.fails('swimmers of two clubs are refused',
  format('select public.mark_dues_inactive(array[%L, %L]::uuid[], ''2029-01-15'')',
    tests.v('ana'), (select id from public.swimmers where club_id <> tests.v('duclub') limit 1)));

-- ===== What the parent sees this month =====
update public.dues_settings set start_month = '2026-01-01' where club_id = tests.v('duclub');
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.mark_dues_inactive(array[tests.v('ben')], '2026-01-05');
reset role;
select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.eq('the parent sees no fee and since when',
  (select count(*) from public.child_dues_status(tests.v('ben'))
    where monthly_fee = 0 and inactive_since = '2026-01-05' and active_on is null), 1);
select tests.eq('the other child is unchanged',
  (select count(*) from public.child_dues_status(tests.v('ana'))
    where monthly_fee > 0 and inactive_since is null), 1);
reset role;

-- ===== Merging keeps the break =====
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('duclub'), 'Bennn', 'Merge', '2014-01-01', 'male');
select tests.set_v('bk', (select id from public.swimmers where first_name = 'Bennn'));
select public.merge_swimmer_copy(tests.v('bk'), tests.v('ben'));
select tests.eq('the kept record is inactive now',
  (select count(*) from public.dues_inactive where swimmer_id = tests.v('bk') and from_date = '2026-01-05'), 1);

rollback;
\echo All dues inactive tests passed.
