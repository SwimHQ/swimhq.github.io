-- Checks deleting a whole club (runs last and reuses the earlier people
-- and clubs). Club A has the most history of all the test clubs. BL
-- Alabang is a school club: Ana moved from there to BL Makati, so her
-- copied times live in Makati.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.ok('Club A has history to delete',
  (select count(*) from public.attendance where club_id = tests.v('clubA')) > 0
  and (select count(*) from public.swim_results where club_id = tests.v('clubA')) > 0
  and (select count(*) from public.sessions where club_id = tests.v('clubA')) > 0
  and (select count(*) from public.events where club_id = tests.v('clubA')) > 0);

-- ===== Who can't =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.fails('the head coach can''t delete their club',
  format('select public.delete_club(%L, %L)', tests.v('clubA'),
         (select name from public.clubs where id = tests.v('clubA'))));
select tests.fails('the head coach can''t see the preview',
  format('select public.club_delete_preview(%L)', tests.v('clubA')));
select tests.fails('the app can''t delete clubs directly',
  format('delete from public.clubs where id = %L', tests.v('clubA')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t delete the club',
  format('select public.delete_club(%L, %L)', tests.v('clubA'),
         (select name from public.clubs where id = tests.v('clubA'))));
reset role;

select set_config('request.jwt.claim.sub', tests.who('par2')::text, false);
set role authenticated;
select tests.fails('a parent can''t delete the club',
  format('select public.delete_club(%L, %L)', tests.v('clubA'), 'x'));
reset role;

-- A school admin runs their school's clubs, but still can't delete one.
select set_config('request.jwt.claim.sub',
  (select user_id from public.school_admins where school_id = tests.v('school') limit 1)::text, false);
set role authenticated;
select tests.fails('a school admin can''t delete a school club',
  format('select public.delete_club(%L, %L)', tests.v('alabang'), 'BL Alabang'));
reset role;

-- ===== The superadmin =====
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.ok('the preview counts swimmers and times',
  (public.club_delete_preview(tests.v('clubA')) ->> 'swimmers')::int > 0
  and (public.club_delete_preview(tests.v('clubA')) ->> 'times')::int > 0);
select tests.fails('a wrong name deletes nothing',
  format('select public.delete_club(%L, %L)', tests.v('clubA'), 'Some Other Club'));
select tests.fails('an empty name deletes nothing',
  format('select public.delete_club(%L, %L)', tests.v('clubA'), ''));
reset role;
select tests.eq('Club A is still there', (select count(*) from public.clubs where id = tests.v('clubA')), 1);

create temp table logins_before as
  select distinct user_id from public.club_members where club_id = tests.v('clubA');
create temp table other_clubs_before as
  select club_id, count(*) n from public.swimmers where club_id <> tests.v('clubA') group by club_id;
grant select on logins_before, other_clubs_before to authenticated;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
-- Capitals and extra spaces don't matter.
select public.delete_club(tests.v('clubA'),
  '  ' || upper((select name from public.clubs where id = tests.v('clubA'))) || ' ');
reset role;

select tests.eq('the club is gone', (select count(*) from public.clubs where id = tests.v('clubA')), 0);
select tests.eq('its swimmers are gone', (select count(*) from public.swimmers where club_id = tests.v('clubA')), 0);
select tests.eq('its groups are gone', (select count(*) from public.groups where club_id = tests.v('clubA')), 0);
select tests.eq('its sessions are gone', (select count(*) from public.sessions where club_id = tests.v('clubA')), 0);
select tests.eq('its attendance is gone', (select count(*) from public.attendance where club_id = tests.v('clubA')), 0);
select tests.eq('its attendance history is gone', (select count(*) from public.attendance_changes where club_id = tests.v('clubA')), 0);
select tests.eq('its times are gone', (select count(*) from public.swim_results where club_id = tests.v('clubA')), 0);
select tests.eq('its time history is gone', (select count(*) from public.swim_result_changes where club_id = tests.v('clubA')), 0);
select tests.eq('its events are gone', (select count(*) from public.events where club_id = tests.v('clubA')), 0);
select tests.eq('its invite codes are gone', (select count(*) from public.invite_codes where club_id = tests.v('clubA')), 0);
select tests.eq('its members are gone', (select count(*) from public.club_members where club_id = tests.v('clubA')), 0);
select tests.eq('its alerts are gone', (select count(*) from public.notifications where club_id = tests.v('clubA')), 0);
select tests.eq('every login is kept',
  (select count(*) from logins_before l where exists (select 1 from auth.users u where u.id = l.user_id)),
  (select count(*) from logins_before));
select tests.eq('other clubs keep all their swimmers',
  (select coalesce(sum(n), 0)::bigint from other_clubs_before),
  (select count(*) from public.swimmers s where s.club_id in (select club_id from other_clubs_before)));
select tests.eq('the audit log keeps a note',
  (select count(*) from public.audit_log where club_id is null and action = 'club_deleted'
     and details ->> 'club_id' = tests.v('clubA')::text), 1);

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.eq('the superadmin can read the note',
  (select count(*) from public.audit_log where action = 'club_deleted'), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('others can''t read the note',
  (select count(*) from public.audit_log where action = 'club_deleted'), 0);
reset role;

-- ===== A school club =====
select tests.ok('Ana has copied times in BL Makati',
  (select count(*) from public.swim_results where swimmer_id = tests.v('ana2')) > 0);
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.delete_club(tests.v('alabang'), 'BL Alabang');
reset role;
select tests.eq('BL Alabang is gone', (select count(*) from public.clubs where id = tests.v('alabang')), 0);
select tests.eq('the school is kept', (select count(*) from public.schools where id = tests.v('school')), 1);
select tests.eq('BL Makati is kept', (select count(*) from public.clubs where id = tests.v('makati')), 1);
select tests.eq('Ana keeps her BL Makati record', (select count(*) from public.swimmers where id = tests.v('ana2')), 1);
select tests.ok('Ana keeps her copied times',
  (select count(*) from public.swim_results where swimmer_id = tests.v('ana2')) > 0);
select tests.eq('the school''s log has a note',
  (select count(*) from public.school_audit_log where school_id = tests.v('school') and action = 'club_deleted'), 1);

\echo 'All delete club tests passed.'
