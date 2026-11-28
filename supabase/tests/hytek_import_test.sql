-- Checks uploading Hy-Tek results (runs last and reuses the people,
-- clubs and helpers of the earlier tests). In club A: asst1 is head
-- coach, hc1 an assistant; Ben (login swim2) and Eva are swimmers.
-- hc2 runs club B.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Team names =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.set_club_team_names(tests.v('clubA'), array[' XSSJ ', 'xssj', '', 'XS  Swim Club']);
select tests.ok('team names are tidied',
  (select team_names from public.clubs where id = tests.v('clubA')) = array['XSSJ', 'XS Swim Club']);
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.fails('an assistant cannot change the team names',
  format('select public.set_club_team_names(%L, array[''X''])', tests.v('clubA')));
select tests.ok('coaches can read the team names',
  (select team_names from public.clubs where id = tests.v('clubA')) = array['XSSJ', 'XS Swim Club']);

-- ===== An assistant uploads results =====
create temp table up (r jsonb);
grant all on up to authenticated;
insert into up select public.import_swim_results(
  tests.v('clubA'), ' Philippine Open ', tests.today() - 3,
  jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'lcm', 'stroke', 'free', 'distance', 100, 'time_cs', 7000),
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'lcm', 'stroke', 'free', 'distance', 50, 'time_cs', 3300),
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'lcm', 'stroke', 'free', 'distance', 50, 'time_cs', 3300),
    jsonb_build_object('swimmer_id', tests.v('ben'), 'course', 'lcm', 'stroke', 'im', 'distance', 100, 'time_cs', 8000),
    jsonb_build_object('swimmer_id', tests.v('ben'), 'course', 'scm', 'stroke', 'im', 'distance', 100, 'time_cs', 7400)),
  jsonb_build_array(jsonb_build_object('name_key', 'benjamin b', 'swimmer_id', tests.v('ben'))),
  'results.pdf');
select tests.eq('new times are added', (select (r->>'added')::int from up), 3);
select tests.eq('a time twice in the file is saved once', (select (r->>'already_saved')::int from up), 1);
select tests.eq('events the app does not keep are skipped', (select (r->>'skipped')::int from up), 1);
select tests.eq('faster than an earlier best counts as a new PB', (select (r->>'new_pbs')::int from up), 1);
select tests.set_v('imp1', (select (r->>'import_id')::uuid from up));
select tests.eq('times are marked as imported',
  (select count(*) from public.swim_results where import_id = tests.v('imp1')
     and source = 'import' and meet_name = 'Philippine Open' and entered_by = tests.who('hc1')), 3);
select tests.eq('the upload is listed', (select count(*) from public.result_imports
  where id = tests.v('imp1') and added_count = 3 and file_name = 'results.pdf'), 1);
select tests.eq('the linked name is remembered', (select count(*) from public.swimmer_name_aliases
  where club_id = tests.v('clubA') and name_key = 'benjamin b' and swimmer_id = tests.v('ben')), 1);

-- Uploading the same file again adds nothing.
delete from up;
insert into up select public.import_swim_results(
  tests.v('clubA'), 'Philippine Open', tests.today() - 3,
  jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'lcm', 'stroke', 'free', 'distance', 100, 'time_cs', 7000)));
select tests.ok('the same upload again adds nothing',
  (select (r->>'added')::int = 0 and (r->>'already_saved')::int = 1 and r->>'import_id' is null from up));

select tests.fails('meet date cannot be in the future',
  format('select public.import_swim_results(%L, ''X'', %L, ''[{"swimmer_id":"%s","course":"lcm","stroke":"free","distance":50,"time_cs":3000}]'')',
         tests.v('clubA'), tests.today() + 1, tests.v('eva')));
select tests.fails('meet name is needed',
  format('select public.import_swim_results(%L, '' '', %L, ''[{"swimmer_id":"%s","course":"lcm","stroke":"free","distance":50,"time_cs":3000}]'')',
         tests.v('clubA'), tests.today(), tests.v('eva')));
select tests.fails('cannot write uploads directly',
  format('insert into public.result_imports (club_id, meet_name, swim_date) values (%L, ''X'', current_date)', tests.v('clubA')));
