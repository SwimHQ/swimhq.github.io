-- Checks deleting a swimmer for good (runs last and reuses the earlier
-- people). In club A asst1 is head coach and hc1 an assistant. Dan has
-- his own login (swim3), a parent (par2), attendance marks and times.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.ok('Dan has history to delete',
  (select count(*) from public.attendance where swimmer_id = tests.v('dan')) > 0
  and (select count(*) from public.swim_results where swimmer_id = tests.v('dan')) > 0
  and (select count(*) from public.parent_links where swimmer_id = tests.v('dan')) > 0);

-- ===== Who can't =====
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t delete a swimmer',
  format('select public.delete_swimmer(%L)', tests.v('dan')));
select tests.fails('the app can''t delete swimmers directly',
  format('delete from public.swimmers where id = %L', tests.v('dan')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t delete the swimmer',
  format('select public.delete_swimmer(%L)', tests.v('dan')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.fails('the superadmin is read only',
  format('select public.delete_swimmer(%L)', tests.v('dan')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('par2')::text, false);
set role authenticated;
select tests.fails('a parent can''t delete their child',
  format('select public.delete_swimmer(%L)', tests.v('dan')));
reset role;

select tests.eq('Dan is still there', (select count(*) from public.swimmers where id = tests.v('dan')), 1);

-- ===== The head coach deletes Dan =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select public.delete_swimmer(tests.v('dan'));
reset role;

select tests.eq('swimmer is gone', (select count(*) from public.swimmers where id = tests.v('dan')), 0);
select tests.eq('attendance is gone', (select count(*) from public.attendance where swimmer_id = tests.v('dan')), 0);
select tests.eq('attendance history is gone', (select count(*) from public.attendance_changes where swimmer_id = tests.v('dan')), 0);
select tests.eq('times are gone', (select count(*) from public.swim_results where swimmer_id = tests.v('dan')), 0);
select tests.eq('time history is gone', (select count(*) from public.swim_result_changes where swimmer_id = tests.v('dan')), 0);
select tests.eq('pending alerts are gone', (select count(*) from public.result_notifications where swimmer_id = tests.v('dan')), 0);
select tests.eq('group history is gone', (select count(*) from public.group_moves where swimmer_id = tests.v('dan')), 0);
select tests.eq('parent links are gone', (select count(*) from public.parent_links where swimmer_id = tests.v('dan')), 0);
select tests.eq('Eva is untouched', (select count(*) from public.swimmers where id = tests.v('eva')), 1);
select tests.eq('the logins are kept', (select count(*) from auth.users where id in (tests.who('swim3'), tests.who('par2'))), 2);
select tests.eq('Dan''s login leaves the club',
  (select count(*) from public.club_members where club_id = tests.v('clubA') and user_id = tests.who('swim3')), 0);
select tests.eq('Dan''s parent leaves the club',
  (select count(*) from public.club_members where club_id = tests.v('clubA') and user_id = tests.who('par2')), 0);
select tests.eq('the coaches stay',
  (select count(*) from public.club_members where club_id = tests.v('clubA') and user_id in (tests.who('asst1'), tests.who('hc1'))), 2);
select set_config('request.jwt.claim.sub', tests.who('swim3')::text, false);
set role authenticated;
select tests.eq('Dan''s login can''t see teammates any more',
  (select count(*) from public.swimmers where club_id = tests.v('clubA')), 0);
reset role;
select tests.eq('the audit log has the name',
  (select count(*) from public.audit_log where action = 'swimmer_deleted' and details ->> 'name' like 'Dan %'), 1);

\echo 'All delete swimmer tests passed.'
