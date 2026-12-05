-- Checks the 2026-12-05 dues update: ticking many swimmers at once.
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

\echo All dues group tests passed.