select tests.fails('cannot write remembered names directly',
  format('insert into public.swimmer_name_aliases (club_id, name_key, swimmer_id) values (%L, ''x'', %L)', tests.v('clubA'), tests.v('eva')));
reset role;

select tests.eq('imported times wait to notify the family',
  (select count(*) from public.result_notifications n join public.swim_results r on r.id = n.result_id
    where r.import_id = tests.v('imp1')), 3);

-- ===== Other people =====
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('a coach of another club cannot upload',
  format('select public.import_swim_results(%L, ''X'', %L, ''[{"swimmer_id":"%s","course":"lcm","stroke":"free","distance":50,"time_cs":3000}]'')',
         tests.v('clubA'), tests.today(), tests.v('eva')));
select tests.fails('a swimmer from another club cannot be in an upload',
  format('select public.import_swim_results(%L, ''X'', %L, ''[{"swimmer_id":"%s","course":"lcm","stroke":"free","distance":50,"time_cs":3000}]'')',
         tests.v('clubB'), tests.today(), tests.v('eva')));
select tests.eq('another club sees none of the uploads', (select count(*) from public.result_imports), 0);
select tests.eq('...nor the remembered names', (select count(*) from public.swimmer_name_aliases), 0);
select tests.fails('...and cannot undo them',
  format('select public.undo_result_import(%L)', tests.v('imp1')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('swim2')::text, false);
set role authenticated;
select tests.eq('swimmers do not see the uploads list', (select count(*) from public.result_imports), 0);
select tests.fails('swimmers cannot upload',
  format('select public.import_swim_results(%L, ''X'', %L, ''[{"swimmer_id":"%s","course":"lcm","stroke":"free","distance":50,"time_cs":3000}]'')',
         tests.v('clubA'), tests.today(), tests.v('ben')));
reset role;

-- ===== Relays =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
delete from up;
insert into up select public.import_swim_results(
  tests.v('clubA'), 'Relay Meet', tests.today() - 2, '[]'::jsonb, '[]'::jsonb, 'relays.pdf', null,
  jsonb_build_array(
    jsonb_build_object('course', 'scm', 'stroke', 'medley', 'distance', 200, 'leg_distance', 50,
      'gender', 'mixed', 'age_group', '11 & Under', 'relay_letter', 'A', 'time_cs', 13000,
      'legs', jsonb_build_array(
        jsonb_build_object('leg', 1, 'swimmer_id', tests.v('ben'), 'name', 'Ben B', 'age', 11),
        jsonb_build_object('leg', 2, 'swimmer_id', null, 'name', 'Guest Swimmer', 'age', 10),
        jsonb_build_object('leg', 3, 'swimmer_id', tests.v('eva'), 'name', 'Eva E', 'age', 11),
        jsonb_build_object('leg', 4, 'swimmer_id', null, 'name', 'Other One', 'age', 11))),
    jsonb_build_object('course', 'scm', 'stroke', 'medley', 'distance', 200, 'leg_distance', 50,
      'gender', 'mixed', 'age_group', '11 & Under', 'relay_letter', 'A', 'time_cs', 13000,
      'legs', '[]'::jsonb),
    jsonb_build_object('course', 'scm', 'stroke', 'kick', 'distance', 200, 'leg_distance', 50,
      'gender', 'mixed', 'time_cs', 13000)));
select tests.eq('a relay is saved', (select (r->>'relays_added')::int from up), 1);
select tests.eq('the same relay twice is saved once', (select (r->>'relays_already_saved')::int from up), 1);
select tests.eq('an unknown relay stroke is skipped', (select (r->>'skipped')::int from up), 1);
select tests.set_v('imp2', (select (r->>'import_id')::uuid from up));
select tests.eq('relay keeps its four swimmers in order', (select count(*) from public.relay_legs l
  join public.relay_results r on r.id = l.relay_id where r.import_id = tests.v('imp2')), 4);
select tests.eq('a swimmer not in the app keeps the printed name', (select count(*) from public.relay_legs l
  join public.relay_results r on r.id = l.relay_id
  where r.import_id = tests.v('imp2') and l.leg = 2 and l.swimmer_id is null and l.printed_name = 'Guest Swimmer'), 1);
select tests.eq('upload counts the relay', (select relay_count from public.result_imports where id = tests.v('imp2')), 1);
select tests.fails('relay swimmers must be in the club',
  format('select public.import_swim_results(%L, ''X'', %L, ''[]'', ''[]'', null, null, ''[{"course":"scm","stroke":"free","distance":200,"leg_distance":50,"gender":"male","time_cs":12000,"legs":[{"leg":1,"swimmer_id":"%s","name":"X"}]}]'')',
         tests.v('clubB'), tests.today(), tests.v('eva')));
select tests.fails('cannot write relays directly',
  format('insert into public.relay_results (club_id, course, stroke, distance, leg_distance, gender, time_cs, meet_name, swim_date) values (%L, ''scm'', ''free'', 200, 50, ''male'', 1, ''X'', current_date)', tests.v('clubA')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('kid')::text, false);
set role authenticated;
select tests.eq('club swimmers see the relays', (select count(*) from public.relay_results where import_id = tests.v('imp2')), 1);
select tests.eq('...and who swam them', (select count(*) from public.relay_legs), 4);
reset role;
select set_config('request.jwt.claim.sub', tests.who('mom')::text, false);
set role authenticated;
select tests.eq('club parents see the relays (for Team Records)', (select count(*) from public.relay_results), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('swim2')::text, false);
set role authenticated;
select tests.eq('a swimmer who left does not see the club''s relays', (select count(*) from public.relay_results), 0);
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('another club does not see the relays', (select count(*) from public.relay_results), 0);
select tests.eq('...nor who swam them', (select count(*) from public.relay_legs), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select public.undo_result_import(tests.v('imp2'));
select tests.eq('undo removes the upload''s relays', (select count(*) from public.relay_results where import_id = tests.v('imp2')), 0);
reset role;

-- ===== Undo =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('undo removes the upload''s times', public.undo_result_import(tests.v('imp1')), 3);
select tests.eq('...and the upload', (select count(*) from public.result_imports where id = tests.v('imp1')), 0);
select tests.eq('...and keeps a copy in the history', (select count(*) from public.swim_result_changes
  where action = 'deleted' and old_values ->> 'import_id' = tests.v('imp1')::text), 3);
select tests.fails('undo twice says so', format('select public.undo_result_import(%L)', tests.v('imp1')));
reset role;

-- ===== Meets over several days =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
delete from up;
insert into up select public.import_swim_results(
  p_club_id => tests.v('clubA'), p_meet_name => 'Long Meet', p_swim_date => tests.today() - 6,
  p_end_date => tests.today() - 4,
  p_rows => jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'lcm', 'stroke', 'back', 'distance', 50, 'time_cs', 4000)),
  p_relays => jsonb_build_array(
    jsonb_build_object('course', 'lcm', 'stroke', 'free', 'distance', 200, 'leg_distance', 50,
      'gender', 'female', 'time_cs', 15000)));
select tests.set_v('imp3', (select (r->>'import_id')::uuid from up));
select tests.eq('times keep the first and last day', (select count(*) from public.swim_results
  where import_id = tests.v('imp3') and swim_date = tests.today() - 6 and end_date = tests.today() - 4), 1);
select tests.eq('relays keep the first and last day', (select count(*) from public.relay_results
  where import_id = tests.v('imp3') and end_date = tests.today() - 4), 1);
select tests.eq('the upload keeps the last day', (select count(*) from public.result_imports
  where id = tests.v('imp3') and end_date = tests.today() - 4), 1);
select tests.fails('last day cannot be before the first',
  format('select public.import_swim_results(p_club_id => %L, p_meet_name => ''X'', p_swim_date => %L, p_end_date => %L, p_rows => ''[{"swimmer_id":"%s","course":"lcm","stroke":"free","distance":50,"time_cs":3000}]'')',
         tests.v('clubA'), tests.today() - 2, tests.today() - 3, tests.v('eva')));
select tests.fails('last day cannot be in the future',
  format('select public.import_swim_results(p_club_id => %L, p_meet_name => ''X'', p_swim_date => %L, p_end_date => %L, p_rows => ''[{"swimmer_id":"%s","course":"lcm","stroke":"free","distance":50,"time_cs":3000}]'')',
         tests.v('clubA'), tests.today() - 1, tests.today() + 1, tests.v('eva')));
-- Changing the date by hand makes it a one-day date again.
select public.save_swim_result(r.id, r.swimmer_id, r.course, r.stroke, r.distance, r.time_cs, r.meet_name, tests.today() - 5)
  from public.swim_results r where r.import_id = tests.v('imp3');
select tests.eq('a date changed by hand drops the last day', (select count(*) from public.swim_results
  where import_id = tests.v('imp3') and swim_date = tests.today() - 5 and end_date is null), 1);
select public.undo_result_import(tests.v('imp3'));
reset role;

-- ===== Top Times reports: each time has its own meet and date =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
-- A meet's results first (two days ago to yesterday)...
delete from up;
insert into up select public.import_swim_results(
  p_club_id => tests.v('clubA'), p_meet_name => 'Club Champs', p_swim_date => tests.today() - 2,
  p_end_date => tests.today() - 1,
  p_rows => jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'scm', 'stroke', 'fly', 'distance', 100, 'time_cs', 9100)));
