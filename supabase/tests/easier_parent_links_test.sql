-- Checks the 2026-12-04 easier linking update: invite details, and the
-- "find my child" requests that coaches approve.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up: a new approved club with Lia and Leo =====
select tests.add_person(n) from unnest(array['lkhead','lkasst','lkpar','lkkid','lknosy']) n;
select set_config('request.jwt.claim.sub', tests.who('lkhead')::text, false);
set role authenticated;
select tests.set_v('lkclub', public.register_club('Laguna Lightning'));
insert into public.groups (club_id, name, level) values (tests.v('lkclub'), 'LK Squad', 1);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
values (tests.v('lkclub'), 'Lia', 'Santos', '2014-03-09', 'female', (select id from public.groups where name = 'LK Squad')),
       (tests.v('lkclub'), 'Leo', 'Santos', '2012-07-21', 'male', (select id from public.groups where name = 'LK Squad'));
select tests.set_v('lia', (select id from public.swimmers where first_name = 'Lia' and last_name = 'Santos'));
select tests.set_v('leo', (select id from public.swimmers where first_name = 'Leo' and last_name = 'Santos'));
reset role;

-- A pending club can't be found or picked yet.
select set_config('request.jwt.claim.sub', tests.who('lkpar')::text, false);
set role authenticated;
select tests.eq('a club waiting for approval is not listed',
  (select count(*) from public.find_clubs_to_join('laguna')), 0);
