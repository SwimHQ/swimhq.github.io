-- Checks the saved Hall of Fame and leaderboards: they always show the same
-- as working the list out from scratch, after every kind of change, and
-- nobody can reach the saved copies directly. (Reuses the helpers of the
-- earlier tests. The changes are saved one by one, not inside one big
-- transaction, because a list is never saved halfway through a save.)
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['vcoach', 'vparent', 'voutsider']) n;
insert into public.clubs (name, status) values ('Saved Lists Club', 'approved'), ('Saved Lists Club Two', 'approved');
select tests.set_v('clubV', (select id from public.clubs where name = 'Saved Lists Club'));
select tests.set_v('clubW', (select id from public.clubs where name = 'Saved Lists Club Two'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubV'), tests.who('vcoach'), 'head_coach'),
  (tests.v('clubV'), tests.who('vparent'), 'parent'),
  (tests.v('clubW'), tests.who('voutsider'), 'head_coach');
insert into public.groups (club_id, name, level) values (tests.v('clubV'), 'VGold', 3), (tests.v('clubV'), 'VBlue', 2);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
select tests.v('clubV'), n, 'Saver', '2012-01-01', case when n in ('Uno', 'Dos') then 'male' else 'female' end::public.swimmer_gender,
       (select id from public.groups where name = 'VGold')
  from unnest(array['Uno', 'Dos', 'Tres', 'Cuatro']) n;
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
select club_id, id, tests.who('vparent') from public.swimmers where club_id = tests.v('clubV') and first_name = 'Uno';
insert into public.weekly_sessions (club_id, group_id, weekday, start_time, end_time, starts_on)
values (tests.v('clubV'), (select id from public.groups where name = 'VGold'), 1, '06:00', '08:00', '2026-01-01');
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, weekly_session_id)
select tests.v('clubV'), w.group_id, d, '06:00', '08:00', w.id
  from public.weekly_sessions w, unnest(array['2026-02-02', '2026-02-09', '2026-02-16', '2026-02-23']::date[]) d
 where w.club_id = tests.v('clubV');
insert into public.attendance (club_id, session_id, swimmer_id, status)
select s.club_id, s.id, w.id, 'present' from public.sessions s join public.swimmers w on w.club_id = s.club_id
 where s.club_id = tests.v('clubV');
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, seed_cs, meet_name, swim_date, source)
select w.club_id, w.id, 'lcm', 'free', 50, 3000 + length(w.first_name) * 10, 3300, 'Saver Cup', '2026-03-01', 'manual'
  from public.swimmers w where w.club_id = tests.v('clubV');

-- How many rows of the three lists differ from working them out now (order
-- included), and how many rows there are.
create function tests.saved_diff(p_club uuid) returns bigint language plpgsql as $$
declare
  v_names boolean := public.leaderboard_shows_names(p_club);
  a text; b text;
begin
  select string_agg(r::text, '|') into a from public.team_records(p_club) r;
  select string_agg(r::text, '|') into b from public.work_out_team_records(p_club) r;
  if a is distinct from b then return 1; end if;
  select string_agg(r::text, '|') into a from public.season_attendance_leaderboard(p_club, 2026) r;
  select string_agg(r::text, '|') into b from public.work_out_season_attendance(p_club, 2026, v_names) r;
  if a is distinct from b then return 2; end if;
  select string_agg(r::text, '|') into a from public.season_improvement_leaderboard(p_club, 2026) r;
  select string_agg(r::text, '|') into b from public.work_out_season_improvement(p_club, 2026, v_names) r;
  if a is distinct from b then return 3; end if;
  return 0;
end $$;

select set_config('request.jwt.claim.sub', tests.who('vcoach')::text, false);
select tests.eq('the saved lists are right the first time', tests.saved_diff(tests.v('clubV')), 0);
select tests.eq('...and they are not empty',
  (select (count(*) > 0)::int from public.team_records(tests.v('clubV')))::bigint
  + (select count(*) from public.season_attendance_leaderboard(tests.v('clubV'), 2026))
  + (select count(*) from public.season_improvement_leaderboard(tests.v('clubV'), 2026)), 9);
select tests.eq('three lists are saved for the club',
  (select count(*) from public.club_saved_lists where club_id = tests.v('clubV')), 3);

-- The saved copy is really used: change it by hand and it shows.
update public.club_saved_lists set rows = '[]' where club_id = tests.v('clubV') and list = 'records';
select tests.eq('nothing changed, so the saved list is reused',
  (select count(*) from public.team_records(tests.v('clubV'))), 0);

