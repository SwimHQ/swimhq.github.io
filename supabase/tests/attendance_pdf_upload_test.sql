-- Checks "Upload attendance PDF" (import_attendance_sheet). Runs right
-- after attendance_test.sql and reuses its people: in club A asst1 is head
-- coach, hc1 an assistant; hc2 coaches club B. Silver has sessions today-3
-- ("T recent") and today-10 ("T old").
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- Two Silver swimmers who joined long ago.
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('clubA'), 'Sasha', 'Sheet', '2012-02-02', 'female', tests.v('silver'), tests.today() - 90),
       (tests.v('clubA'), 'Toby', 'Sheet', '2012-03-03', 'male', tests.v('silver'), tests.today() - 90);
select tests.set_v('sh_a', (select id from public.swimmers where first_name = 'Sasha'));
select tests.set_v('sh_b', (select id from public.swimmers where first_name = 'Toby'));

create function tests.sheet(p_items text[]) returns jsonb language sql as $$
  -- p_items: swimmer var, days ago, status, ...
  select jsonb_agg(jsonb_build_object(
    'swimmer_id', tests.v(p_items[i]),
    'day', (tests.today() - p_items[i + 1]::integer)::text,
    'status', p_items[i + 2]))
  from generate_series(1, cardinality(p_items), 3) i
$$;
grant execute on function tests.sheet(text[]) to authenticated;

-- ===== The head coach uploads =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.ok('marks go on existing sessions; a missing day gets a session; today is skipped',
  public.import_attendance_sheet(tests.v('clubA'),
    tests.sheet(array['sh_a', '3', 'present', 'sh_b', '3', 'absent',
                      'sh_a', '10', 'late', 'sh_a', '20', 'present',
                      'sh_b', '0', 'present']),
    false,
    jsonb_build_array(jsonb_build_object('name_key', 'sasha sheety', 'swimmer_id', tests.v('sh_a'))))
  = jsonb_build_object('saved', 4, 'kept', 0, 'sessions_added', 1, 'no_group', 0, 'too_old', 0, 'not_yet', 1));
select tests.eq('marks saved on the right sessions',
  (select count(*) from public.attendance a
    where (a.session_id = tests.v('s_recent') and a.swimmer_id = tests.v('sh_a') and a.status = 'present')
       or (a.session_id = tests.v('s_recent') and a.swimmer_id = tests.v('sh_b') and a.status = 'absent')
       or (a.session_id = tests.v('s_old') and a.swimmer_id = tests.v('sh_a') and a.status = 'late')), 3);
select tests.eq('the added session is a one-off labelled From attendance sheet',
  (select count(*) from public.sessions
    where group_id = tests.v('silver') and session_date = tests.today() - 20
      and label = 'From attendance sheet' and weekly_session_id is null), 1);
select tests.eq('the linked name is remembered',
  (select count(*) from public.swimmer_name_aliases where name_key = 'sasha sheety'), 1);
select tests.eq('uploading again keeps marks already in the app',
  (public.import_attendance_sheet(tests.v('clubA'), tests.sheet(array['sh_b', '3', 'present']))->>'kept')::bigint, 1);
select tests.ok('kept mark unchanged',
  (select status::text from public.attendance where session_id = tests.v('s_recent') and swimmer_id = tests.v('sh_b')) = 'absent');
select tests.eq('Replace lets the sheet win',
  (public.import_attendance_sheet(tests.v('clubA'), tests.sheet(array['sh_b', '3', 'present']), true)->>'saved')::bigint, 1);
select tests.ok('replaced mark',
  (select status::text from public.attendance where session_id = tests.v('s_recent') and swimmer_id = tests.v('sh_b')) = 'present');
select tests.fails('excused can''t come from a sheet',
  format('select public.import_attendance_sheet(%L, %L)', tests.v('clubA'), tests.sheet(array['sh_a', '3', 'excused'])));
reset role;

-- ===== An assistant: old days only where there's no mark yet =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.ok('assistant: an empty old day is filled, a recent one saved',
  (public.import_attendance_sheet(tests.v('clubA'), tests.sheet(array['sh_b', '10', 'present', 'sh_b', '2', 'present']))
    - 'kept' - 'sessions_added' - 'no_group' - 'not_yet')
  = jsonb_build_object('saved', 2, 'too_old', 0));
select tests.ok('assistant: Replace can''t change a mark over 7 days old',
  (public.import_attendance_sheet(tests.v('clubA'), tests.sheet(array['sh_a', '10', 'absent']), true)
    - 'kept' - 'sessions_added' - 'no_group' - 'not_yet')
  = jsonb_build_object('saved', 0, 'too_old', 1));
select tests.ok('the old mark is unchanged',
  (select status::text from public.attendance where session_id = tests.v('s_old') and swimmer_id = tests.v('sh_a')) = 'late');
reset role;

-- ===== Others can't =====
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('a coach of another club can''t upload',
  format('select public.import_attendance_sheet(%L, %L)', tests.v('clubA'), tests.sheet(array['sh_a', '3', 'present'])));
reset role;
select set_config('request.jwt.claim.sub', tests.who('par2')::text, false);
set role authenticated;
select tests.fails('a parent can''t upload',
  format('select public.import_attendance_sheet(%L, %L)', tests.v('clubA'), tests.sheet(array['sh_a', '3', 'present'])));
reset role;

\echo 'All attendance PDF upload tests passed.'
