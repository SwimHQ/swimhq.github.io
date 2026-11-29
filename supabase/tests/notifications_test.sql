-- Checks the notifications (runs last and reuses the people, clubs and
-- helpers of the earlier tests).
-- At this point in club A: asst1 is head coach. Kim (login kid, parent
-- mom) and Cara (no login) are in Silver. Eva (no login) is in Gold.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

delete from public.notifications;

-- ===== The head coach changes Silver's training =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.set_v('silver_line', public.add_weekly_session(tests.v('silver'), 3, '17:00', '19:00'));
reset role;
select tests.eq('Kim and her mom hear about the new weekly session',
  (select count(*) from public.notifications where kind = 'session_added' and data -> 'items' -> 0 ->> 'weekly' = 'true'
     and user_id in (tests.who('kid'), tests.who('mom'))), 2);
select tests.eq('the coach is not told about their own change',
  (select count(*) from public.notifications where user_id = tests.who('asst1')), 0);
select tests.eq('nobody outside Silver is told',
  (select count(*) from public.notifications where user_id not in (tests.who('kid'), tests.who('mom'))), 0);

select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.add_rest_days(tests.v('clubA'), array[tests.v('silver')], tests.today(), tests.today() + 20, 'break', 'Christmas break');
reset role;
select tests.eq('a break is ONE notification per person, not one per session',
  (select count(*) from public.notifications where kind = 'session_cancelled' and user_id = tests.who('mom')), 1);
select tests.ok('it says how many sessions and why',
  (select title like '% training sessions cancelled' and body like 'Silver: % (Christmas break)'
     from public.notifications where kind = 'session_cancelled' and user_id = tests.who('mom')));
select tests.eq('it lists every cancelled Silver session once',
  (select jsonb_array_length(data -> 'items') from public.notifications
    where kind = 'session_cancelled' and user_id = tests.who('mom')),
  (select count(*) from public.sessions where group_id = tests.v('silver') and status = 'cancelled'
      and rest_day_id is not null and session_date >= tests.today()));

select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.add_one_off_session(array[tests.v('silver')], tests.today() + 25, '06:00', '07:30', p_venue => 'Main pool');
reset role;
select tests.ok('an extra session says when and where',
  (select title = 'Extra training session' and body like 'Silver: %, 6:00 AM at Main pool'
     from public.notifications where kind = 'session_added' and user_id = tests.who('kid')
     order by id desc limit 1));

-- ===== New times =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.save_swim_result(null, tests.v('kim'), 'scm', 'free', 50, 4000, 'Notif meet', tests.today() - 1);
reset role;
select tests.ok('Kim hears about her new time',
  (select title = 'Kim: new results' and body like '1 new time from Notif meet%'
     from public.notifications where kind = 'results' and user_id = tests.who('kid')));
select tests.eq('her mom does too',
  (select count(*) from public.notifications where kind = 'results' and user_id = tests.who('mom')), 1);

-- ===== Each person sees only their own =====
select set_config('request.jwt.claim.sub', tests.who('mom')::text, false);
set role authenticated;
select tests.eq('mom sees only hers', (select count(*) from public.notifications where user_id <> tests.who('mom')), 0);
select tests.eq('unread count', public.unread_notifications_count(),
  (select count(*) from public.notifications));
select tests.fails('the app can''t write notifications',
  'update public.notifications set read_at = now()');
select tests.fails('the app can''t add notifications',
  format('select public.notify_person(%L, %L, ''results'', ''x'', ''{}''::jsonb)', tests.who('mom'), tests.v('clubA')));
select public.mark_notifications_read((select array_agg(id) from (select id from public.notifications order by id limit 1) x));
select tests.eq('one marked read', public.unread_notifications_count(), (select count(*) from public.notifications) - 1);
select public.mark_notifications_read();
select tests.eq('all marked read', public.unread_notifications_count(), 0);

-- ===== Devices and push =====
select tests.fails('the app can''t read the push keys', 'select count(*) from public.push_keys');
select tests.fails('the app can''t take the push list', 'select count(*) from public.claim_push_batch()');
select tests.fails('only real push addresses',
  'select public.save_push_subscription(''http://x'', ''k'', ''a'')');
select public.save_push_subscription('https://push.example/mom', 'key1', 'auth1', 'Test phone');
select tests.eq('mom''s phone is saved', (select count(*) from public.push_subscriptions), 1);
select tests.ok('no push key until the function runs', public.push_public_key() is null);
reset role;
select set_config('request.jwt.claim.sub', tests.who('kid')::text, false);
set role authenticated;
select tests.eq('kid can''t see mom''s phone', (select count(*) from public.push_subscriptions), 0);
select public.remove_push_subscription('https://push.example/mom');
reset role;
select tests.eq('kid can''t remove mom''s phone', (select count(*) from public.push_subscriptions), 1);

-- The send-push function runs as the service role.
set role service_role;
select public.set_push_keys('PUB', 'PRIV');
select public.set_push_keys('OTHER', 'OTHER');
create temp table keys_seen as select * from public.get_push_keys();
create temp table claimed1 as select * from public.claim_push_batch(500);
create temp table claimed2 as select * from public.claim_push_batch(500);
select public.remove_dead_push_subscriptions(array['https://push.example/mom']);
reset role;
select tests.ok('keys are made once', (select public_key = 'PUB' from keys_seen));
select tests.eq('pushes go to mom''s phone only', (select count(*) from claimed1 where devices is not null),
  (select count(*) from public.notifications where user_id = tests.who('mom')));
select tests.ok('each push has a title, text and the phone',
  (select bool_and(title <> '' and body <> '' and devices -> 0 ->> 'endpoint' = 'https://push.example/mom') from claimed1 where devices is not null));
select tests.eq('everyone else''s are marked done', (select count(*) from claimed1 where devices is null),
  (select count(*) from public.notifications where user_id <> tests.who('mom')));
select tests.eq('nothing is pushed twice', (select count(*) from claimed2), 0);
select tests.eq('dead phones are forgotten', (select count(*) from public.push_subscriptions), 0);

select set_config('request.jwt.claim.sub', tests.who('mom')::text, false);
set role authenticated;
select tests.ok('the app can read the public key', public.push_public_key() = 'PUB');
reset role;

-- After a push went out, the next change makes a new notification.
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.remove_rest_day((select id from public.rest_days where title = 'Christmas break'));
reset role;
select tests.eq('training back on is one notification per person',
  (select count(*) from public.notifications where kind = 'session_restored' and user_id = tests.who('mom')), 1);

\echo 'All notification tests passed.'
