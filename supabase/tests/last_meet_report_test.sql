-- Checks the last meet's report for families: which meet it picks, what
-- it holds, and who can open it.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- A parent with a child in the club, and a teammate who isn't theirs.
select tests.set_v('lmKid', (select s.id from public.swimmers s
  where s.status = 'active' and exists (select 1 from public.parent_links l
      join public.club_members m on m.user_id = l.parent_user_id and m.club_id = s.club_id and m.role = 'parent'
     where l.swimmer_id = s.id)
  order by s.first_name limit 1));
select tests.set_v('lmClub', (select club_id from public.swimmers where id = tests.v('lmKid')));
select tests.set_v('lmParent', (select l.parent_user_id from public.parent_links l
  join public.club_members m on m.user_id = l.parent_user_id and m.club_id = tests.v('lmClub') and m.role = 'parent'
  where l.swimmer_id = tests.v('lmKid') limit 1));
select tests.set_v('lmMate', (select s.id from public.swimmers s
  where s.club_id = tests.v('lmClub') and s.id <> tests.v('lmKid') and s.status = 'active'
    and not exists (select 1 from public.parent_links l
                     where l.swimmer_id = s.id and l.parent_user_id = tests.v('lmParent'))
    and s.user_id is distinct from tests.v('lmParent')
  order by s.first_name limit 1));
select tests.set_v('lmCoach', (select user_id from public.club_members
  where club_id = tests.v('lmClub') and role = 'head_coach' limit 1));
select tests.set_v('lmOutsider', (select user_id from public.club_members
  where club_id <> tests.v('lmClub') and role = 'head_coach'
    and user_id not in (select user_id from public.club_members where club_id = tests.v('lmClub'))
    and user_id not in (select user_id from public.superadmins)
  limit 1));
select tests.ok('test people found', tests.v('lmKid') is not null and tests.v('lmMate') is not null
  and tests.v('lmParent') is not null and tests.v('lmCoach') is not null and tests.v('lmOutsider') is not null);

-- Start clean: only this test's uploads.
delete from public.result_imports where club_id = tests.v('lmClub');

select set_config('request.jwt.claim.sub', tests.v('lmParent')::text, false);
set role authenticated;
select tests.eq('no uploads, no card', (select count(*) from public.club_last_meet(tests.v('lmClub'))), 0);
select tests.ok('no uploads, no report', public.club_last_meet_report(tests.v('lmClub')) is null);
reset role;

select set_config('request.jwt.claim.sub', tests.v('lmCoach')::text, false);
set role authenticated;
select public.import_swim_results(tests.v('lmClub'), 'LM Older Meet', tests.today() - 20,
  jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('lmMate'), 'course', 'lcm',
    'stroke', 'fly', 'distance', 200, 'time_cs', 20000)));
select tests.set_v('lmImport', (public.import_swim_results(tests.v('lmClub'), 'LM Cup', tests.today() - 4,
  jsonb_build_array(
    jsonb_build_object('swimmer_id', tests.v('lmMate'), 'course', 'lcm', 'stroke', 'fly', 'distance', 200, 'time_cs', 19500),
    jsonb_build_object('swimmer_id', tests.v('lmKid'), 'course', 'lcm', 'stroke', 'fly', 'distance', 200, 'time_cs', 21000)),
  p_end_date => tests.today() - 3) ->> 'import_id')::uuid);
select public.save_dq_swims(tests.v('lmClub'), tests.v('lmImport'), 'LM Cup', tests.today() - 4, tests.today() - 3,
  jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('lmMate'), 'course', 'lcm', 'stroke', 'breast', 'distance', 200)));
-- A Top Times report uploaded later isn't a meet.
select public.import_swim_results(tests.v('lmClub'), 'LM Top Times', tests.today(),
  jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('lmMate'), 'course', 'scm', 'stroke', 'fly',
    'distance', 200, 'time_cs', 19000, 'meet_name', 'LM Long Ago', 'swim_date', tests.today() - 100)));
reset role;

select set_config('request.jwt.claim.sub', tests.v('lmParent')::text, false);
set role authenticated;
select tests.ok('the card shows the last meet with its days',
  (select (meet_name, first_day, last_day) = ('LM Cup'::text, tests.today() - 4, tests.today() - 3)
     from public.club_last_meet(tests.v('lmClub'))));
select tests.eq('the parent gets the whole team''s swims',
  jsonb_array_length(public.club_last_meet_report(tests.v('lmClub')) -> 'swims'), 2);
select tests.eq('and the DQ', jsonb_array_length(public.club_last_meet_report(tests.v('lmClub')) -> 'dqs'), 1);
select tests.ok('the best time from before the meet stands in for a missing seed',
  public.club_last_meet_report(tests.v('lmClub')) -> 'earlier'
    @> jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('lmMate'), 'stroke', 'fly', 'time_cs', 20000)));
select tests.ok('no birthdays in the report',
  public.club_last_meet_report(tests.v('lmClub'))::text not like '%birth%');
select tests.eq('teammates'' times stay closed everywhere else',
  (select count(*) from public.swim_results where swimmer_id = tests.v('lmMate')), 0);
select tests.eq('DQ swims too', (select count(*) from public.dq_swims), 0);
select tests.fails('the app can''t call the inside function',
  format('select * from public.last_finished_meet(%L)', tests.v('lmClub')));
reset role;

select set_config('request.jwt.claim.sub', tests.v('lmOutsider')::text, false);
set role authenticated;
select tests.fails('another club can''t see the card',
  format('select * from public.club_last_meet(%L)', tests.v('lmClub')));
select tests.fails('another club can''t open the report',
  format('select public.club_last_meet_report(%L)', tests.v('lmClub')));
reset role;

set role anon;
select tests.fails('signed-out people can''t open the report',
  format('select public.club_last_meet_report(%L)', tests.v('lmClub')));
reset role;

-- A meet still going on in the calendar waits, unless marked as finished.
insert into public.events (club_id, title, kind, start_date, end_date)
values (tests.v('lmClub'), 'LM Ongoing', 'meet', tests.today() - 1, tests.today() + 1);
select tests.set_v('lmEvent', (select id from public.events where title = 'LM Ongoing'));
select set_config('request.jwt.claim.sub', tests.v('lmCoach')::text, false);
set role authenticated;
select public.import_swim_results(tests.v('lmClub'), 'LM Ongoing', tests.today() - 1,
  jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('lmKid'), 'course', 'lcm',
    'stroke', 'fly', 'distance', 200, 'time_cs', 20900)), p_event_id => tests.v('lmEvent'));
select tests.ok('a meet that isn''t over yet waits',
  (select meet_name = 'LM Cup' from public.club_last_meet(tests.v('lmClub'))));
select public.set_meet_finished(tests.v('lmEvent'), true);
select tests.ok('until a coach marks it as finished',
  (select meet_name = 'LM Ongoing' from public.club_last_meet(tests.v('lmClub'))));
reset role;
