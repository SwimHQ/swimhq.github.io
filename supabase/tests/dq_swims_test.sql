-- Checks DQ swims: coaches save them with an upload, they never count
-- as times (best times stay the same), the same DQ isn't saved twice,
-- families and other clubs can't see them, and undoing the upload
-- removes them.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.set_v('dqSwim', (select s.id from public.swimmers s
  where s.user_id is not null and s.status = 'active'
    and exists (select 1 from public.parent_links l where l.swimmer_id = s.id)
  order by s.first_name limit 1));
select tests.set_v('dqClub', (select club_id from public.swimmers where id = tests.v('dqSwim')));
select tests.set_v('dqSwimUser', (select user_id from public.swimmers where id = tests.v('dqSwim')));
select tests.set_v('dqCoach', (select user_id from public.club_members
  where club_id = tests.v('dqClub') and role = 'head_coach' limit 1));
select tests.set_v('dqOtherCoach', (select user_id from public.club_members
  where club_id <> tests.v('dqClub') and role = 'head_coach'
    and user_id not in (select user_id from public.club_members where club_id = tests.v('dqClub'))
  limit 1));
select tests.set_v('dqBSwim', (select id from public.swimmers where club_id <> tests.v('dqClub') limit 1));
select tests.ok('test people found', tests.v('dqSwim') is not null and tests.v('dqCoach') is not null
  and tests.v('dqOtherCoach') is not null and tests.v('dqBSwim') is not null);

select set_config('request.jwt.claim.sub', tests.v('dqCoach')::text, false);
set role authenticated;
-- An upload with one real time; the DQ goes with it.
select tests.set_v('dqImport', (public.import_swim_results(
  tests.v('dqClub'), 'DQ  Test Meet', tests.today() - 3,
  jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('dqSwim'), 'course', 'lcm',
    'stroke', 'free', 'distance', 50, 'time_cs', 3333)),
  p_file_name => 'dq.pdf') ->> 'import_id')::uuid);
select tests.eq('one DQ saved (other club''s swimmer and a bad event left out)',
  public.save_dq_swims(tests.v('dqClub'), tests.v('dqImport'), 'DQ Test Meet', tests.today() - 3, null,
    jsonb_build_array(
      jsonb_build_object('swimmer_id', tests.v('dqSwim'), 'course', 'lcm', 'stroke', 'breast',
        'distance', 100, 'seed_cs', 9000, 'event_group', 'Boys 11-12'),
      jsonb_build_object('swimmer_id', tests.v('dqBSwim'), 'course', 'lcm', 'stroke', 'fly',
        'distance', 50),
      jsonb_build_object('swimmer_id', tests.v('dqSwim'), 'course', 'lcm', 'stroke', 'dive',
        'distance', 50))), 1);
select tests.eq('the same DQ isn''t saved twice (upload again, no upload id)',
  public.save_dq_swims(tests.v('dqClub'), null, 'DQ Test Meet', tests.today() - 3, null,
    jsonb_build_array(jsonb_build_object('swimmer_id', tests.v('dqSwim'), 'course', 'lcm',
      'stroke', 'breast', 'distance', 100))), 0);
select tests.eq('the coach sees the DQ under the meet''s saved name',
  (select count(*) from public.dq_swims where meet_name = 'DQ Test Meet' and seed_cs = 9000
     and event_group = 'Boys 11-12'), 1);
select tests.fails('the app can''t write DQ swims directly',
  format('insert into public.dq_swims (club_id, swimmer_id, course, stroke, distance, meet_name, swim_date) values (%L, %L, %L, %L, 50, %L, %L)',
         tests.v('dqClub'), tests.v('dqSwim'), 'lcm', 'free', 'x', tests.today()));
reset role;

select tests.eq('a DQ is not a time: only the real swim is in the times',
  (select count(*) from public.swim_results
    where swimmer_id = tests.v('dqSwim') and meet_name = 'DQ Test Meet'), 1);

select set_config('request.jwt.claim.sub', tests.v('dqOtherCoach')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t save DQs',
  format('select public.save_dq_swims(%L, null, %L, %L, null, %L)', tests.v('dqClub'), 'X',
         tests.today(), '[]'));
select tests.eq('another club''s coach doesn''t see the DQ',
  (select count(*) from public.dq_swims where swimmer_id = tests.v('dqSwim')), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.v('dqSwimUser')::text, false);
set role authenticated;
select tests.eq('the swimmer doesn''t see DQ swims',
  (select count(*) from public.dq_swims where swimmer_id = tests.v('dqSwim')), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.v('dqCoach')::text, false);
set role authenticated;
select public.undo_result_import(tests.v('dqImport'));
select tests.eq('undoing the upload removes its DQs',
  (select count(*) from public.dq_swims where meet_name = 'DQ Test Meet'), 0);
reset role;
