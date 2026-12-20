-- Checks meet files (programs, timelines) on meets and the swims read
-- from a meet program: coaches add and delete, club members see the
-- files, the swimmer (and their parent) sees their swims, others don't.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- A club with a swimmer who has a login and a parent, that club's head
-- coach, another swimmer there, and another club's head coach.
select tests.set_v('mfSwim', (select s.id from public.swimmers s
  where s.user_id is not null and s.status = 'active'
    and exists (select 1 from public.parent_links l where l.swimmer_id = s.id)
    and public.membership_is_current(s.club_id, s.user_id, 'swimmer')
  order by s.first_name limit 1));
select tests.set_v('mfClub', (select club_id from public.swimmers where id = tests.v('mfSwim')));
select tests.set_v('mfSwimUser', (select user_id from public.swimmers where id = tests.v('mfSwim')));
select tests.set_v('mfParent', (select parent_user_id from public.parent_links
  where swimmer_id = tests.v('mfSwim') limit 1));
select tests.set_v('mfCoach', (select user_id from public.club_members
  where club_id = tests.v('mfClub') and role = 'head_coach' limit 1));
select tests.set_v('mfOtherCoach', (select user_id from public.club_members
  where club_id <> tests.v('mfClub') and role = 'head_coach'
    and user_id not in (select user_id from public.club_members where club_id = tests.v('mfClub'))
  limit 1));
select tests.set_v('mfOther', (select id from public.swimmers
  where club_id = tests.v('mfClub') and id <> tests.v('mfSwim') and status = 'active' limit 1));
select tests.set_v('mfBSwim', (select id from public.swimmers where club_id <> tests.v('mfClub') limit 1));
select tests.ok('test people found', tests.v('mfSwim') is not null and tests.v('mfParent') is not null
  and tests.v('mfOther') is not null and tests.v('mfCoach') is not null
  and tests.v('mfOtherCoach') is not null);

select set_config('request.jwt.claim.sub', tests.v('mfCoach')::text, false);
set role authenticated;
select tests.set_v('mfMeet', public.save_event(
  null, tests.v('mfClub'), 'Program meet', 'meet', tests.today(), tests.today() + 2));
select tests.fails('a file must be in the club''s meet folder',
  format('select public.add_event_file(%L, %L, %L, %L, null, null)', tests.v('mfMeet'), 'program',
         'p.pdf', tests.v('mfOtherCoach')::text || '/' || tests.v('mfMeet')::text || '/p.pdf'));
select tests.set_v('mfFile', public.add_event_file(tests.v('mfMeet'), 'program', 'Day 1 AM.pdf',
  tests.v('mfClub')::text || '/' || tests.v('mfMeet')::text || '/a.pdf', 'DAY 1 AM',
  jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('mfSwim'), 'sort', 1, 'event_number', '301',
      'age_group', 'Boys 8-9', 'race', '50 Free', 'heat', 6, 'lane', 5, 'seed', '41.73'),
    jsonb_build_object('swimmer_id', tests.v('mfOther'), 'sort', 2, 'event_number', '303',
      'race', '50 Free', 'heat', 2, 'lane', 4),
    -- Another club's swimmer is left out.
    jsonb_build_object('swimmer_id', tests.v('mfBSwim'), 'sort', 3, 'event_number', '305',
      'heat', 1, 'lane', 1))));
select tests.eq('swims of this club''s swimmers are saved',
  (select count(*) from public.event_program_swims where file_id = tests.v('mfFile')), 2);
select public.add_event_file(tests.v('mfMeet'), 'timeline', 'Timeline.pdf',
  tests.v('mfClub')::text || '/' || tests.v('mfMeet')::text || '/t.pdf', null, null);
select tests.fails('the app can''t write the files table directly',
  format('insert into public.event_files (event_id, club_id, kind, file_name, path) values (%L, %L, %L, %L, %L)',
         tests.v('mfMeet'), tests.v('mfClub'), 'other', 'x.pdf', 'x'));
reset role;

select set_config('request.jwt.claim.sub', tests.v('mfOtherCoach')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t add files',
  format('select public.add_event_file(%L, %L, %L, %L, null, null)', tests.v('mfMeet'), 'other',
         'x.pdf', tests.v('mfClub')::text || '/' || tests.v('mfMeet')::text || '/x.pdf'));
select tests.eq('another club''s coach doesn''t see the files',
  (select count(*) from public.event_files where event_id = tests.v('mfMeet')), 0);
select tests.fails('another club''s coach can''t read the swims',
  format('select * from public.swimmer_meet_swims(%L)', tests.v('mfSwim')));
reset role;

select set_config('request.jwt.claim.sub', tests.v('mfSwimUser')::text, false);
set role authenticated;
select tests.eq('the swimmer sees both files',
  (select count(*) from public.event_files where event_id = tests.v('mfMeet')), 2);
select tests.eq('the swimmer sees their swim',
  (select count(*) from public.swimmer_meet_swims(tests.v('mfSwim'))
    where heat = 6 and lane = 5 and session = 'DAY 1 AM' and title = 'Program meet'), 1);
select tests.fails('a swimmer can''t delete files',
  format('select public.delete_event_file(%L)', tests.v('mfFile')));
reset role;

