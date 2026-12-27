-- Checks the app owner's admin page: who can use it, what it lists, and
-- that plans and refunds do nothing until they are switched on.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['admhead', 'admpar', 'admnew']) n;
insert into public.clubs (name, status) values ('Admin Page Test Club', 'approved');
select tests.set_v('admclub', (select id from public.clubs where name = 'Admin Page Test Club'));
insert into public.club_members (club_id, user_id, role)
values (tests.v('admclub'), tests.who('admhead'), 'head_coach'),
       (tests.v('admclub'), tests.who('admpar'), 'parent');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('admclub'), 'Logged', 'Admintest', '2014-01-01', 'female');
select tests.set_v('admswimmer', (select id from public.swimmers where last_name = 'Admintest'));
update auth.users set last_sign_in_at = '2026-12-20 08:00+08' where id = tests.who('admhead');
insert into public.audit_log (club_id, actor_id, action, details, created_at) values
  (tests.v('admclub'), tests.who('admhead'), 'swimmer_moved_out',
   jsonb_build_object('swimmer_id', tests.v('admswimmer')), '2030-01-01 00:03+00'),
  (tests.v('admclub'), tests.who('admhead'), 'coach_permissions_changed',
   jsonb_build_object('coach', tests.who('admpar')), '2030-01-01 00:02+00'),
  -- Not an id, and no person: must not break the list.
  (tests.v('admclub'), null, 'odd_one', '{"swimmer_id": "nope", "to": 5}', '2030-01-01 00:01+00');
insert into public.club_payments (club_id, club_name, amount_cents, provider_ref)
values (tests.v('admclub'), 'Admin Page Test Club', 50000, 'test-1');
select tests.set_v('admpay', (select id from public.club_payments where provider_ref = 'test-1'));

-- ===== Nobody but the app owner =====
create function pg_temp.all_blocked(p_who text) returns void language plpgsql as $$
declare f text;
begin
  foreach f in array array[
    'select * from public.admin_people()',
    'select * from public.admin_changes(now())',
    'select public.admin_plans()',
    format('select public.admin_log_password_reset(%L)', tests.who('admpar')),
    format('select public.admin_set_club_plan(%L, ''paid'')', tests.v('admclub')),
    format('select public.admin_request_refund(%L, 100, ''x'')', tests.v('admpay')),
    'select * from public.app_switches',
    'update public.app_switches set is_on = true',
    'select * from public.club_payments',
    'insert into public.club_payments (club_name, amount_cents, provider_ref) values (''x'', 1, ''x'')',
    'select * from public.club_refunds',
    'select public.plans_on()'
  ] loop
    perform tests.fails(p_who || ': ' || f, f);
  end loop;
end $$;
grant execute on function pg_temp.all_blocked(text) to authenticated, anon;

select set_config('request.jwt.claim.sub', tests.who('admhead')::text, false);
set role authenticated;
select pg_temp.all_blocked('head coach');
select set_config('request.jwt.claim.sub', tests.who('admpar')::text, false);
select pg_temp.all_blocked('parent');
select set_config('request.jwt.claim.sub', '', false);
select pg_temp.all_blocked('no login');
reset role;
set role anon;
select pg_temp.all_blocked('signed out');
reset role;

-- ===== The app owner =====
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
select tests.set_v('n_users', null);
create temp table n_users as select count(*) as n from auth.users;
grant select on n_users to authenticated;
set role authenticated;
select tests.eq('everyone with a login is listed once',
  (select count(distinct user_id) from public.admin_people()), (select n from n_users));
select tests.eq('no one is listed twice',
  (select count(*) from public.admin_people()), (select n from n_users));
select tests.eq('role, club and last sign-in',
  (select count(*) from public.admin_people()
    where user_id = tests.who('admhead') and email = 'admhead@example.com'
      and clubs -> 0 ->> 'role' = 'head_coach' and clubs -> 0 ->> 'name' = 'Admin Page Test Club'
      and last_sign_in_at = '2026-12-20 08:00+08' and not is_owner), 1);
