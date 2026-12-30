-- Checks that only the head coach can change the club's attendance rules,
-- that wrong ones are refused, and that the edit days, the club's own
-- reasons and what Late counts for are really used.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['rlhead', 'rlasst', 'rlparent', 'rloutsider', 'rlschool']) n;
insert into public.clubs (name, status) values ('Rules Club', 'approved'), ('Rules Club Two', 'approved');
select tests.set_v('arclub', (select id from public.clubs where name = 'Rules Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('arclub'), tests.who('rlhead'), 'head_coach'),
  (tests.v('arclub'), tests.who('rlasst'), 'assistant_coach'),
  (tests.v('arclub'), tests.who('rlparent'), 'parent'),
  ((select id from public.clubs where name = 'Rules Club Two'), tests.who('rloutsider'), 'head_coach');
insert into public.groups (club_id, name, level) values (tests.v('arclub'), 'ARGold', 1);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
select tests.v('arclub'), n, 'Ruler', '2012-01-01', 'male', (select id from public.groups where name = 'ARGold'),
       public.club_today(tests.v('arclub')) - 60 from unnest(array['Early', 'Laty']) n;
select tests.set_v('arearly', (select id from public.swimmers where first_name = 'Early' and last_name = 'Ruler'));
select tests.set_v('arlaty', (select id from public.swimmers where first_name = 'Laty' and last_name = 'Ruler'));
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('arclub'), tests.v('arlaty'), tests.who('rlparent'));
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label)
select tests.v('arclub'), (select id from public.groups where name = 'ARGold'),
       public.club_today(tests.v('arclub')) + d, '05:00', '06:00', 'AR ' || d
  from unnest(array[-10, -3, 3]) d;
select tests.set_v('ar_old', (select id from public.sessions where label = 'AR -10'));
select tests.set_v('ar_recent', (select id from public.sessions where label = 'AR -3'));
select tests.set_v('ar_next', (select id from public.sessions where label = 'AR 3'));

create function tests.rules(p_change jsonb default '{}') returns jsonb language sql as $$
  select '{"late_worth": 0.75, "early_up_worth": 0.25, "dnf_worth": 0, "marks_off": ["dnf"], "edit_days": 14,
    "reasons": [{"key": "medical", "label": "Sick", "on": true}, {"key": "school", "label": "School", "on": false},
                {"key": "own_1", "label": "Holiday", "on": true}]}'::jsonb || p_change
$$;
create function tests.save_rules(p_change jsonb default '{}') returns text language sql as $$
  select format('select public.set_attendance_rules(%L, %L, 80, 21)', tests.v('arclub'), tests.rules(p_change))
$$;
create function tests.ar_mark(p_session text, p_status text, p_reason text default null) returns text language sql as $$
  select format('select public.save_attendance(%L, %L)', tests.v(p_session), tests.marks(array['arlaty', p_status, p_reason, null]))
$$;
grant execute on function tests.rules(jsonb), tests.save_rules(jsonb), tests.ar_mark(text, text, text) to authenticated;