-- Every kind of change makes a new list. Each step is saved on its own.
update public.swim_results set time_cs = 2500 where club_id = tests.v('clubV') and swimmer_id = (select id from public.swimmers where club_id = tests.v('clubV') and first_name = 'Dos');
select tests.eq('after a time is corrected', tests.saved_diff(tests.v('clubV')), 0);
select tests.eq('...the new time is in the Hall of Fame',
  (select count(*) from public.team_records(tests.v('clubV')) where time_cs = 2500 and age is null), 1);
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, seed_cs, meet_name, swim_date, source)
select club_id, id, 'scm', 'back', 100, 7000, 7500, 'Saver Cup', '2026-03-01', 'manual' from public.swimmers where club_id = tests.v('clubV') and first_name = 'Uno';
select tests.eq('after a time is added', tests.saved_diff(tests.v('clubV')), 0);
delete from public.swim_results where club_id = tests.v('clubV') and time_cs = 2500;
select tests.eq('after a time is deleted', tests.saved_diff(tests.v('clubV')), 0);
update public.attendance set status = 'absent' where club_id = tests.v('clubV') and swimmer_id = (select id from public.swimmers where club_id = tests.v('clubV') and first_name = 'Tres')
   and session_id = (select id from public.sessions where club_id = tests.v('clubV') and session_date = '2026-02-02');
select tests.eq('after an attendance mark changes', tests.saved_diff(tests.v('clubV')), 0);
select tests.eq('...the leaderboard shows it',
  (select percent::bigint from public.season_attendance_leaderboard(tests.v('clubV'), 2026) where swimmer_name = 'Tres Saver'), 75);
update public.weekly_sessions set for_selected = true, selected_from = '2026-02-10' where club_id = tests.v('clubV');
select tests.eq('after a weekly session becomes extra', tests.saved_diff(tests.v('clubV')), 0);
update public.sessions set session_date = '2025-02-23' where club_id = tests.v('clubV') and session_date = '2026-02-23';
select tests.eq('after a session moves to another year', tests.saved_diff(tests.v('clubV')), 0);
delete from public.attendance where session_id = (select id from public.sessions where club_id = tests.v('clubV') and session_date = '2026-02-16');
delete from public.sessions where club_id = tests.v('clubV') and session_date = '2026-02-16';
select tests.eq('after a session and its marks are deleted', tests.saved_diff(tests.v('clubV')), 0);
update public.swimmers set first_name = 'Once', birth_date = '2010-01-01', gender = 'female' where club_id = tests.v('clubV') and first_name = 'Uno';
select tests.eq('after a name, birthday and gender are corrected', tests.saved_diff(tests.v('clubV')), 0);
select tests.eq('...the new name shows',
  (select (count(*) > 0)::int from public.team_records(tests.v('clubV')) where swimmer_name = 'Once Saver')::bigint, 1);
update public.groups set name = 'VSilver' where name = 'VGold';
select tests.eq('after a group gets a new name', tests.saved_diff(tests.v('clubV')), 0);
update public.groups set left_out_of_attendance = true where name = 'VBlue';
update public.swimmers set current_group_id = (select id from public.groups where name = 'VBlue') where club_id = tests.v('clubV') and first_name = 'Tres';
select tests.eq('after a swimmer moves to a group that is left out', tests.saved_diff(tests.v('clubV')), 0);
update public.swimmers set status = 'left', left_on = '2026-02-01' where club_id = tests.v('clubV') and first_name = 'Cuatro';
select tests.eq('after a swimmer leaves', tests.saved_diff(tests.v('clubV')), 0);

-- Halfway through a save the list is right, but not kept.
begin;
delete from public.swim_results where club_id = tests.v('clubV');
select tests.eq('in the middle of a save the list is up to date',
  (select count(*) from public.team_records(tests.v('clubV'))), 0);
rollback;
select tests.eq('...and after undoing it nothing wrong is kept', tests.saved_diff(tests.v('clubV')), 0);
begin;
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
select club_id, id, 'lcm', 'fly', 50, 3500, 'Two Step Cup', '2026-04-01', 'manual' from public.swimmers where club_id = tests.v('clubV') and first_name = 'Once';
select count(*) from public.team_records(tests.v('clubV'));
update public.swim_results set time_cs = 3400 where club_id = tests.v('clubV') and meet_name = 'Two Step Cup';
commit;
select tests.eq('two changes in one save, with a look in between', tests.saved_diff(tests.v('clubV')), 0);

