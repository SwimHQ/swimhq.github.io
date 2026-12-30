-- Checks the 2026-12-08 update: the 7 PM "attendance not taken yet"
-- reminder for coaches.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up: an approved club, head coach + two assistants, three
-- groups (one with a coach in charge, one with none, one with nobody in
-- it), and sessions today =====
select tests.add_person(n) from unnest(array['arhead','arasst','arother','arpar']) n;
select set_config('request.jwt.claim.sub', tests.who('arhead')::text, false);
set role authenticated;
select tests.set_v('arclub', public.register_club('Antique Albacores'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_club(tests.v('arclub'));
reset role;
insert into public.club_members (club_id, user_id, role) values
  (tests.v('arclub'), tests.who('arasst'), 'assistant_coach'),
  (tests.v('arclub'), tests.who('arother'), 'assistant_coach'),
  (tests.v('arclub'), tests.who('arpar'), 'parent');
insert into public.groups (club_id, name, level) values
  (tests.v('arclub'), 'AR Varsity', 3), (tests.v('arclub'), 'AR Juniors', 2), (tests.v('arclub'), 'AR Empty', 1);
select tests.set_v('arvar', (select id from public.groups where name = 'AR Varsity'));
select tests.set_v('arjun', (select id from public.groups where name = 'AR Juniors'));
select tests.set_v('aremp', (select id from public.groups where name = 'AR Empty'));
insert into public.group_coaches (group_id, club_id, user_id)
values (tests.v('arvar'), tests.v('arclub'), tests.who('arasst'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('arclub'), 'Rio', 'Santos', '2011-02-02', 'male', tests.v('arvar'), current_date - 30),
       (tests.v('arclub'), 'Lea', 'Santos', '2014-04-04', 'female', tests.v('arjun'), current_date - 30);
select tests.set_v('rio', (select id from public.swimmers where first_name = 'Rio' and last_name = 'Santos'));
select tests.set_v('lea', (select id from public.swimmers where first_name = 'Lea' and last_name = 'Santos'));

insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label, status) values
  (tests.v('arclub'), tests.v('arvar'), public.club_today(tests.v('arclub')), '05:00', '07:00', 'AR var am', 'scheduled'),
  (tests.v('arclub'), tests.v('arvar'), public.club_today(tests.v('arclub')), '16:00', '18:00', 'AR var pm', 'scheduled'),
  (tests.v('arclub'), tests.v('arvar'), public.club_today(tests.v('arclub')), '20:00', '21:00', 'AR var late', 'scheduled'),
  (tests.v('arclub'), tests.v('arjun'), public.club_today(tests.v('arclub')), '15:30', '17:00', 'AR jun', 'scheduled'),
  (tests.v('arclub'), tests.v('arjun'), public.club_today(tests.v('arclub')), '06:00', '07:00', 'AR jun off', 'cancelled'),
  (tests.v('arclub'), tests.v('aremp'), public.club_today(tests.v('arclub')), '15:00', '16:00', 'AR empty', 'scheduled'),
  (tests.v('arclub'), tests.v('arvar'), public.club_today(tests.v('arclub')) - 1, '16:00', '18:00', 'AR var yday', 'scheduled');

-- The morning Varsity session was taken.
insert into public.attendance (club_id, session_id, swimmer_id, status, marked_by)
values (tests.v('arclub'), (select id from public.sessions where label = 'AR var am'), tests.v('rio'),
        'present', tests.who('arasst'));

create function tests.ar_at(p_time time) returns timestamptz language sql stable as $$
  select (public.club_today(tests.v('arclub')) + p_time) at time zone 'Asia/Manila'
$$;

-- ===== 1. Nothing before 7 PM =====
select public.send_attendance_reminders(tests.ar_at('18:30'));
select tests.eq('no reminder at 6:30 PM',
  (select count(*) from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub')), 0);

-- ===== 2. At 7 PM =====
select public.send_attendance_reminders(tests.ar_at('19:00'));
select tests.ok('the Varsity coach hears about the untaken Varsity session only',
  (select title = 'Attendance not taken yet' and body = 'Today: AR Varsity 4:00 PM. Please take attendance before you forget.'
     from public.notifications where kind = 'attendance_reminder' and user_id = tests.who('arasst')));
select tests.ok('the head coach hears about Juniors (no coach in charge)',
  (select body = 'Today: AR Juniors 3:30 PM. Please take attendance before you forget.'
     from public.notifications where kind = 'attendance_reminder' and user_id = tests.who('arhead')));
select tests.eq('nobody else gets one (other coach, parent)',
  (select count(*) from public.notifications where kind = 'attendance_reminder'
    and user_id in (tests.who('arother'), tests.who('arpar'))), 0);
select tests.eq('one reminder per coach',
  (select count(*) from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub')), 2);

-- ===== 3. Only once a day =====
select public.send_attendance_reminders(tests.ar_at('19:30'));
select tests.eq('running again the same evening sends nothing new',
  (select count(*) from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub')), 2);

-- ===== 4. Head coach in charge of two groups gets one combined reminder =====
delete from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub');
delete from public.attendance_reminder_runs where club_id = tests.v('arclub');
delete from public.group_coaches where group_id = tests.v('arvar');
select public.send_attendance_reminders(tests.ar_at('19:10'));
select tests.ok('head coach gets both sessions in one, earliest first',
  (select title = '2 sessions with no attendance yet'
          and body = 'Today: AR Juniors 3:30 PM, AR Varsity 4:00 PM. Please take attendance before you forget.'
     from public.notifications where kind = 'attendance_reminder' and user_id = tests.who('arhead')));

-- ===== The club's own hour, or no reminder =====
create function tests.ar_reminded(p_hour integer, p_at time) returns bigint language plpgsql as $$
begin
  delete from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub');
  delete from public.attendance_reminder_runs where club_id = tests.v('arclub');
  insert into public.club_attendance_rules (club_id, reasons, reminder_hour)
  values (tests.v('arclub'), '[]', p_hour) on conflict (club_id) do update set reminder_hour = p_hour;
  perform public.send_attendance_reminders(tests.ar_at(p_at));
  return (select count(*) from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub'));
end $$;
select tests.eq('a 9 PM club hears nothing at 7 PM', tests.ar_reminded(21, '19:00'), 0);
select tests.eq('...but does at 9 PM', tests.ar_reminded(21, '21:00'), 1);
select tests.eq('no hour, no reminder', tests.ar_reminded(null, '19:00'), 0);
delete from public.club_attendance_rules where club_id = tests.v('arclub');
drop function tests.ar_reminded(integer, time);

-- ===== 5. All taken = no reminder =====
delete from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub');
delete from public.attendance_reminder_runs where club_id = tests.v('arclub');
insert into public.attendance (club_id, session_id, swimmer_id, status, marked_by)
select tests.v('arclub'), s.id, sw, 'present', tests.who('arhead')
  from public.sessions s, lateral (select case s.group_id when tests.v('arvar') then tests.v('rio') else tests.v('lea') end as sw) x
 where s.label in ('AR var pm', 'AR jun');
select public.send_attendance_reminders(tests.ar_at('19:10'));
select tests.eq('no reminders once every session is taken',
  (select count(*) from public.notifications where kind = 'attendance_reminder' and club_id = tests.v('arclub')), 0);

-- ===== 6. The app can't call it or read the run log =====
select set_config('request.jwt.claim.sub', tests.who('arhead')::text, false);
set role authenticated;
select tests.fails('coaches can''t trigger reminders', 'select public.send_attendance_reminders()');
select tests.fails('coaches can''t read the run log', 'select * from public.attendance_reminder_runs');
reset role;

drop function tests.ar_at(time);

\echo 'All attendance reminder tests passed.'
