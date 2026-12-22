-- Checks changing every group's schedule for one day. Reuses the earlier
-- tests' people and groups: asst1 is club A's head coach; hc1 is an
-- assistant. Everything it does is undone at the end, so
-- the tests after it are not affected.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;
\set day '(tests.today() + 31)'

-- Known starting point: Gold PM + a "some swimmers" AM; Silver nothing.
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
delete from public.rest_days where club_id = tests.v('clubA');
delete from public.sessions where club_id = tests.v('clubA') and session_date = :day;
delete from public.weekly_sessions where club_id = tests.v('clubA')
  and weekday = extract(isodow from :day);
set role authenticated;
select tests.set_v('cd_pm', public.add_weekly_session(tests.v('gold'), extract(isodow from :day)::int, '16:30', '19:00', 'PM', 'Main pool'));
reset role;
create function tests.cd(p_line text) returns uuid language sql stable security definer as $$
  select id from public.sessions where weekly_session_id = tests.v(p_line) and session_date = tests.today() + 31
$$;
create function tests.cd_plan(p_sessions jsonb, p_group text default 'gold', p_cancel jsonb default '[]') returns jsonb
language sql stable as $$
  select jsonb_build_array(jsonb_build_object('group_id', tests.v(p_group), 'cancel', p_cancel, 'sessions', p_sessions))
$$;
grant execute on function tests.cd(text), tests.cd_plan(jsonb, text, jsonb) to authenticated;
-- Someone in Gold and someone in Silver to tell.
select tests.add_person('goldie');
select tests.add_person('silvie');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, user_id)
values (tests.v('clubA'), 'Goldie', 'Day', '2012-01-01', 'female', tests.v('gold'), tests.who('goldie')),
       (tests.v('clubA'), 'Silvie', 'Day', '2012-01-01', 'female', tests.v('silver'), tests.who('silvie'));
delete from public.notifications;

-- ===== Different times per group, saved in one go =====
set role authenticated;
select tests.eq('two sessions changed', public.set_day_schedule(tests.v('clubA'), :day,
  tests.cd_plan(jsonb_build_array(jsonb_build_object('id', tests.cd('cd_pm'), 'start', '07:00', 'end', '09:00', 'label', 'PM', 'venue', 'Rizal')))
  || tests.cd_plan('[{"start":"09:00","end":"10:30","venue":"Rizal"}]', 'silver'), 'Holiday'), 2);
reset role;
select tests.eq('Gold''s own session has the new time and pool', (select count(*) from public.sessions
  where id = tests.cd('cd_pm') and start_time = '07:00' and end_time = '09:00' and venue = 'Rizal'), 1);
select tests.eq('Silver got a session', (select count(*) from public.sessions
  where group_id = tests.v('silver') and session_date = :day and start_time = '09:00' and added_by_day_change), 1);
select tests.eq('the weekly schedule stays', (select count(*) from public.weekly_sessions
  where id = tests.v('cd_pm') and start_time = '16:30' and venue = 'Main pool'), 1);
select tests.eq('...and so does the next week', (select count(*) from public.sessions
  where weekly_session_id = tests.v('cd_pm') and session_date = :day + 7 and start_time = '16:30'), 1);
select tests.eq('one alert each, none of the older kinds',
  (select count(*) from public.notifications where user_id = tests.who('goldie') and kind = 'schedule_changed')
  + (select count(*) from public.notifications where kind <> 'schedule_changed'), 1);
select tests.ok('Gold hears Gold''s time only', (select body = 'Gold: 7:00 AM to 9:00 AM at Rizal (Holiday)'
  from public.notifications where user_id = tests.who('goldie')));
select tests.ok('Silver hears Silver''s time only', (select body = 'Silver: 9:00 AM to 10:30 AM at Rizal (Holiday)'
  from public.notifications where user_id = tests.who('silvie')));
select tests.eq('the coach who did it is not told',
  (select count(*) from public.notifications where user_id = tests.who('asst1')), 0);

-- ===== Rules =====
set role authenticated;
select tests.eq('saving the same again changes nothing', public.set_day_schedule(tests.v('clubA'), :day,
  tests.cd_plan(jsonb_build_array(jsonb_build_object('id', tests.cd('cd_pm'), 'start', '07:00', 'end', '09:00', 'label', 'PM', 'venue', 'Rizal')))), 0);
select tests.fails('end must be after start', format('select public.set_day_schedule(%L, %L, %L)',
  tests.v('clubA'), :day, tests.cd_plan('[{"start":"10:00","end":"09:00"}]')));
select tests.fails('no past days', format('select public.set_day_schedule(%L, %L, %L)',
  tests.v('clubA'), tests.today() - 1, tests.cd_plan('[{"start":"08:00","end":"09:00"}]')));
select tests.fails('not further than the sessions are made', format('select public.set_day_schedule(%L, %L, %L)',
  tests.v('clubA'), tests.today() + 91, tests.cd_plan('[{"start":"08:00","end":"09:00"}]')));
