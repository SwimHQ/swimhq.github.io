-- Checks the Saturday playday game: two groups' Monday to Friday marks as
-- one percentage, swimmers who train elsewhere left out, and who may see
-- and change what. Has its own club; everything is undone at the end.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

select tests.add_person(n) from unnest(array['pdhead', 'pdasst', 'pdkid', 'pdpar', 'pdother']) n;
insert into public.clubs (name, status) values ('Playday Club', 'approved'), ('Playday Other', 'approved');
select tests.set_v('pdclub', (select id from public.clubs where name = 'Playday Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('pdclub'), tests.who('pdhead'), 'head_coach'),
  (tests.v('pdclub'), tests.who('pdasst'), 'assistant_coach'),
  (tests.v('pdclub'), tests.who('pdkid'), 'swimmer'),
  (tests.v('pdclub'), tests.who('pdpar'), 'parent'),
  ((select id from public.clubs where name = 'Playday Other'), tests.who('pdother'), 'head_coach');
insert into public.groups (club_id, name, level) values
  (tests.v('pdclub'), 'PRed', 4), (tests.v('pdclub'), 'PBlue', 3), (tests.v('pdclub'), 'PTiny', 1),
  ((select id from public.clubs where name = 'Playday Other'), 'PElse', 1);
select tests.set_v(lower(name), id) from public.groups where name in ('PRed', 'PBlue', 'PTiny', 'PElse');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, user_id) values
  (tests.v('pdclub'), 'Pdkid', 'P', '2010-01-01', 'male', tests.v('pred'), tests.who('pdkid')),
  (tests.v('pdclub'), 'Pdmate', 'P', '2010-01-01', 'male', tests.v('pblue'), null),
  (tests.v('pdclub'), 'Pdaway', 'P', '2010-01-01', 'male', tests.v('pblue'), null),
  (tests.v('pdclub'), 'Pdtiny', 'P', '2018-01-01', 'male', tests.v('ptiny'), null);
select tests.set_v(lower(first_name), id) from public.swimmers where club_id = tests.v('pdclub');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('pdclub'), tests.v('pdtiny'), tests.who('pdpar'));

-- The game reads "today", so the test sets it: a Wednesday to begin with.
create temp table pd_today (d date);
insert into pd_today values ('2026-12-09');
grant select on pd_today to public;
create or replace function public.club_today(p_club_id uuid) returns date language sql stable as $$ select d from pd_today $$;

-- A session on day n of the week (0 = Monday), and a mark at it.
create function tests.pd_session(p_group text, p_day integer) returns void language sql as $$
  insert into public.sessions (club_id, group_id, session_date, start_time, end_time)
  values (tests.v('pdclub'), tests.v(p_group), date '2026-12-07' + p_day, '16:00', '17:00') $$;
create function tests.pd_mark(p_swimmer text, p_group text, p_day integer, p_status text) returns void language sql as $$
  insert into public.attendance (club_id, session_id, swimmer_id, status, excuse_reason)
  select s.club_id, s.id, tests.v(p_swimmer), p_status::public.attendance_status, case when p_status = 'excused' then 'school' end::public.excuse_reason
    from public.sessions s where s.group_id = tests.v(p_group) and s.session_date = date '2026-12-07' + p_day $$;
select tests.pd_session(g, n) from unnest(array['pred', 'pblue']) g, generate_series(0, 5) n;