-- Who can change them.
select set_config('request.jwt.claim.sub', tests.who('rlasst')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t change the rules', tests.save_rules());
select tests.fails('the app can''t write the table directly', format(
  'insert into public.club_attendance_rules (club_id, reasons) values (%L, ''[]'')', tests.v('arclub')));
select tests.fails('without rules: 10 days ago is too old for an assistant', tests.ar_mark('ar_old', 'late'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('rloutsider')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t change the rules', tests.save_rules());
reset role;

select set_config('request.jwt.claim.sub', tests.who('rlhead')::text, false);
set role authenticated;
select tests.fails('only quarters', tests.save_rules('{"late_worth": 0.4}'));
select tests.fails('not more than a session', tests.save_rules('{"late_worth": 2}'));
select tests.fails('no number missing', tests.save_rules('{"dnf_worth": null}'));
select tests.fails('at least 1 day', tests.save_rules('{"edit_days": 0}'));
select tests.fails('Present can''t be turned off', tests.save_rules('{"marks_off": ["present"]}'));
select tests.fails('one reason has to stay on', tests.save_rules('{"reasons": [{"key": "medical", "label": "Sick", "on": false}]}'));
select tests.fails('a reason needs a name', tests.save_rules('{"reasons": [{"key": "medical", "label": " ", "on": true}]}'));
select tests.fails('no made-up reasons', tests.save_rules('{"reasons": [{"key": "own_9", "label": "Nine", "on": true}]}'));
select tests.fails('no reason twice', tests.save_rules(
  '{"reasons": [{"key": "own_1", "label": "A", "on": true}, {"key": "own_1", "label": "B", "on": true}]}'));
select tests.eq('nothing was saved by those', (select count(*) from public.club_attendance_rules), 0);
select public.set_attendance_rules(tests.v('arclub'), tests.rules(), 80, 21);
reset role;

-- The edit days and the club's own reasons.
select set_config('request.jwt.claim.sub', tests.who('rlasst')::text, false);
set role authenticated;
select public.save_attendance(tests.v('ar_old'), tests.marks(array['arlaty', 'excused', 'own_1', null]));
select tests.eq('an assistant can now change 10 days ago, with the club''s own reason',
  (select count(*) from public.session_roster(tests.v('ar_old')) where excuse_reason = 'own_1'), 1);
select public.save_attendance(tests.v('ar_recent'),
  tests.marks(array['arlaty', 'late', null, null, 'arearly', 'early_up', null, null]));
reset role;

select set_config('request.jwt.claim.sub', tests.who('rlparent')::text, false);
set role authenticated;
select tests.eq('a parent reads the rules', (select count(*) from public.club_attendance_rules where edit_days = 14), 1);
select tests.eq('a parent gives the club''s own reason',
  public.report_absence(tests.v('arlaty'), array[tests.v('ar_next')], 'own_1', null), 1);
select tests.fails('...but not a made-up one',
  format('select public.report_absence(%L, array[%L]::uuid[], ''party'', null)', tests.v('arlaty'), tests.v('ar_next')));
reset role;
select tests.add_person('rlkid');
update public.swimmers set user_id = tests.who('rlkid') where id = tests.v('arlaty');
select set_config('request.jwt.claim.sub', tests.who('rlkid')::text, false);
select public.report_absence(tests.v('arlaty'), array[tests.v('ar_next')], 'own_1', 'Beach');
select tests.eq('the alert to the parent has the club''s name for the reason',
  (select count(*) from public.notifications where user_id = tests.who('rlparent')
      and kind = 'absence' and body like '%Reason: Holiday - Beach'), 1);
update public.swimmers set user_id = null where id = tests.v('arlaty');
select set_config('request.jwt.claim.sub', tests.who('rlparent')::text, false);
set role authenticated;
reset role;
select set_config('request.jwt.claim.sub', tests.who('rloutsider')::text, false);
set role authenticated;
select tests.eq('someone outside the club can''t read them', (select count(*) from public.club_attendance_rules), 0);
reset role;

-- What the marks count for: late 0.75 + early-up 0.25 of 2 = 50%, then with
-- late 1 and early-up 0.75 it is 87.5%.
insert into public.schools (name) values ('Rules School');
update public.clubs set school_id = (select id from public.schools where name = 'Rules School') where id = tests.v('arclub');
create function tests.ar_percent() returns numeric language sql as $$
  select attendance_pct from public.school_club_stats((select id from public.schools where name = 'Rules School'),
    public.club_today(tests.v('arclub')) - 5, public.club_today(tests.v('arclub'))) where club_id = tests.v('arclub')
$$;
insert into public.school_admins (school_id, user_id) values
  ((select id from public.schools where name = 'Rules School'), tests.who('rlschool'));
select set_config('request.jwt.claim.sub', tests.who('rlschool')::text, false);
select tests.ok('the school dashboard uses the club''s numbers', tests.ar_percent() = 50);
update public.club_attendance_rules set late_worth = 1, early_up_worth = 0.75 where club_id = tests.v('arclub');
select tests.ok('...and the new ones after a change', tests.ar_percent() = 87.5);
select set_config('request.jwt.claim.sub', tests.who('rlhead')::text, false);
set role authenticated;
select public.set_attendance_rules(tests.v('arclub'), null, null, null);
reset role;
select set_config('request.jwt.claim.sub', tests.who('rlschool')::text, false);
select tests.ok('back to half', tests.ar_percent() = 50);
select tests.eq('...and to 7 days', public.attendance_edit_days(tests.v('arclub')), 7);
