-- Checks "Delete attendance for a month" (delete_attendance_month). Runs
-- right after attendance_pdf_upload_test.sql, inside a transaction that is
-- rolled back, so later tests still see the marks. Reuses earlier people: in club A asst1 is head coach, hc1 an
-- assistant; hc2 coaches club B. The PDF upload test left marks on Silver
-- and a one-off "From attendance sheet" session 20 days ago.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

-- A fresh Silver swimmer with an uploaded mark 20 days ago (earlier tests
-- may have removed the old ones).
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on)
values (tests.v('clubA'), 'Della', 'Month', '2012-04-04', 'female', tests.v('silver'), tests.today() - 90);
select tests.set_v('dm_a', (select id from public.swimmers where first_name = 'Della' and last_name = 'Month'));
delete from public.sessions s where s.group_id = tests.v('silver') and s.session_date = tests.today() - 20
   and not exists (select 1 from public.attendance a where a.session_id = s.id);
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.import_attendance_sheet(tests.v('clubA'), tests.sheet(array['dm_a', '20', 'present']), true);
reset role;

select date_trunc('month', tests.today() - 20)::date as del_month \gset
select count(*) as del_marks from public.attendance a join public.sessions s on s.id = a.session_id
 where s.group_id = tests.v('silver')
   and date_trunc('month', s.session_date) = :'del_month'::date \gset
select count(*) as other_marks from public.attendance a join public.sessions s on s.id = a.session_id
 where not (s.group_id = tests.v('silver')
            and date_trunc('month', s.session_date) = :'del_month'::date) \gset
select tests.ok('there is something to delete', :del_marks > 0);

-- ===== Others can't =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.fails('an assistant can''t delete a month',
  format('select public.delete_attendance_month(%L, %L)', tests.v('clubA'), :'del_month'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('a coach of another club can''t delete a month',
  format('select public.delete_attendance_month(%L, %L)', tests.v('clubA'), :'del_month'));
reset role;

-- ===== The head coach =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.fails('no groups picked',
  format('select public.delete_attendance_month(%L, %L, %L)', tests.v('clubA'), :'del_month', '{}'));
select tests.eq('a dry run counts the marks',
  (public.delete_attendance_month(tests.v('clubA'), :'del_month'::date,
     array[tests.v('silver')::uuid], true)->>'marks')::bigint, :del_marks::bigint);
reset role;
select tests.eq('a dry run deletes nothing',
  (select count(*) from public.attendance a join public.sessions s on s.id = a.session_id
    where s.group_id = tests.v('silver')
      and date_trunc('month', s.session_date) = :'del_month'::date), :del_marks::bigint);
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.eq('deleting removes that month''s Silver marks',
  (public.delete_attendance_month(tests.v('clubA'), :'del_month'::date,
     array[tests.v('silver')::uuid])->>'marks')::bigint, :del_marks::bigint);
reset role;
select tests.eq('no Silver marks left that month',
  (select count(*) from public.attendance a join public.sessions s on s.id = a.session_id
    where s.group_id = tests.v('silver')
      and date_trunc('month', s.session_date) = :'del_month'::date), 0);
select tests.eq('other marks are untouched',
  (select count(*) from public.attendance), :other_marks::bigint);
select tests.eq('the upload''s one-off session is gone',
  (select count(*) from public.sessions
    where group_id = tests.v('silver') and session_date = tests.today() - 20
      and label = 'From attendance sheet'), 0);
select tests.ok('the removed marks are kept in history',
  (select count(*) from public.attendance_changes c
    where c.new_status is null and c.changed_by = tests.who('asst1')) >= :del_marks);

rollback;
\echo 'All delete attendance month tests passed.'
