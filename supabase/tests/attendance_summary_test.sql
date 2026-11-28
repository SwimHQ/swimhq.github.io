-- Checks the coach dashboard's attendance summary (runs after
-- attendance_test.sql and reuses its swimmers and marks).
-- At this point Dan has Silver marks: Late (3 days ago), Absent (10 days
-- ago) and Present (today). Eva has Silver marks Excused and Early-Up,
-- and has since moved up to Gold.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== A coach of the club =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('one row per swimmer and group',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())
    where swimmer_id in (tests.v('dan'), tests.v('eva'))), 2);
select tests.eq('counts each kind of mark',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())
    where swimmer_id = tests.v('dan') and group_id = tests.v('silver')
      and present = 1 and late = 1 and absent = 1 and early_up = 0 and dnf = 0 and excused = 0), 1);
select tests.eq('a moved swimmer''s old marks stay with the old group, with their current group alongside',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())
    where swimmer_id = tests.v('eva') and group_id = tests.v('silver')
      and current_group_id = tests.v('gold') and current_group_name = 'Gold' and excused = 1 and early_up = 1), 1);
select tests.eq('only sessions inside the dates count',
  (select coalesce(sum(present + late + early_up + dnf + absent + excused), 0)
     from public.club_attendance_summary(tests.v('clubA'), tests.today() - 5, tests.today())
    where swimmer_id = tests.v('dan')), 2);
select tests.eq('nothing is left out by default',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())
    where group_left_out or current_group_left_out), 0);
-- hc1 handed over head coach earlier and can't create groups any more.
update public.groups set left_out_of_attendance = true where id = tests.v('gold');
select tests.eq('a coach who can''t edit groups can''t leave one out',
  (select count(*) from public.groups where left_out_of_attendance), 0);
reset role;
-- asst1 is now the head coach.
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
update public.groups set left_out_of_attendance = true where id = tests.v('gold');
select tests.eq('the head coach can leave a group out; its swimmers are flagged',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())
    where swimmer_id = tests.v('eva') and current_group_left_out and not group_left_out), 1);
update public.groups set left_out_of_attendance = false where id = tests.v('gold');
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('competition counts as 1, like present',
  (select (public.attendance_points('competition') * 10)::bigint), 10);
select tests.eq('the summary has a competition count',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())
    where competition = 0), (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())));
select tests.fails('at most one year',
  format('select * from public.club_attendance_summary(%L, %L, %L)', tests.v('clubA'), tests.today() - 400, tests.today()));
reset role;

-- ===== Families, other clubs and the superadmin =====
select set_config('request.jwt.claim.sub', tests.who('swim3')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t see the club summary',
  format('select * from public.club_attendance_summary(%L, %L, %L)', tests.v('clubA'), tests.today() - 30, tests.today()));
reset role;

select set_config('request.jwt.claim.sub', tests.who('par2')::text, false);
set role authenticated;
select tests.fails('a parent can''t see the club summary',
  format('select * from public.club_attendance_summary(%L, %L, %L)', tests.v('clubA'), tests.today() - 30, tests.today()));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t see club A''s summary',
  format('select * from public.club_attendance_summary(%L, %L, %L)', tests.v('clubA'), tests.today() - 30, tests.today()));
reset role;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.ok('superadmin can read the summary',
  (select count(*) from public.club_attendance_summary(tests.v('clubA'), tests.today() - 30, tests.today())) > 0);
reset role;

\echo 'All attendance summary tests passed.'
