-- Checks the children's login rules (migration 76, 2026-12-06): under-13
-- swimmers get their login only through a parent.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up: an approved club with Kai (8) and Tia (16) =====
select tests.add_person(n) from unnest(array['chhead','chpar','chkid','chteen','chother','chkid2']) n;
select set_config('request.jwt.claim.sub', tests.who('chhead')::text, false);
set role authenticated;
select tests.set_v('chclub', public.register_club('Cebu Cuttlefish'));
insert into public.groups (club_id, name, level) values (tests.v('chclub'), 'CH Squad', 1);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
select tests.v('chclub'), n, 'Cruz', d, 'female', (select id from public.groups where name = 'CH Squad')
  from (values
    ('Kai', (((now() at time zone 'Asia/Manila')::date) - interval '8 years')::date),
    ('Tia', (((now() at time zone 'Asia/Manila')::date) - interval '16 years')::date),
    ('Bea', (((now() at time zone 'Asia/Manila')::date) - interval '13 years')::date),             -- 13 today
    ('Cy',  (((now() at time zone 'Asia/Manila')::date) - interval '13 years' + interval '1 day')::date) -- 13 tomorrow
  ) v(n, d);
select tests.set_v('kai', (select id from public.swimmers where first_name = 'Kai' and last_name = 'Cruz'));
select tests.set_v('tia', (select id from public.swimmers where first_name = 'Tia' and last_name = 'Cruz'));
select tests.set_v('bea', (select id from public.swimmers where first_name = 'Bea' and last_name = 'Cruz'));
select tests.set_v('cy',  (select id from public.swimmers where first_name = 'Cy' and last_name = 'Cruz'));
reset role;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_club(tests.v('chclub'));
reset role;

-- ===== The age line =====
select tests.eq('an 8-year-old needs a parent', public.needs_parent_for_login(tests.v('kai'))::int, 1);
select tests.eq('a 16-year-old does not', public.needs_parent_for_login(tests.v('tia'))::int, 0);
select tests.eq('turning 13 today does not', public.needs_parent_for_login(tests.v('bea'))::int, 0);
select tests.eq('turning 13 tomorrow still does', public.needs_parent_for_login(tests.v('cy'))::int, 1);

-- ===== Coaches =====
select set_config('request.jwt.claim.sub', tests.who('chhead')::text, false);
set role authenticated;
create temp table ch_codes (name text primary key, code text);
grant all on ch_codes to authenticated;
select tests.fails('a coach can''t make a login link for an under-13',
  format('select public.create_invite_code(%L, ''swimmer'', %L)', tests.v('chclub'), tests.v('kai')));
insert into ch_codes values
  ('teen', public.create_invite_code(tests.v('chclub'), 'swimmer', tests.v('tia'))),
  ('par',  public.create_invite_code(tests.v('chclub'), 'parent', tests.v('kai')));
reset role;
select tests.eq('a coach can still make one for a teenager', (select count(*) from ch_codes where name = 'teen'), 1);

-- A coach-made code for Kai from before this update stops working.
insert into public.invite_codes (club_id, role, swimmer_id, code, created_by)
values (tests.v('chclub'), 'swimmer', tests.v('kai'), 'OLDK-IDZZ', tests.who('chhead'));
select set_config('request.jwt.claim.sub', tests.who('chkid')::text, false);
set role authenticated;
select tests.fails('an old coach-made code for an under-13 is refused', 'select public.redeem_invite_code(''OLDKIDZZ'')');
reset role;

-- ===== Parents =====
select set_config('request.jwt.claim.sub', tests.who('chother')::text, false);
set role authenticated;
select tests.fails('someone who isn''t Kai''s parent can''t make his login',
  format('select public.create_invite_code(%L, ''swimmer'', %L)', tests.v('chclub'), tests.v('kai')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('chpar')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from ch_codes where name = 'par'));
select tests.fails('a parent can''t make parent links',
  format('select public.create_invite_code(%L, ''parent'', %L)', tests.v('chclub'), tests.v('kai')));
select tests.fails('a parent can''t make links for someone else''s child',
  format('select public.create_invite_code(%L, ''swimmer'', %L)', tests.v('chclub'), tests.v('tia')));
insert into ch_codes values ('kid', public.create_invite_code(tests.v('chclub'), 'swimmer', tests.v('kai')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('chkid')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from ch_codes where name = 'kid'));
reset role;
select tests.eq('Kai has his login from his parent',
  (select count(*) from public.swimmers where id = tests.v('kai') and user_id = tests.who('chkid')), 1);
select tests.eq('Kai''s login is a swimmer in the club',
  (select count(*) from public.club_members where club_id = tests.v('chclub') and user_id = tests.who('chkid') and role = 'swimmer'), 1);

select set_config('request.jwt.claim.sub', tests.who('chpar')::text, false);
set role authenticated;
select tests.fails('no second login link once Kai has one',
  format('select public.create_invite_code(%L, ''swimmer'', %L)', tests.v('chclub'), tests.v('kai')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('chteen')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from ch_codes where name = 'teen'));
reset role;
select tests.eq('Tia used the coach''s link', (select count(*) from public.swimmers where id = tests.v('tia') and user_id = tests.who('chteen')), 1);

-- ===== "Find my child's club" =====
select set_config('request.jwt.claim.sub', tests.who('chkid2')::text, false);
set role authenticated;
select tests.fails('an under-13 can''t ask to be linked as the swimmer',
  format('select public.request_link(%L, %L, ''swimmer'')', tests.v('cy'),
         (((now() at time zone 'Asia/Manila')::date) - interval '13 years' + interval '1 day')::date));
reset role;
select set_config('request.jwt.claim.sub', tests.who('chother')::text, false);
set role authenticated;
select tests.eq('a parent can still ask',
  (select count(*) from (select public.request_link(tests.v('cy'),
     (((now() at time zone 'Asia/Manila')::date) - interval '13 years' + interval '1 day')::date, 'parent') r) x
   where r->>'status' is distinct from 'wrong_birthday'), 1);
reset role;

-- A swimmer request sent before this update can't be approved for an under-13.
insert into public.link_requests (club_id, swimmer_id, user_id, role)
values (tests.v('chclub'), tests.v('cy'), tests.who('chkid2'), 'swimmer');
select set_config('request.jwt.claim.sub', tests.who('chhead')::text, false);
set role authenticated;
select tests.fails('an old swimmer request for an under-13 can''t be approved',
  format('select public.answer_link_request(%L, true)',
         (select id from public.link_requests where user_id = tests.who('chkid2') and swimmer_id = tests.v('cy'))));
reset role;

\echo 'All children login tests passed.'