select tests.set_v('imp4', (select (r->>'import_id')::uuid from up));
select tests.eq('meet results saved', (select (r->>'added')::int from up), 1);
-- ...then a Top Times report with that swim (on its second day) and two older ones.
reset role;
create temp table notes_before as select count(*) n from public.result_notifications;
grant select on notes_before to authenticated;
set role authenticated;
delete from up;
insert into up select public.import_swim_results(
  p_club_id => tests.v('clubA'), p_meet_name => 'Top times report (short course)',
  p_swim_date => tests.today() - 400, p_end_date => tests.today() - 1,
  p_rows => jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'scm', 'stroke', 'fly', 'distance', 100,
      'time_cs', 9100, 'meet_name', 'Club Champs', 'swim_date', tests.today() - 1),
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'scm', 'stroke', 'back', 'distance', 100,
      'time_cs', 9500, 'meet_name', 'Spring  Open', 'swim_date', tests.today() - 400),
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'scm', 'stroke', 'breast', 'distance', 50,
      'time_cs', 4700, 'meet_name', 'Summer Sprint', 'swim_date', tests.today() - 30),
    jsonb_build_object('swimmer_id', tests.v('eva'), 'course', 'scm', 'stroke', 'free', 'distance', 50,
      'time_cs', 3300, 'meet_name', 'Future Meet', 'swim_date', tests.today() + 3)));
