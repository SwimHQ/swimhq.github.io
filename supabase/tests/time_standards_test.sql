-- Checks time standards (runs last and reuses the earlier people and
-- clubs). hc2 is head coach of club B. Tia is a club B swimmer with a
-- parent (tspar); tsout is signed in but not in club B.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['tspar', 'tsout', 'tsasst']) n;
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubB'), 'Tia', 'Standard', '2010-03-03', 'female');
select tests.set_v('tia', (select id from public.swimmers where first_name = 'Tia' and last_name = 'Standard'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubB'), tests.who('tspar'), 'parent'),
  (tests.v('clubB'), tests.who('tsasst'), 'assistant_coach');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubB'), tests.v('tia'), tests.who('tspar'));
-- Tia swam at 14 (2024) and 16 (this test's "now" year may differ; the
-- current-year age is added by the function too).
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date)
values (tests.v('clubB'), tests.v('tia'), 'scm', 'free', 50, 3000, 'Test Meet', '2024-06-01');

create temp table cuts_json as select '[
  {"gender":"female","age_min":14,"age_max":14,"stroke":"free","distance":50,"level":"AA","time_cs":2900},
  {"gender":"female","age_min":14,"age_max":14,"stroke":"free","distance":50,"level":"A","time_cs":3050},
  {"gender":"female","age_min":14,"age_max":14,"stroke":"im","distance":100,"level":"A","time_cs":7000},
  {"gender":"male","age_min":14,"age_max":14,"stroke":"free","distance":50,"level":"A","time_cs":2700},
  {"gender":"female","age_min":19,"age_max":null,"stroke":"free","distance":50,"level":"A","time_cs":2800},
  {"gender":"female","age_min":8,"age_max":8,"stroke":"free","distance":50,"level":"A","time_cs":4000},
  {"gender":"female","age_min":14,"age_max":14,"stroke":"free","distance":50,"level":"ZZ","time_cs":3100}
]'::jsonb as j;
grant select on cuts_json to authenticated;

-- ===== Who can't save =====
select set_config('request.jwt.claim.sub', tests.who('tsasst')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t upload standards',
  format('select public.save_time_standard(%L, ''X'', ''scm'', array[''AA'',''A''], (select j from cuts_json))', tests.v('clubB')));
select tests.fails('the app can''t read the table directly',
  'select count(*) from public.time_standards');
reset role;
select set_config('request.jwt.claim.sub', tests.who('tspar')::text, false);
set role authenticated;
select tests.fails('a parent can''t upload standards',
  format('select public.save_time_standard(%L, ''X'', ''scm'', array[''AA'',''A''], (select j from cuts_json))', tests.v('clubB')));
reset role;

-- ===== The head coach saves one =====
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.set_v('std', public.save_time_standard(tests.v('clubB'), ' National SCM ', 'scm',
  array['AA','A'], (select j from cuts_json), 'TIME STANDARD SCM.pdf'));
select tests.eq('cuts saved (unknown level skipped; 100 IM is fine in SCM)',
  (select cut_count from public.list_time_standards(tests.v('clubB')) where id = tests.v('std')), 6);
select tests.ok('name trimmed',
  (select name = 'National SCM' from public.list_time_standards(tests.v('clubB')) where id = tests.v('std')));
select tests.set_v('stdl', public.save_time_standard(tests.v('clubB'), 'National LCM', 'lcm',
  array['AA','A'], (select j from cuts_json)));
select tests.eq('100 IM is skipped for long course',
  (select cut_count from public.list_time_standards(tests.v('clubB')) where id = tests.v('stdl')), 5);
reset role;

-- ===== Who sees the cuts =====
select set_config('request.jwt.claim.sub', tests.who('tspar')::text, false);
set role authenticated;
select tests.eq('the parent sees the club''s standards',
  (select count(*) from public.list_time_standards(tests.v('clubB'))), 2);
-- Tia is a girl; ages: 14 (2024 swim) and her age this year (16+ so the
-- 19 & over cut only shows from 2029).
select tests.eq('only girls'' cuts for her ages',
  (select count(*) from public.swimmer_standard_cuts(tests.v('tia'))
    where standard_id = tests.v('std') and age_min = 14), 3);
select tests.eq('no boys'' cuts or other ages',
  (select count(*) from public.swimmer_standard_cuts(tests.v('tia'))
    where age_min = 8 or (age_min = 14 and time_cs = 2700)), 0);
reset role;
select set_config('request.jwt.claim.sub', tests.who('tsout')::text, false);
set role authenticated;
select tests.fails('someone outside the club can''t list standards',
  format('select * from public.list_time_standards(%L)', tests.v('clubB')));
select tests.fails('someone outside the club can''t see a swimmer''s cuts',
  format('select * from public.swimmer_standard_cuts(%L)', tests.v('tia')));
reset role;

-- ===== Delete =====
select set_config('request.jwt.claim.sub', tests.who('tsasst')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t delete a standard',
  format('select public.delete_time_standard(%L)', tests.v('std')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select public.delete_time_standard(tests.v('std'));
select tests.eq('the head coach deleted it',
  (select count(*) from public.list_time_standards(tests.v('clubB'))), 1);
reset role;
select tests.eq('its cuts went with it',
  (select count(*) from public.time_standard_cuts where standard_id = tests.v('std')), 0);
select tests.eq('upload and delete are in the club log',
  (select count(*) from public.audit_log where club_id = tests.v('clubB')
    and action in ('time_standard_added', 'time_standard_deleted')), 3);

-- ===== School-wide standards (BL Makati is in the school) =====
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('makati'), 'Mia', 'Standard', '2010-04-04', 'female');
select tests.set_v('mia', (select id from public.swimmers where first_name = 'Mia' and last_name = 'Standard'));
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date)
values (tests.v('makati'), tests.v('mia'), 'scm', 'free', 50, 3000, 'Test Meet', '2024-06-01');

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('a club head coach can''t upload for a school',
  format('select public.save_time_standard(null, ''X'', ''scm'', array[''AA'',''A''], (select j from cuts_json), null, %L)', tests.v('school')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select tests.fails('pick a club or a school, not both',
  format('select public.save_time_standard(%L, ''X'', ''scm'', array[''AA'',''A''], (select j from cuts_json), null, %L)', tests.v('makati'), tests.v('school')));
select tests.set_v('sstd', public.save_time_standard(null, 'School SCM', 'scm',
  array['AA','A'], (select j from cuts_json), null, tests.v('school')));
select tests.eq('the school lists its standard',
  (select count(*) from public.list_school_time_standards(tests.v('school'))), 1);
select tests.ok('a club in the school sees it as from the school',
  (select school_wide from public.list_time_standards(tests.v('makati')) where id = tests.v('sstd')));
select tests.ok('Mia gets the school''s cuts',
  exists (select 1 from public.swimmer_standard_cuts(tests.v('mia')) where standard_id = tests.v('sstd')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.ok('a club outside the school doesn''t get them',
  not exists (select 1 from public.swimmer_standard_cuts(tests.v('tia')) where standard_id = tests.v('sstd')));
select tests.fails('a club head coach can''t delete a school standard',
  format('select public.delete_time_standard(%L)', tests.v('sstd')));
select tests.fails('outsiders can''t list the school''s standards',
  format('select * from public.list_school_time_standards(%L)', tests.v('school')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('sadmin')::text, false);
set role authenticated;
select public.delete_time_standard(tests.v('sstd'));
select tests.eq('the school admin deleted it',
  (select count(*) from public.list_school_time_standards(tests.v('school'))), 0);
reset role;