-- ===== Setting it up =====
select set_config('request.jwt.claim.sub', tests.who('pdasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t set up the game',
  format('select public.save_playday_team(%L, null, array[%L]::uuid[], 60, false)', tests.v('pdclub'), tests.v('pred')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdhead')::text, false);
set role authenticated;
select tests.set_v('pdteam', public.save_playday_team(tests.v('pdclub'), null, array[tests.v('pred'), tests.v('pblue')], 60, false));
select tests.set_v('pdfun', public.save_playday_team(tests.v('pdclub'), null, array[tests.v('ptiny')], 60, true));
select tests.fails('a group can''t play twice',
  format('select public.save_playday_team(%L, null, array[%L]::uuid[], 60, false)', tests.v('pdclub'), tests.v('pred')));
select tests.fails('no groups from another club',
  format('select public.save_playday_team(%L, null, array[%L]::uuid[], 60, false)', tests.v('pdclub'), tests.v('pelse')));
select tests.ok('nothing marked yet: no percentage, not decided',
  (select percent is null and not is_final and not is_playday and group_names = array['PRed', 'PBlue']
          and saturday = '2026-12-12' and cardinality(saturday_group_ids) = 2
     from public.club_playday(tests.v('pdclub')) where not always_fun));
select tests.ok('the always fun group is always on',
  (select is_playday from public.club_playday(tests.v('pdclub')) where always_fun));
reset role;

-- ===== Adding up: 3 + 1.5 of 8 so far (excused left out) =====
select tests.pd_mark('pdkid', 'pred', 0, 'present'), tests.pd_mark('pdkid', 'pred', 1, 'present'), tests.pd_mark('pdkid', 'pred', 2, 'present');
select tests.pd_mark('pdmate', 'pblue', 0, 'present'), tests.pd_mark('pdmate', 'pblue', 1, 'late'), tests.pd_mark('pdmate', 'pblue', 2, 'excused');
select tests.pd_mark('pdaway', 'pblue', n, 'absent') from generate_series(0, 2) n;
-- Friday's marks were put in ahead for a meet: not counted before Friday.
select tests.pd_mark('pdkid', 'pred', 4, 'competition');

select set_config('request.jwt.claim.sub', tests.who('pdkid')::text, false);
set role authenticated;
select tests.ok('both groups are one percentage: 4.5 of 8 = 56%',
  (select percent = 56 and not is_playday and not is_final from public.swimmer_playday(tests.v('pdkid')) where is_own));
select tests.eq('the always fun group isn''t in the race', (select count(*) from public.swimmer_playday(tests.v('pdkid'))), 1);
select tests.eq('a swimmer can''t ask for a teammate', (select count(*) from public.swimmer_playday(tests.v('pdmate'))), 0);
select tests.eq('a swimmer can''t see who trains elsewhere', (select count(*) from public.training_elsewhere), 0);
select tests.fails('a swimmer can''t mark anyone', format('select public.set_training_elsewhere(%L, true)', tests.v('pdaway')));
select tests.fails('a swimmer can''t see every team', format('select * from public.club_playday(%L)', tests.v('pdclub')));
select tests.fails('a swimmer can''t read the teams table', 'select * from public.playday_teams');
select tests.fails('nobody calls the sums directly', format('select * from public.work_out_playday(%L)', tests.v('pdclub')));
reset role;

-- ===== The swimmer who trains elsewhere stops counting: 4.5 of 5 =====
select set_config('request.jwt.claim.sub', tests.who('pdother')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t mark', format('select public.set_training_elsewhere(%L, true)', tests.v('pdaway')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdasst')::text, false);
set role authenticated;
select public.set_training_elsewhere(tests.v('pdaway'), true);
select public.set_training_elsewhere(tests.v('pdaway'), true);
select tests.eq('coaches see who is marked', (select count(*) from public.training_elsewhere), 1);
select tests.ok('left out of the percentage: 4.5 of 5 = 90%',
  (select percent = 90 and is_playday and not is_final from public.swimmer_playday(tests.v('pdmate')) where is_own));
select tests.eq('their own attendance stays',
  (select count(*) from public.swimmer_attendance(tests.v('pdaway'), '2026-12-01', '2026-12-31')), 3);
select public.set_training_elsewhere(tests.v('pdaway'), false);
select tests.ok('and they count again when the mark is taken off',
  (select percent = 56 from public.swimmer_playday(tests.v('pdmate')) where is_own));
select public.set_training_elsewhere(tests.v('pdaway'), true);
reset role;

-- ===== The end of the week =====
select tests.pd_mark('pdkid', 'pred', 3, 'absent'), tests.pd_mark('pdmate', 'pblue', 3, 'absent'), tests.pd_mark('pdmate', 'pblue', 4, 'absent');
update pd_today set d = '2026-12-11';
create function tests.pd_score() returns text language sql as $$
  select concat_ws(' ', percent, case when is_final then 'final' end, case when is_playday then 'playday' end)
    from public.work_out_playday(tests.v('pdclub'), tests.v('pdteam')) $$;
select tests.ok('Friday only has meet marks in one group: 5.5 of 9, not decided', tests.pd_score() = '61 playday');
update public.attendance set status = 'present' where swimmer_id = tests.v('pdkid')
   and session_id in (select id from public.sessions where session_date = '2026-12-11');
select tests.ok('all of Friday taken: decided', tests.pd_score() = '61 final playday');
-- 59.x% is under the goal, and never shows as 60. 6 of 10 is on it.
update public.attendance set status = 'late' where swimmer_id = tests.v('pdkid')
   and session_id in (select id from public.sessions where session_date = '2026-12-11');
select tests.ok('5 of 9 is 55%: regular training', tests.pd_score() = '55 final');
update public.attendance set status = 'present', excuse_reason = null where swimmer_id = tests.v('pdmate')
   and session_id in (select id from public.sessions where session_date = '2026-12-09');
select tests.ok('exactly 60% is enough', tests.pd_score() = '60 final playday');
update pd_today set d = '2026-12-13';
select tests.pd_mark('pdkid', 'pred', 5, 'absent');
select tests.ok('Saturday''s own marks don''t count, and Sunday still shows this week', tests.pd_score() = '60 final playday');
update pd_today set d = '2026-12-14';
select tests.ok('Monday starts again from nothing', tests.pd_score() = '');

-- ===== Two teams race, and each swimmer sees both =====
insert into public.groups (club_id, name, level) values (tests.v('pdclub'), 'PGreen', 2);
select tests.set_v('pgreen', (select id from public.groups where name = 'PGreen'));
insert into public.playday_teams (club_id) values (tests.v('pdclub'));
insert into public.playday_team_groups (group_id, team_id, club_id)
select tests.v('pgreen'), t.id, t.club_id from public.playday_teams t
 where t.club_id = tests.v('pdclub') and not exists (select 1 from public.playday_team_groups g where g.team_id = t.id);
select set_config('request.jwt.claim.sub', tests.who('pdkid')::text, false);
set role authenticated;
select tests.ok('both teams, their own first and marked',
  (select array_agg(group_names[1] || is_own::text) = array['PRedtrue', 'PGreenfalse'] from public.swimmer_playday(tests.v('pdkid'))));
reset role;
delete from public.playday_teams where id = (select team_id from public.playday_team_groups where group_id = tests.v('pgreen'));

-- ===== Turning the game off and on =====
select set_config('request.jwt.claim.sub', tests.who('pdasst')::text, false);
set role authenticated;
select tests.ok('the game starts out on, and any coach can see that', public.playday_is_on(tests.v('pdclub')));
select tests.fails('a plain assistant can''t turn it off', format('select public.set_playday_on(%L, false)', tests.v('pdclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdother')::text, false);
set role authenticated;
select tests.fails('nor can another club''s head coach', format('select public.set_playday_on(%L, false)', tests.v('pdclub')));
select tests.fails('who can''t see it either', format('select public.playday_is_on(%L)', tests.v('pdclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdhead')::text, false);
set role authenticated;
select public.set_playday_on(tests.v('pdclub'), false);
select public.set_playday_on(tests.v('pdclub'), false);
select tests.ok('off', not public.playday_is_on(tests.v('pdclub')));
select tests.eq('coaches keep the teams', (select count(*) from public.club_playday(tests.v('pdclub'))), 2);
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdkid')::text, false);
set role authenticated;
select tests.eq('swimmers see no race while it is off', (select count(*) from public.swimmer_playday(tests.v('pdkid'))), 0);
select tests.fails('a swimmer can''t turn it on', format('select public.set_playday_on(%L, true)', tests.v('pdclub')));
select tests.fails('or read who turned it off', 'select * from public.playday_off');
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdhead')::text, false);
set role authenticated;
select public.set_playday_on(tests.v('pdclub'), true);
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdkid')::text, false);
set role authenticated;
select tests.eq('on again: the race is back', (select count(*) from public.swimmer_playday(tests.v('pdkid'))), 1);
reset role;

-- ===== Parents, and removing it =====
select set_config('request.jwt.claim.sub', tests.who('pdpar')::text, false);
set role authenticated;
select tests.ok('a parent sees their child''s groups', (select always_fun from public.swimmer_playday(tests.v('pdtiny'))));
select tests.eq('but not another child''s', (select count(*) from public.swimmer_playday(tests.v('pdkid'))), 0);
select tests.fails('a parent can''t remove it', format('select public.delete_playday_team(%L)', tests.v('pdteam')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('pdhead')::text, false);
set role authenticated;
select public.save_playday_team(tests.v('pdclub'), tests.v('pdteam'), array[tests.v('pblue')], 75, false);
select tests.ok('changing a team', (select goal = 75 and group_names = array['PBlue'] from public.club_playday(tests.v('pdclub')) where not always_fun));
select public.delete_playday_team(tests.v('pdteam'));
select tests.eq('removed', (select count(*) from public.club_playday(tests.v('pdclub'))), 1);
reset role;

rollback;
\echo 'All Saturday playday tests passed.'
