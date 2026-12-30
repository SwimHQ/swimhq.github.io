-- Checks that only the head coach can change how improvement points are
-- counted, that the leaderboard follows the club's rule straight away, and
-- that a club without its own rule keeps the SwimHQ formula.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['ihead', 'iasst', 'iparent', 'ioutsider']) n;
insert into public.clubs (name, status) values ('Points Club', 'approved'), ('Points Club Two', 'approved');
select tests.set_v('clubI', (select id from public.clubs where name = 'Points Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubI'), tests.who('ihead'), 'head_coach'),
  (tests.v('clubI'), tests.who('iasst'), 'assistant_coach'),
  (tests.v('clubI'), tests.who('iparent'), 'parent'),
  ((select id from public.clubs where name = 'Points Club Two'), tests.who('ioutsider'), 'head_coach');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
select tests.v('clubI'), n, 'Pointer', '2012-01-01', 'male' from unnest(array['Fifty', 'Long']) n;
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
select club_id, id, tests.who('iparent') from public.swimmers where club_id = tests.v('clubI') and first_name = 'Fifty';
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, seed_cs, meet_name, swim_date, source)
select w.club_id, w.id, 'lcm', 'free', x.distance, x.time_cs, x.seed_cs, 'Points Cup', '2026-03-01', 'manual'
  from public.swimmers w
  join (values ('Fifty', 50, 3100, 3200), ('Fifty', 100, 7000, null), ('Fifty', 200, 15000, 14000),
               ('Long', 1500, 99900, 100000)) x(who, distance, time_cs, seed_cs) on x.who = w.first_name
 where w.club_id = tests.v('clubI');

create function tests.points() returns text language sql as $$
  select string_agg(split_part(swimmer_name, ' ', 1) || ' ' || points, ', ' order by place)
    from public.season_improvement_leaderboard(tests.v('clubI'), 2026)
$$;
create function tests.save_rule(p_method text, p_change jsonb default '{}') returns text language sql as $$
  select format('select public.set_improvement_rule(%L, %L, %L)', tests.v('clubI'), p_method,
    '{"50": 0.5, "100": 1, "200": 2, "400": 4, "800": 8, "1500": 15}'::jsonb || p_change)
$$;
grant execute on function tests.points(), tests.save_rule(text, jsonb) to authenticated;

select set_config('request.jwt.claim.sub', tests.who('iparent')::text, false);
set role authenticated;
select tests.ok('without a rule: the SwimHQ formula', tests.points() = 'Fifty 2.00, Long 0.07');
select tests.fails('a parent can''t change the rule', tests.save_rule('percent'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('iasst')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t change the rule', tests.save_rule('percent'));
select tests.fails('the app can''t write the table directly', format(
  'insert into public.club_improvement_rules (club_id, method) values (%L, ''percent'')', tests.v('clubI')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('ioutsider')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t change the rule', tests.save_rule('percent'));
reset role;

select set_config('request.jwt.claim.sub', tests.who('ihead')::text, false);
set role authenticated;
select tests.fails('only the two ways', tests.save_rule('magic'));
select tests.fails('0 seconds is refused', tests.save_rule('seconds', '{"50": 0}'));
select tests.fails('...so is almost 0', tests.save_rule('seconds', '{"50": 0.001}'));
select tests.fails('...and too many', tests.save_rule('seconds', '{"50": 101}'));
select tests.fails('...and a word', tests.save_rule('seconds', '{"50": "one"}'));
select tests.fails('...and an empty box', tests.save_rule('seconds', '{"50": null}'));
select tests.fails('...and no list at all',
  format('select public.set_improvement_rule(%L, ''seconds'', null)', tests.v('clubI')));
select tests.ok('those changed nothing', tests.points() = 'Fifty 2.00, Long 0.07');

select public.set_improvement_rule(tests.v('clubI'), 'percent', null);
select tests.ok('percent: 1 s off 32 s is 3.13%, 1 s off 1000 s is 0.10%',
  tests.points() = 'Fifty 3.13, Long 0.10');
select public.set_improvement_rule(tests.v('clubI'), 'seconds',
  '{"50": 0.25, "100": 1, "200": 2, "400": 4, "800": 8, "1500": 0.1}');
select tests.ok('own seconds, on the leaderboard straight away', tests.points() = 'Long 10.00, Fifty 4.00');
reset role;

select set_config('request.jwt.claim.sub', tests.who('iparent')::text, false);
set role authenticated;
select tests.eq('a parent reads the rule',
  (select count(*) from public.club_improvement_rules where method = 'seconds'), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('ioutsider')::text, false);
set role authenticated;
select tests.eq('someone outside the club can''t', (select count(*) from public.club_improvement_rules), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.who('ihead')::text, false);
set role authenticated;
select public.set_improvement_rule(tests.v('clubI'), null, null);
select tests.ok('back to the SwimHQ formula', tests.points() = 'Fifty 2.00, Long 0.07');
reset role;
