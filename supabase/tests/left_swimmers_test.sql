-- Checks what a swimmer who left the club can still see (runs last).
-- In club A asst1 is head coach. Ben (login swim2) is in Gold and has a
-- time. Eva (no login) is a teammate.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Before leaving, Ben sees the club =====
select set_config('request.jwt.claim.sub', tests.who('swim2')::text, false);
set role authenticated;
select tests.ok('Ben sees teammates while in the club',
  (select count(*) from public.swimmers where club_id = tests.v('clubA') and id <> tests.v('ben')) > 0);
select tests.ok('Ben sees the groups while in the club',
  (select count(*) from public.groups where club_id = tests.v('clubA')) > 0);
reset role;

-- ===== The head coach marks Ben as left =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.mark_swimmer_left(tests.v('ben'));
reset role;

-- ===== Ben after leaving =====
select set_config('request.jwt.claim.sub', tests.who('swim2')::text, false);
set role authenticated;
select tests.eq('Ben still sees his own record',
  (select count(*) from public.swimmers where id = tests.v('ben')), 1);
select tests.eq('Ben can''t see teammates any more',
  (select count(*) from public.swimmers where id <> tests.v('ben')), 0);
select tests.ok('Ben still sees his own times',
  (select count(*) from public.swim_results where swimmer_id = tests.v('ben')) > 0);
select tests.eq('Ben can''t see teammates'' times',
  (select count(*) from public.swim_results where swimmer_id <> tests.v('ben')), 0);
select tests.eq('Ben still sees the club''s name',
  (select count(*) from public.clubs where id = tests.v('clubA')), 1);
select tests.eq('Ben still has the club on his home screen',
  (select count(*) from public.club_members where user_id = tests.who('swim2')), 1);
select tests.eq('Ben can''t see the groups', (select count(*) from public.groups), 0);
select tests.eq('Ben can''t see the training sessions', (select count(*) from public.sessions), 0);
select tests.eq('Ben can''t see the events', (select count(*) from public.events), 0);
select tests.eq('Ben can''t see who the coaches are',
  (select count(*) from public.club_members where user_id <> tests.who('swim2')), 0);
select tests.eq('Ben can''t see the coaches'' profiles',
  (select count(*) from public.profiles where id <> tests.who('swim2')), 0);
reset role;

-- ===== The coaches are not affected =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.ok('coaches still see the club''s swimmers',
  (select count(*) from public.swimmers where club_id = tests.v('clubA')) > 0);
select tests.eq('coaches still see Ben''s record', (select count(*) from public.swimmers where id = tests.v('ben')), 1);
reset role;

\echo 'All left swimmer tests passed.'
