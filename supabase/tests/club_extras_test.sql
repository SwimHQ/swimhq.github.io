-- Checks that only the head coach can turn the fun extras on or off, and
-- that the database keeps to it.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['exhead', 'exasst', 'exparent', 'exkid', 'exoutsider']) n;
insert into public.clubs (name, status) values ('Extras Club', 'approved'), ('Extras Club Two', 'approved');
select tests.set_v('exclub', (select id from public.clubs where name = 'Extras Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('exclub'), tests.who('exhead'), 'head_coach'),
  (tests.v('exclub'), tests.who('exasst'), 'assistant_coach'),
  (tests.v('exclub'), tests.who('exparent'), 'parent'),
  (tests.v('exclub'), tests.who('exkid'), 'swimmer'),
  ((select id from public.clubs where name = 'Extras Club Two'), tests.who('exoutsider'), 'head_coach');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, user_id) values
  (tests.v('exclub'), 'Ex', 'Kid', '2012-01-01', 'male', tests.who('exkid')),
  (tests.v('exclub'), 'Ex', 'Mate', '2012-01-01', 'male', null);
select tests.set_v('exmate', (select id from public.swimmers where last_name = 'Mate' and club_id = tests.v('exclub')));
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('exclub'), tests.v('exmate'), tests.who('exparent'));
-- A teammate's new best time, yesterday.
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, seed_cs, meet_name, swim_date, source)
select tests.v('exclub'), tests.v('exmate'), 'lcm', 'free', 50, x.cs, null, 'Ex Cup', x.day, 'manual'
  from (values (3200, public.club_today(tests.v('exclub')) - 200),
               (3100, public.club_today(tests.v('exclub')) - 1)) x(cs, day);
select tests.set_v('exbest', (select id from public.swim_results where swimmer_id = tests.v('exmate') and time_cs = 3100));

create function tests.save_extras(p_high boolean, p_boards boolean) returns text language sql as $$
  select format('select public.set_club_extras(%L, false, %L, %L)', tests.v('exclub'), p_high, p_boards)
$$;
create function tests.ex_board(p_board text) returns text language sql as $$
  select format('select * from public.season_%s_leaderboard(%L, 2026)', p_board, tests.v('exclub'))
$$;
grant execute on function tests.save_extras(boolean, boolean), tests.ex_board(text) to authenticated;

select set_config('request.jwt.claim.sub', tests.who('exkid')::text, false);
set role authenticated;
select public.give_high_five(tests.v('exbest'), 'clap');
select tests.eq('on to start: a high five is given',
  (select claps from public.club_new_bests(tests.v('exclub')) where result_id = tests.v('exbest')), 1);
select count(*) from public.season_attendance_leaderboard(tests.v('exclub'), 2026);
select tests.fails('a swimmer can''t turn them off', tests.save_extras(false, false));
reset role;
select set_config('request.jwt.claim.sub', tests.who('exasst')::text, false);
set role authenticated;
select tests.fails('nor can an assistant coach', tests.save_extras(false, false));
select tests.fails('nor by writing the table', format(
  'insert into public.club_extras (club_id) values (%L)', tests.v('exclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('exoutsider')::text, false);
set role authenticated;
select tests.fails('nor another club''s head coach', tests.save_extras(false, false));
reset role;

select set_config('request.jwt.claim.sub', tests.who('exhead')::text, false);
set role authenticated;
select public.set_club_extras(tests.v('exclub'), false, false, false);
reset role;

select set_config('request.jwt.claim.sub', tests.who('exkid')::text, false);
set role authenticated;
select tests.fails('off: no new high fives', format('select public.give_high_five(%L, ''fire'')', tests.v('exbest')));
select public.give_high_five(tests.v('exbest'), null);
select tests.eq('...but one can be taken back, and the times still show',
  (select claps from public.club_new_bests(tests.v('exclub')) where result_id = tests.v('exbest')), 0);
select tests.fails('off: swimmers don''t see the attendance leaderboard', tests.ex_board('attendance'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('exparent')::text, false);
set role authenticated;
select tests.fails('...nor parents the most improved', tests.ex_board('improvement'));
select tests.eq('a parent reads the switches', (select count(*) from public.club_extras where not streaks), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('exasst')::text, false);
set role authenticated;
select count(*) from public.season_attendance_leaderboard(tests.v('exclub'), 2026);
select count(*) from public.season_improvement_leaderboard(tests.v('exclub'), 2026);
reset role;
select set_config('request.jwt.claim.sub', tests.who('exoutsider')::text, false);
set role authenticated;
select tests.eq('someone outside the club can''t', (select count(*) from public.club_extras), 0);
reset role;
\echo 'All fun extras tests passed.'
