-- Checks high fives. Uses its own club; everything is undone at the end.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

select tests.add_person(n) from unnest(array['hcoach', 'hana', 'hben', 'hcy', 'hpar', 'hother']) n;
insert into public.clubs (name, status) values ('High Five Club', 'approved');
select tests.set_v('clubH', (select id from public.clubs where name = 'High Five Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubH'), tests.who('hcoach'), 'head_coach'),
  (tests.v('clubH'), tests.who('hana'), 'swimmer'),
  (tests.v('clubH'), tests.who('hben'), 'swimmer'),
  (tests.v('clubH'), tests.who('hcy'), 'swimmer'),
  (tests.v('clubH'), tests.who('hpar'), 'parent');
-- Dee has no login; hpar is her parent, and Ana's too.
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, user_id) values
  (tests.v('clubH'), 'Ana', 'Hi', '2012-01-01', 'female', tests.who('hana')),
  (tests.v('clubH'), 'Ben', 'Hi', '2012-01-01', 'male', tests.who('hben')),
  (tests.v('clubH'), 'Cy', 'Hi', '2012-01-01', 'male', tests.who('hcy')),
  (tests.v('clubH'), 'Dee', 'Hi', '2012-01-01', 'female', null);
select tests.set_v('h' || lower(first_name), id) from public.swimmers where club_id = tests.v('clubH');
insert into public.parent_links (club_id, swimmer_id, parent_user_id) values
  (tests.v('clubH'), tests.v('hana'), tests.who('hpar')),
  (tests.v('clubH'), tests.v('hdee'), tests.who('hpar'));

insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date)
select tests.v('clubH'), tests.v(who), 'lcm', stroke::public.swim_stroke, dist, cs, meet, tests.today() - ago
from (values
  ('hana', 'free', 50, 3100, 'Old', 90), ('hana', 'free', 50, 3000, 'New', 5), ('hana', 'free', 50, 3050, 'New', 5),
  ('hana', 'im', 200, 16000, 'Old', 90), ('hana', 'im', 200, 15900, 'New', 5),
  ('hana', 'back', 50, 3500, 'New', 5),                                          -- first ever
  ('hben', 'free', 50, 2900, 'Old', 90), ('hben', 'free', 50, 2950, 'New', 5),   -- slower
  ('hben', 'fly', 50, 3300, 'Older', 90), ('hben', 'fly', 50, 3200, 'Old', 40),  -- too long ago
  ('hdee', 'free', 50, 4000, 'Old', 90), ('hdee', 'free', 50, 3900, 'New', 5)
) x (who, stroke, dist, cs, meet, ago);
select tests.set_v('ha50', (select id from public.swim_results where swimmer_id = tests.v('hana') and time_cs = 3000));
select tests.set_v('ha200', (select id from public.swim_results where swimmer_id = tests.v('hana') and time_cs = 15900));
select tests.set_v('ha50b', (select id from public.swim_results where swimmer_id = tests.v('hana') and time_cs = 3500));
select tests.set_v('hd50', (select id from public.swim_results where swimmer_id = tests.v('hdee') and time_cs = 3900));
delete from public.notifications;

-- ===== The list =====
select set_config('request.jwt.claim.sub', tests.who('hben')::text, false);
set role authenticated;
select tests.eq('Ana''s two and Dee''s one', (select count(*) from public.club_new_bests(tests.v('clubH'))), 3);
select tests.eq('Ana dropped a second', (select dropped_cs from public.club_new_bests(tests.v('clubH'))
  where result_id = tests.v('ha50')), 100);

-- They stay up for 7 days from when they were added, not from the swim.
reset role;
update public.swim_results set created_at = now() - interval '6 days', swim_date = tests.today() - 20
 where id = tests.v('ha200');
update public.swim_results set created_at = now() - interval '8 days' where id = tests.v('hd50');
set role authenticated;
select tests.ok('swum 20 days ago, added 6 days ago: still up', exists (
  select 1 from public.club_new_bests(tests.v('clubH')) where result_id = tests.v('ha200')));
