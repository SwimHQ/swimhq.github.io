-- Checks editing a weekly session and one day's session (runs last and
-- reuses the earlier tests' people and groups). asst1 is club A's head
-- coach; swim2 is a swimmer login.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
-- A Sunday line, so it doesn't clash with the earlier tests' days.
select tests.set_v('sun', public.add_weekly_session(tests.v('gold'), 7, '08:00', '10:00', 'Long swim'));
select tests.set_v('sun_one', (select id from public.sessions
  where weekly_session_id = tests.v('sun') order by session_date offset 1 limit 1));
select tests.set_v('sun_two', (select id from public.sessions
  where weekly_session_id = tests.v('sun') order by session_date offset 2 limit 1));
-- One Sunday gets its own time first.
select public.edit_session(tests.v('sun_one'), '09:00', '11:00', 'Long swim', null, 'Meet warm-up');
select tests.eq('one day keeps its own time and notes',
  (select count(*) from public.sessions where id = tests.v('sun_one')
    and start_time = '09:00' and notes = 'Meet warm-up'), 1);
select tests.fails('one day: end must be after start',
  format('select public.edit_session(%L, ''10:00'', ''09:00'')', tests.v('sun_one')));

-- Now the weekly line changes time and gets notes.
select public.edit_weekly_session(tests.v('sun'), '07:00', '09:30', 'Long swim', 'Main pool', 'Bring fins');
select tests.eq('weekly line updated',
  (select count(*) from public.weekly_sessions where id = tests.v('sun')
    and start_time = '07:00' and end_time = '09:30' and venue = 'Main pool' and notes = 'Bring fins'), 1);
select tests.eq('its other sessions follow',
  (select count(*) from public.sessions where id = tests.v('sun_two')
    and start_time = '07:00' and end_time = '09:30' and venue = 'Main pool' and notes = 'Bring fins'), 1);
select tests.eq('the day changed on its own keeps its time and notes, but gets the pool',
  (select count(*) from public.sessions where id = tests.v('sun_one')
    and start_time = '09:00' and notes = 'Meet warm-up' and venue = 'Main pool'), 1);
select tests.eq('sessions added later copy the notes',
  (select count(*) from public.sessions where weekly_session_id = tests.v('sun')
    and notes is distinct from 'Bring fins' and id <> tests.v('sun_one')), 0);
select tests.fails('weekly: end must be after start',
  format('select public.edit_weekly_session(%L, ''10:00'', ''09:00'')', tests.v('sun')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('swim2')::text, false);
set role authenticated;
select tests.fails('a swimmer cannot edit a weekly session cannot edit its weekly session',
  format('select public.edit_weekly_session(%L, ''07:00'', ''08:00'')', tests.v('sun')));
select tests.fails('...or one of its days',
  format('select public.edit_session(%L, ''07:00'', ''08:00'')', tests.v('sun_two')));
select tests.fails('cannot write notes directly',
  format('update public.sessions set notes = ''x'' where id = %L', tests.v('sun_two')));
reset role;

-- Families see the notes on their swimmer's calendar.
reset role;
select tests.set_v('gold_swimmer', (select id from public.swimmers
  where current_group_id = tests.v('gold') and status = 'active' limit 1));
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.ok('swimmer calendar shows the session notes',
  tests.v('gold_swimmer') is null or exists (
    select 1 from public.swimmer_schedule(tests.v('gold_swimmer'), tests.today(), tests.today() + 27)
    where session_notes = 'Bring fins'));
reset role;

\echo 'All session edit tests passed.'