select tests.fails('a session of another group is refused', format('select public.set_day_schedule(%L, %L, %L)',
  tests.v('clubA'), :day, tests.cd_plan('[]', 'silver', jsonb_build_array(tests.cd('cd_pm')))));
reset role;
select set_config('request.jwt.claim.sub', tests.who('goldie')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t change a day', format('select public.set_day_schedule(%L, %L, %L)',
  tests.v('clubA'), :day, tests.cd_plan('[{"start":"08:00","end":"09:00"}]')));
select tests.fails('...or put it back', format('select public.reset_day_schedule(%L, %L, array[%L]::uuid[])',
  tests.v('clubA'), :day, tests.v('gold')));
select tests.fails('the alert function is not callable from the app',
  format('select public.notify_day_change(%L, %L, ''{}'', ''{}'', ''{}'', null)', tests.v('clubA'), :day));
reset role;

-- ===== All or nothing =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.fails('one bad group stops everything', format('select public.set_day_schedule(%L, %L, %L)',
  tests.v('clubA'), :day, tests.cd_plan('[{"start":"05:00","end":"06:00"}]')
    || tests.cd_plan('[{"start":"06:00","end":"05:00"}]', 'silver')));
reset role;
select tests.eq('...so Gold got nothing extra', (select count(*) from public.sessions
  where group_id = tests.v('gold') and session_date = :day), 1);

-- ===== No training, then back to usual =====
delete from public.notifications;
set role authenticated;
select tests.eq('no training for Gold', public.set_day_schedule(tests.v('clubA'), :day,
  tests.cd_plan('[]', 'gold', jsonb_build_array(tests.cd('cd_pm'))), 'Pool closed'), 1);
reset role;
select tests.ok('families are told there is none', (select body = 'Gold: no training (Pool closed)'
  from public.notifications where user_id = tests.who('goldie')));
select tests.eq('Silver is not bothered',
  (select count(*) from public.notifications where user_id = tests.who('silvie')), 0);
delete from public.notifications;
set role authenticated;
select tests.eq('back to usual, quietly', public.reset_day_schedule(tests.v('clubA'), :day,
  array[tests.v('gold'), tests.v('silver')], false), 2);
reset role;
select tests.eq('Gold has its first time and pool again', (select count(*) from public.sessions
  where id = tests.cd('cd_pm') and status = 'scheduled' and start_time = '16:30' and end_time = '19:00'
    and venue = 'Main pool' and cancel_reason is null and before_day_change is null), 1);
select tests.eq('Silver''s added session is gone', (select count(*) from public.sessions
  where group_id = tests.v('silver') and session_date = :day), 0);
select tests.eq('quiet means no alerts', (select count(*) from public.notifications), 0);

-- ===== Training on a rest day =====
set role authenticated;
select public.add_rest_days(tests.v('clubA'), null, :day, :day, 'rest_day', 'Rizal Day');
select public.set_day_schedule(tests.v('clubA'), :day, tests.cd_plan(jsonb_build_array(
  jsonb_build_object('id', tests.cd('cd_pm'), 'start', '08:00', 'end', '09:00'))), null, false);
select tests.eq('a rest day session can be brought back', (select count(*) from public.sessions
  where id = tests.cd('cd_pm') and status = 'scheduled' and rest_day_id is null), 1);
select public.reset_day_schedule(tests.v('clubA'), :day, array[tests.v('gold')], false);
select tests.eq('back to usual = off for the rest day', (select count(*) from public.sessions
  where id = tests.cd('cd_pm') and status = 'cancelled' and rest_day_id is not null and start_time = '16:30'), 1);
reset role;

-- ===== Other schedule alerts still go out =====
delete from public.notifications;
set role authenticated;
select public.add_one_off_session(array[tests.v('silver')], :day + 1, '10:00', '11:00');
reset role;
select tests.eq('a one-off still sends its own alert',
  (select count(*) from public.notifications where user_id = tests.who('silvie') and kind = 'session_added'), 1);

-- ===== Attendance already taken =====
set role authenticated;
select public.set_day_schedule(tests.v('clubA'), tests.today(),
  tests.cd_plan('[{"start":"04:00","end":"04:30","label":"Marked"}]', 'silver'), null, false);
reset role;
insert into public.attendance (club_id, session_id, swimmer_id, status, marked_by)
select tests.v('clubA'), s.id, w.id, 'present', tests.who('asst1')
  from public.sessions s, public.swimmers w
 where s.label = 'Marked' and w.user_id = tests.who('silvie');
set role authenticated;
select tests.fails('a session with attendance can''t be taken away', format(
  'select public.set_day_schedule(%L, %L, %L)', tests.v('clubA'), tests.today(),
  tests.cd_plan('[]', 'silver', (select jsonb_agg(id) from public.sessions where label = 'Marked'))));
reset role;

rollback;

\echo 'All change-a-day tests passed.'