select tests.ok('added 8 days ago: gone', not exists (
  select 1 from public.club_new_bests(tests.v('clubH')) where result_id = tests.v('hd50')));
reset role;
update public.swim_results set created_at = now() where id = tests.v('hd50');
set role authenticated;

-- ===== Giving =====
select public.give_high_five(tests.v('ha50'), 'clap');
select tests.ok('it is counted, as mine', (select claps = 1 and fires = 0 and my_kind = 'clap' and not is_me
  from public.club_new_bests(tests.v('clubH')) where result_id = tests.v('ha50')));
select public.give_high_five(tests.v('ha50'), 'fire');
select tests.ok('changing it moves the count', (select claps = 0 and fires = 1 and my_kind = 'fire'
  from public.club_new_bests(tests.v('clubH')) where result_id = tests.v('ha50')));
select public.give_high_five(tests.v('ha50'));
select tests.ok('taken back', (select claps + fires = 0 and my_kind is null
  from public.club_new_bests(tests.v('clubH')) where result_id = tests.v('ha50')));
select public.give_high_five(tests.v('ha50'), 'clap');
select tests.fails('not for a first swim', format('select public.give_high_five(%L, ''clap'')', tests.v('ha50b')));
select tests.fails('only clap or fire', format('select public.give_high_five(%L, ''boo'')', tests.v('ha50')));
select tests.fails('not for a time that doesn''t exist', 'select public.give_high_five(gen_random_uuid(), ''clap'')');
select tests.fails('the table is closed', 'select * from public.high_fives');
reset role;
select tests.eq('all that made one alert, for Ana only', (select count(*) from public.notifications), 1);
select tests.ok('...that names Ben', (select user_id = tests.who('hana') and title = 'You got a high five!'
  and body = 'From Ben, for 50 Free' from public.notifications));

-- A second teammate, and a second event, join the unread alert.
select set_config('request.jwt.claim.sub', tests.who('hcy')::text, false);
set role authenticated;
select public.give_high_five(tests.v('ha50'), 'fire');
select public.give_high_five(tests.v('ha200'), 'fire');
reset role;
select tests.ok('still one alert, with everyone', (select count(*) = 1 and min(title) = 'You got 3 high fives!'
  and min(body) = 'From Ben and Cy, for 50 Free, 200 IM' from public.notifications));
update public.notifications set read_at = now();
select set_config('request.jwt.claim.sub', tests.who('hben')::text, false);
set role authenticated;
select public.give_high_five(tests.v('ha200'), 'clap');
reset role;
select tests.eq('once read, a new one starts a new alert', (select count(*) from public.notifications), 2);

-- ===== Your own, and a swimmer without a login =====
select set_config('request.jwt.claim.sub', tests.who('hana')::text, false);
set role authenticated;
select tests.fails('not for yourself', format('select public.give_high_five(%L, ''clap'')', tests.v('ha50')));
select tests.ok('Ana sees her own', (select is_me and claps = 1 and fires = 1
  from public.club_new_bests(tests.v('clubH')) where result_id = tests.v('ha50')));
select public.give_high_five(tests.v('hd50'), 'clap');
reset role;
select tests.ok('Dee''s parent hears, without the teammate''s name', (select title = 'Dee got a high five!'
  and body = 'From teammates, for 50 Free' from public.notifications where user_id = tests.who('hpar')));

-- ===== Who can't =====
select set_config('request.jwt.claim.sub', tests.who('hpar')::text, false);
set role authenticated;
select tests.fails('a parent can''t open the list', format('select * from public.club_new_bests(%L)', tests.v('clubH')));
select tests.fails('...or give one', format('select public.give_high_five(%L, ''clap'')', tests.v('ha50')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hcoach')::text, false);
set role authenticated;
select tests.eq('a coach sees the list', (select count(*) from public.club_new_bests(tests.v('clubH'))), 3);
select tests.fails('...but high fives come from swimmers', format('select public.give_high_five(%L, ''clap'')', tests.v('ha50')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hother')::text, false);
set role authenticated;
select tests.fails('nobody from outside', format('select * from public.club_new_bests(%L)', tests.v('clubH')));
reset role;

rollback;