select set_config('request.jwt.claim.sub', tests.v('mfParent')::text, false);
set role authenticated;
select tests.eq('the parent sees their child''s swim',
  (select count(*) from public.swimmer_meet_swims(tests.v('mfSwim'))), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.eq('someone outside the club sees no files',
  (select count(*) from public.event_files where event_id = tests.v('mfMeet')), 0);
select tests.eq('someone outside the club sees no swims',
  (select count(*) from public.event_program_swims where event_id = tests.v('mfMeet')), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.v('mfCoach')::text, false);
set role authenticated;
select tests.ok('deleting returns where the PDF was',
  public.delete_event_file(tests.v('mfFile')) like '%/a.pdf');
select tests.eq('its swims go with it',
  (select count(*) from public.event_program_swims where event_id = tests.v('mfMeet')), 0);
reset role;


-- ===== Splits =====
select set_config('request.jwt.claim.sub', tests.v('mfCoach')::text, false);
set role authenticated;
select tests.set_v('mfFile2', public.add_event_file(tests.v('mfMeet'), 'program', 'Day 2.pdf',
  tests.v('mfClub')::text || '/' || tests.v('mfMeet')::text || '/b.pdf', 'DAY 2',
  jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('mfSwim'), 'sort', 1,
    'event_number', '401', 'race', '100 Free', 'heat', 1, 'lane', 4, 'seed', '1:10.00'))));
select set_config('mf.swim', (select id::text from public.event_program_swims
  where file_id = tests.v('mfFile2')), false);
select tests.fails('splits must go up',
  format('select public.save_swim_splits(%s, 50, array[35.1, 34.0])', current_setting('mf.swim')));
select tests.fails('splits are every 25, 50 or 100 m',
  format('select public.save_swim_splits(%s, 30, array[35.1, 70.0])', current_setting('mf.swim')));
select public.save_swim_splits(current_setting('mf.swim')::bigint, 50, array[33.10, 68.42]);
select tests.eq('the coach saved the splits',
  (select count(*) from public.event_program_swims where id = current_setting('mf.swim')::bigint and splits = array[33.10, 68.42]::numeric[] and split_length = 50), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.v('mfSwimUser')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t enter splits',
  format('select public.save_swim_splits(%s, 50, array[30.0, 60.0])', current_setting('mf.swim')));
reset role;

select set_config('request.jwt.claim.sub', tests.v('mfOtherCoach')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t enter splits',
  format('select public.save_swim_splits(%s, 50, array[30.0, 60.0])', current_setting('mf.swim')));
reset role;

select set_config('request.jwt.claim.sub', tests.v('mfCoach')::text, false);
set role authenticated;
select public.save_swim_splits(current_setting('mf.swim')::bigint, null, null);
select tests.eq('no times clears the splits',
  (select count(*) from public.event_program_swims
    where id = current_setting('mf.swim')::bigint and splits is null and split_length is null), 1);
reset role;

-- ===== Rows for the yearly Google Sheet =====
select set_config('request.jwt.claim.sub', tests.v('mfCoach')::text, false);
set role authenticated;
select tests.fails('app users can''t read the sheet rows',
  format('select * from public.meet_sheet_rows(%L, %s)', tests.v('mfClub'),
         extract(year from tests.today())::int));
reset role;
select tests.ok('the service key may read the sheet rows',
  has_function_privilege('service_role', 'public.meet_sheet_rows(uuid, integer)', 'execute'));
select tests.eq('the sheet rows hold the meet''s swims',
  (select count(*) from public.meet_sheet_rows(tests.v('mfClub'), extract(year from tests.today())::int)
    where event_id = tests.v('mfMeet') and race = '100 Free'), 1);

-- ===== Coaches the yearly sheet is shared with =====
select set_config('request.jwt.claim.sub', tests.v('mfCoach')::text, false);
set role authenticated;
select tests.fails('app users can''t read the coaches'' emails',
  format('select * from public.meet_sheet_coaches(%L)', tests.v('mfClub')));
reset role;
select tests.ok('the service key may read the coaches'' emails',
  has_function_privilege('service_role', 'public.meet_sheet_coaches(uuid)', 'execute'));
update auth.users set email = 'Head.Coach@Example.com' where id = tests.v('mfCoach');
select tests.ok('the head coach is in the list, in lower case',
  exists (select 1 from public.meet_sheet_coaches(tests.v('mfClub'))
           where email = 'head.coach@example.com' and role = 'head_coach'));
select tests.eq('only the club''s coaches are listed',
  (select count(*) from public.meet_sheet_coaches(tests.v('mfClub'))),
  (select count(distinct lower(u.email)) from public.club_members m join auth.users u on u.id = m.user_id
    where m.club_id = tests.v('mfClub') and m.role in ('head_coach', 'assistant_coach')
      and u.email like '%@%'));
select tests.ok('the other club''s coach is not listed',
  not exists (select 1 from public.meet_sheet_coaches(tests.v('mfClub')) c
               join auth.users u on lower(u.email) = c.email where u.id = tests.v('mfOtherCoach')));

-- ===== Mark a meet as finished =====
select set_config('request.jwt.claim.sub', tests.v('mfOtherCoach')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t finish the meet',
  format('select public.set_meet_finished(%L, true)', tests.v('mfMeet')));
reset role;
select set_config('request.jwt.claim.sub', tests.v('mfCoach')::text, false);
set role authenticated;
select public.set_meet_finished(tests.v('mfMeet'), true);
reset role;
select tests.ok('the coach marked the meet finished',
  (select meet_finished_at is not null from public.events where id = tests.v('mfMeet')));
set role authenticated;
select public.set_meet_finished(tests.v('mfMeet'), false);
reset role;
select tests.ok('the coach reopened the meet',
  (select meet_finished_at is null from public.events where id = tests.v('mfMeet')));