select tests.set_v('imp5', (select (r->>'import_id')::uuid from up));
select tests.eq('top times: the same swim from the meet results is not saved twice',
  (select (r->>'already_saved')::int from up), 1);
select tests.eq('top times: older times are saved', (select (r->>'added')::int from up), 2);
select tests.eq('top times: a date in the future is not kept', (select (r->>'skipped')::int from up), 1);
select tests.eq('each time keeps its own meet and date', (select count(*) from public.swim_results
  where import_id = tests.v('imp5') and ((meet_name = 'Spring Open' and swim_date = tests.today() - 400)
    or (meet_name = 'Summer Sprint' and swim_date = tests.today() - 30)) and end_date is null), 2);
reset role;
select tests.eq('old best times send no alerts',
  (select count(*) from public.result_notifications) - (select n from notes_before), 0);
set role authenticated;
select tests.eq('the upload is listed from the oldest to the newest swim', (select count(*) from public.result_imports
  where id = tests.v('imp5') and swim_date = tests.today() - 400 and end_date = tests.today() - 1), 1);
select tests.eq('undo removes the report''s times', public.undo_result_import(tests.v('imp5')), 2);
select public.undo_result_import(tests.v('imp4'));
reset role;
drop table notes_before;

-- ===== Registering a club with its team names =====
select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.set_v('clubT', public.register_club('Tide Swim Team', 'PH', 'Asia/Manila', array['TIDE', ' tide ']));
select tests.ok('a new club keeps its team names',
  (select team_names from public.clubs where id = tests.v('clubT')) = array['TIDE']);
reset role;

\echo 'All Hy-Tek upload tests passed.'