select tests.eq('someone in no club, who never signed in',
  (select count(*) from public.admin_people()
    where user_id = tests.who('admnew') and clubs = '[]' and last_sign_in_at is null), 1);
select tests.eq('the owner is marked', (select count(*) from public.admin_people() where is_owner), 1);

-- The log.
select tests.eq('names the swimmer, the coach and the club',
  (select count(*) from public.admin_changes('2030-01-02') where place = 'Admin Page Test Club'
      and actor = 'Admhead' and not by_me
      and ((action = 'swimmer_moved_out' and about = 'Logged Admintest')
        or (action = 'coach_permissions_changed' and about = 'Admpar'))), 2);
select tests.eq('an odd line still shows',
  (select count(*) from public.admin_changes('2030-01-02') where action = 'odd_one' and about is null), 1);
select tests.eq('newest first, one page at a time',
  (select count(*) from public.admin_changes('2030-01-02', false, 1, 1)
    where action = 'coach_permissions_changed'), 1);
select tests.eq('nothing newer than when the page was opened',
  (select count(*) from public.admin_changes('2030-01-01 00:01:30+00', false, 0, 200)
    where action in ('swimmer_moved_out', 'coach_permissions_changed') and happened_at > '2029-01-01'), 0);

select public.admin_log_password_reset(tests.who('admpar'));
select tests.eq('the password email is in my own changes',
  (select count(*) from public.admin_changes(now(), true, 0, 200)
    where action = 'password_reset_sent' and by_me and about = 'Admpar'), 1);
select tests.eq('"mine" shows only mine',
  (select count(*) from public.admin_changes('2030-01-02', true, 0, 200) where not by_me), 0);

-- ===== Plans and refunds: off =====
select tests.eq('off, and says nothing else',
  (select count(*) from (select public.admin_plans() as p) x where p = '{"on": false}'), 1);
select tests.fails('no plan change while off',
  format('select public.admin_set_club_plan(%L, ''paid'')', tests.v('admclub')));
select tests.fails('no refund while off',
  format('select public.admin_request_refund(%L, 100, ''x'')', tests.v('admpay')));
select tests.fails('not even the owner flips the switch from the app',
  'update public.app_switches set is_on = true');
reset role;
select tests.eq('every club is still free', (select count(*) from public.clubs where plan <> 'free'), 0);

-- ===== Switched on =====
update public.app_switches set is_on = true where name = 'plans';
set role authenticated;
select public.admin_set_club_plan(tests.v('admclub'), 'paid');
select tests.eq('the plan changed',
  (select count(*) from public.clubs where id = tests.v('admclub') and plan = 'paid'), 1);
select tests.fails('not more than was paid',
  format('select public.admin_request_refund(%L, 50001, ''x'')', tests.v('admpay')));
select tests.fails('not less than nothing',
  format('select public.admin_request_refund(%L, -5, ''x'')', tests.v('admpay')));
select tests.fails('a reason is needed',
  format('select public.admin_request_refund(%L, 5, ''  '')', tests.v('admpay')));
select public.admin_request_refund(tests.v('admpay'), 30000, 'Left early');
select tests.fails('two refunds can''t add up to more than was paid',
  format('select public.admin_request_refund(%L, 30000, ''again'')', tests.v('admpay')));
select tests.eq('the page shows what was given back',
  (select (public.admin_plans() -> 'payments' -> 0 ->> 'refund_cents')::bigint), 30000);
select tests.eq('both are in the log',
  (select count(*) from public.admin_changes(now(), true, 0, 200)
    where action in ('club_plan_changed', 'refund_requested')), 2);
-- Still nobody else.
select set_config('request.jwt.claim.sub', tests.who('admhead')::text, false);
select pg_temp.all_blocked('head coach, switched on');
reset role;

-- Payments outlive the club.
delete from public.swimmers where club_id = tests.v('admclub');
delete from public.clubs where id = tests.v('admclub');
select tests.eq('the payment stays when the club goes',
  (select count(*) from public.club_payments where id = tests.v('admpay') and club_id is null), 1);
delete from public.club_refunds;
delete from public.club_payments;
update public.app_switches set is_on = false;
