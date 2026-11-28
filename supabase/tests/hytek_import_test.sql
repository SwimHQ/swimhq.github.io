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

-- ===== Undo =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('undo removes the upload''s times', public.undo_result_import(tests.v('imp1')), 3);
select tests.eq('...and the upload', (select count(*) from public.result_imports where id = tests.v('imp1')), 0);
select tests.eq('...and keeps a copy in the history', (select count(*) from public.swim_result_changes
  where action = 'deleted' and old_values ->> 'import_id' = tests.v('imp1')::text), 3);
select tests.fails('undo twice says so', format('select public.undo_result_import(%L)', tests.v('imp1')));
reset role;

-- ===== Registering a club with its team names =====
select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.set_v('clubT', public.register_club('Tide Swim Team', 'PH', 'Asia/Manila', array['TIDE', ' tide ']));
select tests.ok('a new club keeps its team names',
  (select team_names from public.clubs where id = tests.v('clubT')) = array['TIDE']);
reset role;

\echo 'All Hy-Tek upload tests passed.'
