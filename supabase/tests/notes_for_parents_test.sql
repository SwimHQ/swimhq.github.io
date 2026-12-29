-- Checks attendance notes for parents: notes from before the update stay
-- private, new and changed ones are shared with the child's parents only.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- (lmKid, lmClub, lmParent and lmCoach come from last_meet_report_test.sql.)
-- A session of a test group, with a note from before the update.
insert into public.groups (club_id, name, level)
  select tests.v('lmClub'), 'Note Test Group', coalesce(max(level), 0) + 1
    from public.groups where club_id = tests.v('lmClub');
insert into public.sessions (club_id, group_id, session_date, start_time, end_time)
  select club_id, id, tests.today(), '01:00', '02:00' from public.groups where name = 'Note Test Group';
select tests.set_v('ntSession', (select s.id from public.sessions s
  join public.groups g on g.id = s.group_id where g.name = 'Note Test Group'));
alter table public.attendance disable trigger attendance_share_note;
insert into public.attendance (club_id, session_id, swimmer_id, status, note, marked_by)
values (tests.v('lmClub'), tests.v('ntSession'), tests.v('lmKid'), 'late', 'old private note', tests.v('lmCoach'));
alter table public.attendance enable trigger attendance_share_note;

create or replace function tests.nt_note() returns text language sql as $$
  select note from public.swimmer_attendance(tests.v('lmKid'), tests.today(), tests.today())
   where session_id = tests.v('ntSession')
$$;
grant execute on function tests.nt_note() to authenticated;

select set_config('request.jwt.claim.sub', tests.v('lmParent')::text, false);
set role authenticated;
select tests.ok('an old note stays private', tests.nt_note() is null);
reset role;

update public.attendance set status = 'present' where session_id = tests.v('ntSession');
set role authenticated;
select tests.ok('also when only the mark is changed', tests.nt_note() is null);
reset role;

update public.attendance set status = 'late', note = '5pm arrive' where session_id = tests.v('ntSession');
set role authenticated;
select tests.ok('the parent sees a new note', tests.nt_note() = '5pm arrive');
select tests.eq('but not the marks behind it', (select count(*) from public.attendance), 0);
reset role;

-- The swimmer's own login (a pretend one, taken back at the end).
begin;
update public.swimmers set user_id = tests.v('lmOutsider') where id = tests.v('lmKid');
select set_config('request.jwt.claim.sub', tests.v('lmOutsider')::text, true);
set local role authenticated;
select tests.ok('the swimmer''s own login doesn''t get the note',
  (select count(*) = 1 and bool_and(note is null)
     from public.swimmer_attendance(tests.v('lmKid'), tests.today(), tests.today())
    where session_id = tests.v('ntSession')));
rollback;

select set_config('request.jwt.claim.sub', tests.v('lmCoach')::text, false);
set role authenticated;
select tests.ok('coaches see every note', tests.nt_note() = '5pm arrive');
reset role;

delete from public.attendance where session_id = tests.v('ntSession');
delete from public.sessions where id = tests.v('ntSession');
delete from public.groups where name = 'Note Test Group';
