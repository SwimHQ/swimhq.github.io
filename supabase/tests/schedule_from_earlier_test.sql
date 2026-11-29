-- Checks "Start from an earlier date" (runs last and reuses the people,
-- clubs and helpers of the earlier tests).
-- In club A: asst1 is head coach; par2 is a parent.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up (as the database owner) =====
-- A new group "Past" with a Monday-to-Sunday 6 AM line that started today,
-- a swimmer who was just added (Pia), a swimmer who joined Past and then
-- moved to Gold (Quin), a swimmer who moved from Gold into Past (Rio), and
-- a rest day 20 days ago.
insert into public.groups (club_id, name, level) values (tests.v('clubA'), 'Past', 9);
select tests.set_v('past', (select id from public.groups where name = 'Past'));
insert into public.weekly_sessions (club_id, group_id, weekday, start_time, end_time, label, starts_on)
select tests.v('clubA'), tests.v('past'), d, '06:00', '07:00', 'Early', tests.today()
from generate_series(1, 7) d;
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('clubA'), 'Pia', 'Past', '2012-01-10', 'female', tests.v('past'), tests.today()),
       (tests.v('clubA'), 'Quin', 'Past', '2012-01-10', 'male', tests.v('past'), tests.today() - 5),
       (tests.v('clubA'), 'Rio', 'Past', '2012-01-10', 'male', tests.v('gold'), tests.today() - 5);
select tests.set_v('pia',  (select id from public.swimmers where first_name = 'Pia'));
select tests.set_v('quin', (select id from public.swimmers where first_name = 'Quin'));
select tests.set_v('rio',  (select id from public.swimmers where first_name = 'Rio'));
insert into public.group_moves (club_id, swimmer_id, from_group_id, to_group_id, direction, effective_date)
values (tests.v('clubA'), tests.v('quin'), tests.v('past'), tests.v('gold'), 'up', tests.today() - 2),
       (tests.v('clubA'), tests.v('rio'), tests.v('gold'), tests.v('past'), 'down', tests.today() - 2);
update public.swimmers set current_group_id = tests.v('gold') where id = tests.v('quin');
update public.swimmers set current_group_id = tests.v('past') where id = tests.v('rio');
insert into public.rest_days (club_id, group_id, start_date, end_date, title)
values (tests.v('clubA'), tests.v('past'), tests.today() - 20, tests.today() - 20, 'Old rest');
-- One past session already there (made by hand): it must not be doubled.
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label)
values (tests.v('clubA'), tests.v('past'), tests.today() - 3, '06:00', '07:00', 'By hand');
delete from public.notifications;

-- ===== Only schedule editors =====
select set_config('request.jwt.claim.sub', tests.who('par2')::text, false);
set role authenticated;
select tests.fails('a parent can''t start the schedule earlier',
  format('select public.start_schedule_earlier(%L, %L)', tests.v('past'), tests.today() - 30));
reset role;

-- ===== The head coach starts it 30 days back =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.fails('the date must be before today',
  format('select public.start_schedule_earlier(%L, %L)', tests.v('past'), tests.today()));
select tests.fails('not before Jan 1 of last year',
  format('select public.start_schedule_earlier(%L, %L)', tests.v('past'),
         make_date(extract(year from tests.today())::integer - 2, 12, 31)));
select tests.ok('reports what changed',
  public.start_schedule_earlier(tests.v('past'), tests.today() - 30)
    = jsonb_build_object('lines', 7, 'sessions', 29, 'swimmers', 2));
reset role;

select tests.eq('weekly lines now start 30 days back',
  (select count(*) from public.weekly_sessions where group_id = tests.v('past') and starts_on = tests.today() - 30), 7);
select tests.eq('one session per past day, the hand-made one not doubled',
  (select count(*) from public.sessions where group_id = tests.v('past')
     and session_date between tests.today() - 30 and tests.today() - 1), 30);
select tests.eq('the rest day is cancelled',
  (select count(*) from public.sessions where group_id = tests.v('past')
     and session_date = tests.today() - 20 and status = 'cancelled' and rest_day_id is not null), 1);
select tests.eq('families get no alerts for past sessions',
  (select count(*) from public.notifications), 0);
select tests.ok('the new swimmer counts as in Past from that date',
  public.swimmer_group_on(tests.v('pia'), tests.today() - 30) = tests.v('past')
  and (select joined_on from public.swimmers where id = tests.v('pia')) = tests.today() - 30);
select tests.ok('a swimmer who started in Past and moved up counts too, and keeps the move',
  public.swimmer_group_on(tests.v('quin'), tests.today() - 30) = tests.v('past')
  and public.swimmer_group_on(tests.v('quin'), tests.today()) = tests.v('gold'));
select tests.ok('a swimmer who moved into Past from another group is not changed',
  public.swimmer_group_on(tests.v('rio'), tests.today() - 30) is null
  and public.swimmer_group_on(tests.v('rio'), tests.today() - 4) = tests.v('gold'));

-- ===== The head coach logs attendance for an old session =====
select tests.set_v('old_session', (select id from public.sessions
  where group_id = tests.v('past') and session_date = tests.today() - 25));
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.eq('the old session lists the swimmer',
  (select count(*) from public.session_roster(tests.v('old_session')) where swimmer_id = tests.v('pia')), 1);
select tests.eq('the head coach logs attendance for it',
  public.save_attendance(tests.v('old_session'), tests.marks(array['pia', 'present', null, null])), 1);
-- Running it again changes nothing.
select tests.ok('running it again adds nothing',
  public.start_schedule_earlier(tests.v('past'), tests.today() - 30)
    = jsonb_build_object('lines', 0, 'sessions', 0, 'swimmers', 0));
reset role;

\echo 'All start-earlier tests passed.'
