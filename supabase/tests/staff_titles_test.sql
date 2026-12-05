-- Checks Coach / Secretary / Both on staff cards (2026-12-05).
-- Runs after the dues tests (uses their club and people).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select set_config('tests.sec_member',
  (select id from public.club_members where user_id = tests.who('dusec') and club_id = tests.v('duclub'))::text, false);

select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.fails('an assistant can''t change titles',
  format('select public.set_staff_title(%L, ''secretary'')', current_setting('tests.sec_member')));
select tests.fails('nobody can change the column straight',
  format('update public.club_members set shows_as_coach = false where id = %L returning 1/0', current_setting('tests.sec_member')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select tests.fails('only coach / secretary / both',
  format('select public.set_staff_title(%L, ''boss'')', current_setting('tests.sec_member')));
select tests.fails('no more Both',
  format('select public.set_staff_title(%L, ''both'')', current_setting('tests.sec_member')));
select public.set_coach_secretary(current_setting('tests.sec_member')::uuid, false);
select public.set_staff_title(current_setting('tests.sec_member')::uuid, 'secretary');
select tests.eq('Secretary label does not turn dues on',
  (select count(*) from public.club_members where id = current_setting('tests.sec_member')::uuid
     and not is_secretary and not shows_as_coach), 1);
select public.set_coach_secretary(current_setting('tests.sec_member')::uuid, true);
select tests.eq('dues switch on keeps the Secretary label',
  (select count(*) from public.club_members where id = current_setting('tests.sec_member')::uuid
     and is_secretary and not shows_as_coach), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.eq('dues switch on: can manage dues',
  (select count(*) from (select public.can_manage_dues(tests.v('duclub')) x) y where x), 1);
select tests.eq('and still counts as a coach (same access)',
  (select count(*) from (select public.is_coach(tests.v('duclub')) x) y where x), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select public.set_staff_title(current_setting('tests.sec_member')::uuid, 'coach');
select tests.eq('Assistant coach label keeps dues on',
  (select count(*) from public.club_members where id = current_setting('tests.sec_member')::uuid
     and is_secretary and shows_as_coach), 1);
reset role;

\echo All staff title tests passed.
