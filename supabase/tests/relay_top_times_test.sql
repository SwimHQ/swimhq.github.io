-- Checks Relay Top Times uploads and relay age categories (reuses club R).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Age categories come from the event's age tag =====
select tests.ok('12 & Under tags',
  (select bool_and(public.relay_age_category(t) = '12U')
     from unnest(array['10&U', '12&U', '7-10', '11-12', '8 & Under', '12 and under']) t));
select tests.ok('13 & Over tags (and no tag)',
  (select bool_and(public.relay_age_category(t) = '13O')
     from unnest(array['13&O', '11&O', '13&U', '11-14', '15-17', '', 'Open', '13 & Over']) t));
select tests.ok('no age group at all is 13 & Over', public.relay_age_category(null) = '13O');

-- ===== Uploading a Relay Top Times report =====
select set_config('request.jwt.claim.sub', tests.who('rcoach')::text, false);
set role authenticated;
create temp table up as select public.import_swim_results(
  tests.v('clubR'), 'Relay top times report (long course)', '2024-03-01',
  '[]'::jsonb, '[]'::jsonb, 'relays.pdf', null,
  jsonb_build_array(
    jsonb_build_object('course', 'lcm', 'stroke', 'free', 'distance', 200, 'leg_distance', 50,
      'gender', 'female', 'age_group', '12&U', 'relay_letter', 'A', 'time_cs', 15000,
      'meet_name', ' Summer  Meet ', 'swim_date', '2024-03-01',
      'legs', jsonb_build_array(
        jsonb_build_object('leg', 1, 'swimmer_id', (select id from public.swimmers where club_id = tests.v('clubR') and first_name = 'Bea'), 'name', 'Bea Santos', 'age', 11),
        jsonb_build_object('leg', 2, 'name', 'Guest Kim', 'age', 12))),
    jsonb_build_object('course', 'lcm', 'stroke', 'back', 'distance', 200, 'leg_distance', 50,
      'gender', 'female', 'age_group', '13&O', 'relay_letter', 'A', 'time_cs', 14000,
      'meet_name', 'Winter Meet', 'swim_date', '2024-12-01', 'legs', '[]'::jsonb)),
  '2024-12-01') as r;
reset role;
select tests.eq('both relays saved', (select (r->>'relays_added')::int from up), 2);
select tests.ok('each relay keeps its own meet and date',
  exists (select 1 from public.relay_results where club_id = tests.v('clubR')
           and meet_name = 'Summer Meet' and swim_date = '2024-03-01' and time_cs = 15000)
  and exists (select 1 from public.relay_results where club_id = tests.v('clubR')
           and meet_name = 'Winter Meet' and swim_date = '2024-12-01' and stroke = 'medley'));
select tests.eq('its swimmers are saved',
  (select count(*) from public.relay_legs l join public.relay_results r on r.id = l.relay_id
    where r.meet_name = 'Summer Meet'), 2);

select set_config('request.jwt.claim.sub', tests.who('rcoach')::text, false);
set role authenticated;
create temp table up2 as select public.import_swim_results(
  tests.v('clubR'), 'Relay top times report (long course)', '2024-03-01',
  '[]'::jsonb, '[]'::jsonb, 'relays.pdf', null,
  jsonb_build_array(
    jsonb_build_object('course', 'lcm', 'stroke', 'free', 'distance', 200, 'leg_distance', 50,
      'gender', 'female', 'age_group', '12 & Under', 'relay_letter', 'B', 'time_cs', 15000,
      'meet_name', 'Summer Meet', 'swim_date', '2024-03-01', 'legs', '[]'::jsonb)),
  null) as r;
reset role;
select tests.eq('uploading the same relay again saves nothing',
  (select (r->>'relays_already_saved')::int from up2), 1);

-- ===== Hall of Fame by category =====
select set_config('request.jwt.claim.sub', tests.who('rparent')::text, false);
set role authenticated;
create temp table cat as select * from public.team_relay_category_records(tests.v('clubR'));
reset role;
select tests.ok('the 12&U relay is 1st in 12 & Under',
  exists (select 1 from cat where category = '12U' and meet_name = 'Summer Meet' and place = 1));
select tests.ok('the 13&O relay is 1st in 13 & Over medley',
  exists (select 1 from cat where category = '13O' and meet_name = 'Winter Meet'
           and stroke = 'medley' and place = 1));
select tests.eq('the 12&U relay is not in 13 & Over',
  (select count(*) from cat where category = '13O' and meet_name = 'Summer Meet'), 0);

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t see them',
  format('select * from public.team_relay_category_records(%L)', tests.v('clubR')));
reset role;

\echo 'All relay top times tests passed.'
