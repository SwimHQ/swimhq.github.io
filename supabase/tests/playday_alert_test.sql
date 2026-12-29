-- Checks the Thursday playday alert: when it is sent, who gets it, and
-- what it says. Has its own club; everything is undone at the end.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

select tests.add_person(n) from unnest(array['pahead', 'pakid', 'pamate', 'paaway', 'pasick', 'pabusy', 'pafun', 'paoff', 'papar']) n;
insert into public.clubs (name, status) values ('Alert Club', 'approved');
select tests.set_v('paclub', (select id from public.clubs where name = 'Alert Club'));
insert into public.club_members (club_id, user_id, role)
select tests.v('paclub'), tests.who(n), case n when 'pahead' then 'head_coach' when 'papar' then 'parent' else 'swimmer' end::public.club_role
  from unnest(array['pahead', 'pakid', 'pamate', 'paaway', 'pasick', 'pabusy', 'pafun', 'paoff', 'papar']) n;
insert into public.groups (club_id, name, level)
select tests.v('paclub'), n, 1 from unnest(array['PaOne', 'PaTwo', 'PaAlways', 'PaNoFri']) n;
select tests.set_v(lower(name), id) from public.groups where club_id = tests.v('paclub');
-- PaNoFri runs with the others, but has no training on Friday.
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, user_id)
select tests.v('paclub'), initcap(n), 'P', '2010-01-01', 'male', tests.v(g), tests.who(n)
  from (values ('pakid', 'paone'), ('pamate', 'patwo'), ('paaway', 'paone'), ('pasick', 'paone'),
               ('pabusy', 'paone'), ('pafun', 'paalways'), ('paoff', 'panofri')) x (n, g);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
values (tests.v('paclub'), 'Panologin', 'P', '2010-01-01', 'male', tests.v('paone'));
select tests.set_v(lower(first_name), id) from public.swimmers where club_id = tests.v('paclub');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('paclub'), tests.v('pakid'), tests.who('papar'));

create temp table pa_today (d date);
insert into pa_today values ('2026-12-10');
grant select on pa_today to public;
create or replace function public.club_today(p_club_id uuid) returns date language sql stable as $$ select d from pa_today $$;

-- Monday to Saturday, 7 to 12 December 2026.
insert into public.sessions (club_id, group_id, session_date, start_time, end_time)
select tests.v('paclub'), tests.v(g), date '2026-12-07' + n, '16:00', '17:00'
  from unnest(array['paone', 'patwo', 'paalways', 'panofri']) g, generate_series(0, 5) n
 where not (g = 'panofri' and n = 4) and not (g = 'patwo' and n = 5);
create function tests.pa_session(p_group text, p_day integer) returns uuid language sql as $$
  select id from public.sessions where group_id = tests.v(p_group) and session_date = date '2026-12-07' + p_day $$;

with t as (
  insert into public.playday_teams (club_id, always_fun) values (tests.v('paclub'), false) returning id)
insert into public.playday_team_groups (group_id, team_id, club_id)
select tests.v(g), t.id, tests.v('paclub') from t, unnest(array['paone', 'patwo', 'panofri']) g;
with t as (
  insert into public.playday_teams (club_id, always_fun) values (tests.v('paclub'), true) returning id)
insert into public.playday_team_groups (group_id, team_id, club_id)
select tests.v('paalways'), t.id, tests.v('paclub') from t;

insert into public.training_elsewhere (swimmer_id, club_id) values (tests.v('paaway'), tests.v('paclub'));
insert into public.swimmer_breaks (swimmer_id, club_id, missed_from, inactive_on, automatic)
values (tests.v('pasick'), tests.v('paclub'), '2026-11-01', '2026-11-20', false);
insert into public.absence_notices (session_id, swimmer_id, club_id, reason)
values (tests.pa_session('paone', 4), tests.v('pabusy'), tests.v('paclub'), 'school');

create function tests.pa_at(p_day date, p_time time) returns timestamptz language sql stable as $$
  select (p_day + p_time) at time zone 'Asia/Manila' $$;
create function tests.pa_got() returns text language sql as $$
  select coalesce(string_agg(s.first_name, ' ' order by s.first_name), '')
    from public.notifications n left join public.swimmers s on s.user_id = n.user_id
   where n.club_id = tests.v('paclub') and n.kind = 'playday' $$;
