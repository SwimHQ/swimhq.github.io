-- Checks the 2026-12-04 server checks update: only the head coach can
-- ask whether someone is a coach of the club, a new group's creator
-- can't be faked, and the live-database report passes.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.set_v('chkHead', (select user_id from public.club_members
  where club_id = tests.v('clubA') and role = 'head_coach'));
select tests.set_v('chkAsst', (select user_id from public.club_members
  where club_id = tests.v('clubA') and role = 'assistant_coach' limit 1));

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.fails('a signed-in stranger can''t ask who coaches a club',
  format('select public.is_coach_in_club(%L, %L)', tests.v('clubA'), tests.v('chkAsst')));
select tests.eq('the stranger gets "no" from the assignment check',
  (select count(*) from (select 1 where public.can_assign_group_coach(tests.v('clubA'), tests.v('chkAsst'))) x), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.v('chkHead')::text, false);
set role authenticated;
select tests.eq('the head coach can still check an assistant',
  (select count(*) from (select 1 where public.can_assign_group_coach(tests.v('clubA'), tests.v('chkAsst'))) x), 1);
insert into public.groups (club_id, name, level, created_by)
values (tests.v('clubA'), 'Server check group', 9, tests.who('stranger'));
select tests.eq('a new group is always marked as made by whoever made it',
  (select count(*) from public.groups
    where club_id = tests.v('clubA') and name = 'Server check group' and created_by = tests.v('chkHead')), 1);
reset role;
select set_config('request.jwt.claim.sub', '', false);
delete from public.groups where club_id = tests.v('clubA') and name = 'Server check group';

select tests.eq('the live database report finds nothing to fix',
  (select count(*) from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relrowsecurity), 0);

\echo All server checks tests passed.