-- The nightly tidy-up never brings an old list back.
update public.club_list_changes set created_at = now() - interval '2 days' where club_id = tests.v('clubV');
select tests.eq('the tidy-up removes old notes', (public.tidy_club_list_changes() > 0)::int::bigint, 1);
select tests.eq('...and leaves one per kind',
  (select count(*) from public.club_list_changes where club_id = tests.v('clubV')), 2);
select tests.eq('...and clears the saved copies', (select count(*) from public.club_saved_lists), 0);
select tests.eq('after the tidy-up', tests.saved_diff(tests.v('clubV')), 0);

-- Hidden names stay hidden: families get their own copy without names.
update public.clubs set leaderboard_names_hidden = true where id = tests.v('clubV');
select set_config('request.jwt.claim.sub', tests.who('vparent')::text, false);
set role authenticated;
select tests.eq('a parent sees no names when they are hidden',
  (select count(swimmer_name) + count(swimmer_id) + count(group_name)
     from public.season_attendance_leaderboard(tests.v('clubV'), 2026))
  + (select count(swimmer_name) + count(swimmer_id) + count(group_name)
       from public.season_improvement_leaderboard(tests.v('clubV'), 2026)), 0);
select set_config('request.jwt.claim.sub', tests.who('vcoach')::text, false);
select tests.eq('...the coach still does',
  (select (count(swimmer_name) > 0)::int from public.season_attendance_leaderboard(tests.v('clubV'), 2026))::bigint, 1);

-- Who gets in.
select set_config('request.jwt.claim.sub', tests.who('voutsider')::text, false);
select tests.fails('another club''s coach can''t open the Hall of Fame',
  format('select * from public.team_records(%L)', tests.v('clubV')));
select tests.fails('...or the attendance leaderboard',
  format('select * from public.season_attendance_leaderboard(%L, 2026)', tests.v('clubV')));
select tests.fails('...or the most improved leaderboard',
  format('select * from public.season_improvement_leaderboard(%L, 2026)', tests.v('clubV')));
select set_config('request.jwt.claim.sub', tests.who('vcoach')::text, false);
select tests.fails('nobody can read the saved lists directly', 'select * from public.club_saved_lists');
select tests.fails('...or change them', 'delete from public.club_saved_lists');
select tests.fails('...or read the change notes', 'select * from public.club_list_changes');
select tests.fails('...or skip the questions',
  format('select public.saved_club_list(%L, ''records'')', tests.v('clubV')));
select tests.fails('...or work a list out directly',
  format('select * from public.work_out_team_records(%L)', tests.v('clubV')));
-- A made-up year is answered but not saved.
select count(*) from public.season_attendance_leaderboard(tests.v('clubV'), 1950);
reset role;
select tests.eq('odd years are not saved',
  (select count(*) from public.club_saved_lists where list like '%1950%'), 0);

-- Moving between clubs refreshes both, and deleting a club removes its lists.
select set_config('request.jwt.claim.sub', tests.who('voutsider')::text, false);
select tests.saved_diff(tests.v('clubW'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubW'), 'Siete', 'Saver', '2012-01-01', 'male');
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
select club_id, id, 'lcm', 'free', 50, 2900, 'Saver Cup', '2026-03-01', 'manual' from public.swimmers where club_id = tests.v('clubW');
select tests.eq('the other club has its own list', tests.saved_diff(tests.v('clubW')), 0);
update public.swim_results set club_id = tests.v('clubV'),
       swimmer_id = (select id from public.swimmers where club_id = tests.v('clubV') and first_name = 'Dos')
 where club_id = tests.v('clubW');
select tests.eq('a time moved to another club leaves the old club''s list', tests.saved_diff(tests.v('clubW')), 0);
select set_config('request.jwt.claim.sub', tests.who('vcoach')::text, false);
select tests.eq('...and joins the new club''s list', tests.saved_diff(tests.v('clubV')), 0);
delete from public.attendance where club_id in (tests.v('clubV'), tests.v('clubW'));
delete from public.group_moves where club_id in (tests.v('clubV'), tests.v('clubW'));
delete from public.clubs where id in (tests.v('clubV'), tests.v('clubW'));
select tests.eq('a deleted club''s saved lists are gone',
  (select count(*) from public.club_saved_lists where club_id in (tests.v('clubV'), tests.v('clubW'))), 0);
select set_config('request.jwt.claim.sub', '', false);

\echo All saved club lists tests passed.
