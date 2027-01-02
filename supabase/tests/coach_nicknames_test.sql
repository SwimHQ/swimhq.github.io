-- Checks that coaches can set their own nickname, not someone else's, and
-- that people in the club can see it.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['cnickpar']) n;
insert into public.club_members (club_id, user_id, role)
values (tests.v('clubA'), tests.who('cnickpar'), 'parent');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubA'), 'Lia', 'Coachnicktest', '2014-05-01', 'female')
returning tests.set_v('cnickkid', id);
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubA'), tests.v('cnickkid'), tests.who('cnickpar'));

select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
update public.profiles set nickname = 'Migs' where id = tests.who('asst1');
-- Changing another person's nickname is quietly ignored (no rows match).
update public.profiles set nickname = 'Hacked' where id = tests.who('hc1');
select tests.fails('a coach nickname can''t be blank',
  format('update public.profiles set nickname = '' '' where id = %L', tests.who('asst1')));
select tests.fails('a coach nickname can''t be longer than 30 letters',
  format('update public.profiles set nickname = repeat(''a'', 31) where id = %L', tests.who('asst1')));
reset role;
select tests.eq('someone else''s nickname not changed',
  (select count(*) from public.profiles where id = tests.who('hc1') and nickname is not null), 0);

select set_config('request.jwt.claim.sub', tests.who('cnickpar')::text, false);
set role authenticated;
select tests.eq('a parent in the club sees the coach''s nickname',
  (select count(*) from public.profiles where id = tests.who('asst1') and nickname = 'Migs'), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.eq('a stranger doesn''t see it',
  (select count(*) from public.profiles where id = tests.who('asst1')), 0);
reset role;
-- The head coach sets nicknames for the coaches in their own club.
select tests.set_v('cnickmember',
  (select id from public.club_members where club_id = tests.v('clubA') and role = 'assistant_coach' order by id limit 1));
select tests.set_v('cnickcoach', (select user_id from public.club_members where id = tests.v('cnickmember')));
-- (earlier tests hand the head coach role over, so look up who has it now)
select tests.set_v('cnickhead',
  (select user_id from public.club_members where club_id = tests.v('clubA') and role = 'head_coach'));
select tests.set_v('cnickparmember',
  (select id from public.club_members where club_id = tests.v('clubA') and user_id = tests.who('cnickpar')));

select set_config('request.jwt.claim.sub', tests.v('cnickhead')::text, false);
set role authenticated;
select public.set_coach_nickname(tests.v('cnickmember'), '  Coach   M ');
select tests.eq('the head coach sets a coach''s nickname',
  (select count(*) from public.profiles where id = tests.v('cnickcoach') and nickname = 'Coach M'), 1);
select tests.fails('the head coach can''t use more than 30 letters',
  format('select public.set_coach_nickname(%L, repeat(''a'', 31))', tests.v('cnickmember')));
select tests.fails('the head coach can''t nickname a parent',
  format('select public.set_coach_nickname(%L, ''Mum'')', tests.v('cnickparmember')));
reset role;

select set_config('request.jwt.claim.sub', tests.v('cnickcoach')::text, false);
set role authenticated;
select tests.fails('an assistant can''t set nicknames this way',
  format('select public.set_coach_nickname(%L, ''Nope'')', tests.v('cnickmember')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.fails('someone outside the club can''t either',
  format('select public.set_coach_nickname(%L, ''Nope'')', tests.v('cnickmember')));
reset role;

select set_config('request.jwt.claim.sub', tests.v('cnickhead')::text, false);
set role authenticated;
select public.set_coach_nickname(tests.v('cnickmember'), ' ');
select tests.eq('an empty box takes the nickname away',
  (select count(*) from public.profiles where id = tests.v('cnickcoach') and nickname is null), 1);
reset role;
\echo All coach nickname tests passed.
