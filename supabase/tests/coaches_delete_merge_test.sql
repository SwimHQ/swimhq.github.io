-- Checks the "Can delete and merge swimmers" coach permission and that a
-- merge moves everything (runs last; in club A asst1 is head coach and
-- hc1 an assistant).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- The duplicate swimmers test just re-ran the older merge.
\i supabase/migrations/20261210000084_coaches_delete_merge_swimmers.sql

-- Two records of one girl, typed with different spellings.
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubA'), 'Leah', 'Cruz', '2012-04-05', 'female'),
       (tests.v('clubA'), 'Lea', 'Cruz', '2012-04-05', 'female'),
       (tests.v('clubA'), 'Temp', 'Person', '2013-01-01', 'male');
select tests.set_v('mk', (select id from public.swimmers where first_name = 'Leah' and last_name = 'Cruz'));
select tests.set_v('mc', (select id from public.swimmers where first_name = 'Lea' and last_name = 'Cruz'));
select tests.set_v('tmp', (select id from public.swimmers where first_name = 'Temp' and last_name = 'Person'));
select tests.set_v('s1', (select id from public.sessions where club_id = tests.v('clubA') order by id limit 1));
select tests.set_v('s2', (select id from public.sessions where club_id = tests.v('clubA') order by id offset 1 limit 1));
select tests.set_v('ev', (select id from public.events where club_id = tests.v('clubA') order by id limit 1));
select tests.set_v('hc1m', (select id from public.club_members where club_id = tests.v('clubA') and user_id = tests.who('hc1') and role = 'assistant_coach'));

-- Both marked at s1 (kept record's mark wins), only the copy at s2.
insert into public.attendance (club_id, session_id, swimmer_id, status)
values (tests.v('clubA'), tests.v('s1'), tests.v('mk'), 'present'),
       (tests.v('clubA'), tests.v('s1'), tests.v('mc'), 'absent'),
       (tests.v('clubA'), tests.v('s2'), tests.v('mc'), 'late');
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
values (tests.v('clubA'), tests.v('mc'), 'lcm', 'free', 50, 3300, 'Meet M', current_date - 5, 'manual');
insert into public.unofficial_times (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date)
values (tests.v('clubA'), tests.v('mc'), 'scm', 'free', 50, 3200, 'Fun meet', current_date - 4);
insert into public.event_swimmers (event_id, club_id, swimmer_id) values (tests.v('ev'), tests.v('clubA'), tests.v('mc'));
insert into public.dues_payments (swimmer_id, club_id, month)
values (tests.v('mc'), tests.v('clubA'), date_trunc('month', current_date)::date);
insert into public.parent_links (club_id, swimmer_id, parent_user_id) values (tests.v('clubA'), tests.v('mc'), tests.who('par1'));

-- ===== Without the switch, an assistant can't =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('assistant has no permission yet', public.can_delete_swimmers(tests.v('clubA'))::int, 0);
select tests.fails('an assistant can''t merge without the switch',
  format('select public.merge_swimmers(%L, %L)', tests.v('mk'), tests.v('mc')));
select tests.fails('an assistant can''t delete without the switch',
  format('select public.delete_swimmer(%L)', tests.v('tmp')));
select tests.fails('an assistant can''t turn the switch on for themself',
  format('select public.set_coach_can_delete_swimmers(%L, true)', tests.v('hc1m')));
reset role;

-- ===== The head coach turns it on =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.eq('the head coach always can', public.can_delete_swimmers(tests.v('clubA'))::int, 1);
select public.set_coach_can_delete_swimmers(tests.v('hc1m'), true);
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t merge',
  format('select public.merge_swimmers(%L, %L)', tests.v('mk'), tests.v('mc')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('assistant now has permission', public.can_delete_swimmers(tests.v('clubA'))::int, 1);
select tests.eq('the merge moves one time', public.merge_swimmers(tests.v('mk'), tests.v('mc')), 1);
select public.delete_swimmer(tests.v('tmp'));
reset role;

select tests.eq('the copy is gone', (select count(*) from public.swimmers where id = tests.v('mc')), 0);
select tests.eq('the deleted swimmer is gone', (select count(*) from public.swimmers where id = tests.v('tmp')), 0);
select tests.eq('attendance moved, one mark per session',
  (select count(*) from public.attendance where swimmer_id = tests.v('mk')), 2);
select tests.eq('the kept record''s mark won',
  (select count(*) from public.attendance where swimmer_id = tests.v('mk') and session_id = tests.v('s1') and status = 'present'), 1);
select tests.eq('times moved', (select count(*) from public.swim_results where swimmer_id = tests.v('mk')), 1);
select tests.eq('parent times moved', (select count(*) from public.unofficial_times where swimmer_id = tests.v('mk')), 1);
select tests.eq('meet sign-up moved', (select count(*) from public.event_swimmers where swimmer_id = tests.v('mk')), 1);
select tests.eq('dues tick moved', (select count(*) from public.dues_payments where swimmer_id = tests.v('mk')), 1);
select tests.eq('parent link moved', (select count(*) from public.parent_links where swimmer_id = tests.v('mk')), 1);
select tests.eq('no fake "edited" notes', (select count(*) from public.attendance_changes
  where swimmer_id = tests.v('mk') and changed_at = now()), 0);

-- ===== Switch off again =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.set_coach_can_delete_swimmers(tests.v('hc1m'), false);
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.fails('switched off again: can''t delete',
  format('select public.delete_swimmer(%L)', tests.v('mk')));
reset role;

-- Tidy up so later tests see the club as before.
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.delete_swimmer(tests.v('mk'));
reset role;
select tests.eq('the head coach can still delete', (select count(*) from public.swimmers where id = tests.v('mk')), 0);

\echo 'All coach delete/merge tests passed.'