select tests.fails('a club waiting for approval can''t take requests',
  format('select public.request_link_by_name(%L, ''Lia'', ''Santos'', ''2014-03-09'', ''parent'')', tests.v('lkclub')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_club(tests.v('lkclub'));
reset role;

-- An assistant coach joins with a code.
select set_config('request.jwt.claim.sub', tests.who('lkhead')::text, false);
set role authenticated;
create temp table lk_codes (name text primary key, code text);
grant all on lk_codes to authenticated;
insert into lk_codes values ('coach', public.create_invite_code(tests.v('lkclub'), 'assistant_coach'));
insert into lk_codes values ('lia_parent', public.create_invite_code(tests.v('lkclub'), 'parent', tests.v('lia')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('lkasst')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from lk_codes where name = 'coach'));
reset role;

-- ===== 1. Invite details =====
select set_config('request.jwt.claim.sub', tests.who('lknosy')::text, false);
set role authenticated;
select tests.eq('a good code shows what it is for',
  (select count(*) from public.invite_details(lower(replace((select code from lk_codes where name = 'lia_parent'), '-', '')))
    where club_name = 'Laguna Lightning' and role = 'parent' and swimmer_name = 'Lia Santos'), 1);
select tests.eq('a wrong code shows nothing',
  (select count(*) from public.invite_details('ZZZZ-ZZZZ')), 0);
reset role;
update public.invite_codes set used_at = now() where code = (select code from lk_codes where name = 'lia_parent');
select set_config('request.jwt.claim.sub', tests.who('lknosy')::text, false);
set role authenticated;
select tests.eq('a used code shows nothing',
  (select count(*) from public.invite_details((select code from lk_codes where name = 'lia_parent'))), 0);
reset role;
set role anon;
select tests.fails('signed-out visitors can''t look up codes',
  'select * from public.invite_details(''ABCD-EFGH'')');
reset role;

-- ===== 2. Finding the club and the child =====
select set_config('request.jwt.claim.sub', tests.who('lkpar')::text, false);
set role authenticated;
select tests.eq('an approved club is found by part of its name',
  (select count(*) from public.find_clubs_to_join('lightn')), 1);
select tests.eq('one letter is not enough to search',
  (select count(*) from public.find_clubs_to_join('l')), 0);
select tests.eq('% doesn''t list every club',
  (select count(*) from public.find_clubs_to_join('%%')), 0);
select tests.fails('the club''s swimmer names are not listed',
  format('select public.club_swimmer_names(%L)', tests.v('lkclub')));
select tests.eq('before approval the parent can''t see the swimmer',
  (select count(*) from public.swimmers where id = tests.v('lia')), 0);

-- Wrong birthdays.
select tests.ok('a wrong birthday sends nothing',
  public.request_link(tests.v('lia'), '2014-03-10', 'parent') ->> 'status' = 'wrong_birthday');
select tests.eq('no request after a wrong birthday',
  (select count(*) from public.link_requests where swimmer_id = tests.v('lia')), 0);
select tests.ok('tries left goes down',
  (public.request_link(tests.v('lia'), '2014-01-01', 'parent') ->> 'tries_left')::int = 3);

-- Right birthday: a request goes to both coaches.
select tests.ok('the right birthday sends a request',
  public.request_link(tests.v('lia'), '2014-03-09', 'parent') ->> 'status' = 'sent');
select tests.ok('asking again says it was already sent',
  public.request_link(tests.v('lia'), '2014-03-09', 'parent') ->> 'status' = 'already_sent');
select tests.eq('the parent sees their waiting request',
  (select count(*) from public.my_link_requests() where swimmer_name = 'Lia Santos' and status = 'pending'), 1);
select tests.eq('still nothing about the child before approval',
  (select count(*) from public.swimmers where id = tests.v('lia')), 0);
select tests.fails('the parent can''t approve their own request',
  format('select public.answer_link_request(%L, true)',
    (select id from public.link_requests where swimmer_id = tests.v('lia'))));
select tests.fails('requests can''t be written directly',
  format('insert into public.link_requests (club_id, swimmer_id, user_id, role) values (%L, %L, %L, ''parent'')',
    tests.v('lkclub'), tests.v('leo'), tests.who('lkpar')));
reset role;
select tests.eq('both coaches got a notification',
  (select count(*) from public.notifications where kind = 'link_request'
    and user_id in (tests.who('lkhead'), tests.who('lkasst'))), 2);

-- Another club's coach can't see or answer it.
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('other clubs'' coaches don''t see the request',
  (select count(*) from public.coach_link_requests() where club_id = tests.v('lkclub')), 0);
select tests.eq('nor in the table',
  (select count(*) from public.link_requests where club_id = tests.v('lkclub')), 0);
select tests.fails('other clubs'' coaches can''t answer it',
  format('select public.answer_link_request(%L, true)',
    (select id from public.link_requests where swimmer_id = tests.v('lia'))));
reset role;

-- The assistant approves.
select set_config('request.jwt.claim.sub', tests.who('lkasst')::text, false);
set role authenticated;
select tests.eq('the coach sees who is asking',
  (select count(*) from public.coach_link_requests()
    where swimmer_name = 'Lia Santos' and asker_email = 'lkpar@example.com'), 1);
select public.answer_link_request((select request_id from public.coach_link_requests() where swimmer_name = 'Lia Santos'), true);
reset role;
select tests.eq('the parent is linked',
  (select count(*) from public.parent_links where swimmer_id = tests.v('lia') and parent_user_id = tests.who('lkpar')), 1);
select tests.eq('the coaches'' alerts are cleared',
  (select count(*) from public.notifications where kind = 'link_request'), 0);
select tests.eq('the parent is told',
  (select count(*) from public.notifications where kind = 'link_answer' and user_id = tests.who('lkpar')), 1);
select set_config('request.jwt.claim.sub', tests.who('lkpar')::text, false);
set role authenticated;
select tests.eq('after approval the parent sees their child',
  (select count(*) from public.swimmers where id = tests.v('lia')), 1);
select tests.fails('linking twice is refused',
  format('select public.request_link(%L, ''2014-03-09'', ''parent'')', tests.v('lia')));
reset role;

-- ===== Swimmer requests and declines =====
select set_config('request.jwt.claim.sub', tests.who('lkkid')::text, false);
set role authenticated;
select tests.ok('Leo asks for his own login',
  public.request_link(tests.v('leo'), '2012-07-21', 'swimmer') ->> 'status' = 'sent');
select public.cancel_link_request((select request_id from public.my_link_requests() where swimmer_name = 'Leo Santos'));
select tests.eq('a cancelled request is gone from the list',
  (select count(*) from public.my_link_requests()), 0);
select tests.ok('he asks again',
  public.request_link(tests.v('leo'), '2012-07-21', 'swimmer') ->> 'status' = 'sent');
reset role;
select set_config('request.jwt.claim.sub', tests.who('lkhead')::text, false);
set role authenticated;
select public.answer_link_request((select request_id from public.coach_link_requests() where swimmer_name = 'Leo Santos'), false);
select tests.fails('an answered request can''t be answered again',
  format('select public.answer_link_request(%L, true)',
    (select id from public.link_requests where swimmer_id = tests.v('leo') and status = 'declined')));
reset role;
select tests.eq('declined: no login is linked',
  (select count(*) from public.swimmers where id = tests.v('leo') and user_id is not null), 0);
select set_config('request.jwt.claim.sub', tests.who('lkkid')::text, false);
set role authenticated;
select tests.eq('he sees the decline',
  (select count(*) from public.my_link_requests() where status = 'declined'), 1);
select tests.ok('asks a third time',
  public.request_link(tests.v('leo'), '2012-07-21', 'swimmer') ->> 'status' = 'sent');
reset role;
select set_config('request.jwt.claim.sub', tests.who('lkhead')::text, false);
set role authenticated;
select public.answer_link_request((select request_id from public.coach_link_requests() where swimmer_name = 'Leo Santos'), true);
reset role;
select tests.eq('approved: Leo has his login',
  (select count(*) from public.swimmers where id = tests.v('leo') and user_id = tests.who('lkkid')), 1);

-- ===== The 24-hour limit =====
select set_config('request.jwt.claim.sub', tests.who('lknosy')::text, false);
set role authenticated;
select public.request_link(tests.v('leo'), ('2000-01-0' || n)::date, 'parent') from generate_series(1, 5) n;
select tests.fails('after 5 wrong birthdays the account waits',
  format('select public.request_link(%L, ''2012-07-21'', ''parent'')', tests.v('leo')));
reset role;
select tests.eq('no request was made', (select count(*) from public.link_requests where user_id = tests.who('lknosy')), 0);
set role authenticated;
select tests.eq('nobody can read the tries table',
  (select count(*) from (select 1 where has_table_privilege('authenticated', 'public.link_attempts', 'select')) x), 0);
reset role;
select set_config('request.jwt.claim.sub', '', false);

\echo All easier parent links tests passed.
