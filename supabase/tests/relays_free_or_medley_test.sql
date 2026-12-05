-- Checks that relays are only freestyle or medley (reuses club R).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

insert into public.relay_results (club_id, course, stroke, distance, leg_distance, gender, relay_letter, time_cs, meet_name, swim_date)
values (tests.v('clubR'), 'lcm', 'back', 200, 50, 'mixed', 'A', 15000, 'Back Relay Meet', '2024-06-01');
select tests.eq('a back relay is saved as medley',
  (select count(*) from public.relay_results where meet_name = 'Back Relay Meet' and stroke = 'medley'), 1);
select tests.eq('no back, breast or fly relays are left',
  (select count(*) from public.relay_results where stroke in ('back', 'breast', 'fly')), 0);

select set_config('request.jwt.claim.sub', tests.who('rcoach')::text, false);
set role authenticated;
select public.update_relay_type((select id from public.relay_results where meet_name = 'Back Relay Meet'), 'breast', 'mixed');
reset role;
select tests.eq('choosing breast in the fix box still saves medley',
  (select count(*) from public.relay_results where meet_name = 'Back Relay Meet' and stroke = 'medley'), 1);

\echo 'All relay stroke tests passed.'