create function tests.pa_text(p_who text) returns text language sql as $$
  select title || ' | ' || body from public.notifications
   where club_id = tests.v('paclub') and kind = 'playday' and user_id = tests.who(p_who) $$;
-- Forgets what was sent, to send again.
create function tests.pa_again() returns void language sql as $$
  delete from public.notifications where club_id = tests.v('paclub') and kind = 'playday';
  delete from public.playday_alert_runs where club_id = tests.v('paclub') $$;
delete from public.notifications where club_id = tests.v('paclub');

-- ===== When =====
select public.send_playday_alerts(tests.pa_at('2026-12-10', '20:00'));
select tests.ok('no attendance taken this week: nothing to say', tests.pa_got() = '');
select tests.pa_again();
-- 4 marks for pakid and 4 for pamate; 4 and a half of 8 = 56%.
insert into public.attendance (club_id, session_id, swimmer_id, status)
select tests.v('paclub'), tests.pa_session('paone', n), tests.v('pakid'),
       case when n < 3 then 'present' else 'late' end::public.attendance_status from generate_series(0, 3) n;
insert into public.attendance (club_id, session_id, swimmer_id, status)
select tests.v('paclub'), tests.pa_session('patwo', n), tests.v('pamate'),
       case when n < 1 then 'present' else 'absent' end::public.attendance_status from generate_series(0, 3) n;
select public.send_playday_alerts(tests.pa_at('2026-12-10', '19:59'));
select public.send_playday_alerts(tests.pa_at('2026-12-10', '21:00'));
select public.send_playday_alerts(tests.pa_at('2026-12-09', '20:00'));
select public.send_playday_alerts(tests.pa_at('2026-12-11', '20:00'));
select tests.ok('only on Thursday, from 8 to 9 PM', tests.pa_got() = '');
insert into public.playday_off (club_id) values (tests.v('paclub'));
select public.send_playday_alerts(tests.pa_at('2026-12-10', '20:00'));
select tests.ok('nothing while the game is off', tests.pa_got() = '');
delete from public.playday_off where club_id = tests.v('paclub');

-- ===== Who, and what it says =====
select public.send_playday_alerts(tests.pa_at('2026-12-10', '20:00'));
-- Not: the parent, always fun, no Friday training, trains elsewhere,
-- inactive, said they can't make it, no login.
select tests.ok('swimmers who can still change it: ' || tests.pa_got(), tests.pa_got() = 'Pakid Pamate');
select tests.ok('close to the finish line',
  tests.pa_text('pakid') = 'Almost there! | Your team is at 56% and the finish line is 60%. Friday''s training decides if Saturday is relay / playday!');
select tests.ok('no Saturday training: no playday is promised',
  tests.pa_text('pamate') = 'Almost there! | Your team is at 56% and the finish line is 60%. Friday''s training decides the race!');
select public.send_playday_alerts(tests.pa_at('2026-12-10', '20:30'));
select tests.eq('only once', (select count(*) from public.notifications where club_id = tests.v('paclub') and kind = 'playday'), 2);

select tests.pa_again();
update public.attendance set status = 'present' where session_id = tests.pa_session('patwo', 1);
select public.send_playday_alerts(tests.pa_at('2026-12-10', '20:00'));
select tests.ok('past the finish line',
  tests.pa_text('pakid') = 'Your horse is past the finish line! | Your team is at 68%. Stay at 60% or more on Friday and Saturday is relay / playday!');

select tests.pa_again();
update public.attendance set status = 'absent' where club_id = tests.v('paclub') and swimmer_id = tests.v('pamate');
select public.send_playday_alerts(tests.pa_at('2026-12-10', '20:00'));
select tests.ok('far away: never says Friday can win it',
  tests.pa_text('pakid') = 'Friday is the last day of the race | Your team is at 43% and the finish line is 60%. Come to training on Friday and push your horse further!');

select tests.pa_again();
update public.sessions set status = 'cancelled' where id = tests.pa_session('paone', 4);
delete from public.notifications where club_id = tests.v('paclub');
select public.send_playday_alerts(tests.pa_at('2026-12-10', '20:00'));
select tests.ok('Friday cancelled for one group', tests.pa_got() = 'Pamate');

select set_config('request.jwt.claim.sub', tests.who('pahead')::text, false);
set role authenticated;
select tests.fails('nobody can send it by hand', 'select public.send_playday_alerts()');
reset role;

rollback;
\echo 'All playday alert tests passed.'
