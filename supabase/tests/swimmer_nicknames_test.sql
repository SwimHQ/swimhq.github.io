-- Checks that coaches can set a swimmer's nickname, families can read it,
-- and nobody else can change it.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['nickpar']) n;
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubA'), 'Ramon', 'Nicktest', '2014-05-01', 'male')
returning tests.set_v('nickkid', id);
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubA'), tests.v('nickkid'), tests.who('nickpar'));

-- ===== The head coach sets it =====
select set_config('request.jwt.claim.sub',
  (select user_id::text from public.club_members
    where club_id = tests.v('clubA') and role = 'head_coach'), false);
set role authenticated;
update public.swimmers set nickname = 'Monch' where id = tests.v('nickkid');
select tests.fails('a nickname can''t be blank',
  format('update public.swimmers set nickname = ''  '' where id = %L', tests.v('nickkid')));
select tests.fails('a nickname can''t be longer than 30 letters',
  format('update public.swimmers set nickname = repeat(''a'', 31) where id = %L', tests.v('nickkid')));
reset role;
select tests.eq('the coach set the nickname',
  (select count(*) from public.swimmers where id = tests.v('nickkid') and nickname = 'Monch'), 1);

-- ===== The parent reads it but can't change it =====
select set_config('request.jwt.claim.sub', tests.who('nickpar')::text, false);
set role authenticated;
select tests.eq('the parent sees the nickname',
  (select count(*) from public.swimmers where id = tests.v('nickkid') and nickname = 'Monch'), 1);
-- A direct edit is quietly ignored (row rules give them no rows to change).
update public.swimmers set nickname = 'Hacked' where id = tests.v('nickkid');
select public.update_child_details(tests.v('nickkid'), 'Ramon', 'Nicktest', '2014-05-01');
reset role;

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.eq('a stranger sees nothing',
  (select count(*) from public.swimmers where id = tests.v('nickkid')), 0);
update public.swimmers set nickname = 'Hacked' where id = tests.v('nickkid');
reset role;
select tests.eq('only the coach''s nickname stays',
  (select count(*) from public.swimmers where id = tests.v('nickkid') and nickname = 'Monch'), 1);

-- ===== The coach removes it =====
select set_config('request.jwt.claim.sub',
  (select user_id::text from public.club_members
    where club_id = tests.v('clubA') and role = 'head_coach'), false);
set role authenticated;
update public.swimmers set nickname = null where id = tests.v('nickkid');
reset role;
select tests.eq('the coach removed the nickname',
  (select count(*) from public.swimmers where id = tests.v('nickkid') and nickname is null), 1);
\echo All nickname tests passed.
