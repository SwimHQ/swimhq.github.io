-- Checks "Can't make it". Runs after swimmer_schedules_test.sql and uses
-- its Seniors group: Vic (varsity, own login), Nia (parent nparent) and
-- Ola. asst1 is club A's head coach. Everything is undone at the end.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label, status) values
  (tests.v('clubA'), tests.v('seniors'), tests.today() + 2, '16:00', '18:00', 'Miss 1', 'scheduled'),
  (tests.v('clubA'), tests.v('seniors'), tests.today() + 3, '16:00', '18:00', 'Miss 2', 'scheduled'),
  (tests.v('clubA'), tests.v('seniors'), tests.today() + 4, '16:00', '18:00', 'Miss off', 'cancelled'),
  (tests.v('clubA'), tests.v('gold'), tests.today() + 2, '16:00', '18:00', 'Miss gold', 'scheduled'),
  (tests.v('clubA'), tests.v('seniors'), tests.today() - 1, '10:00', '11:00', 'Miss past', 'scheduled');
create function tests.ms(p_label text) returns uuid language sql stable security definer as $$
  select id from public.sessions where label = p_label
$$;
create function tests.report(p_swimmer text, p_label text, p_reason text) returns text language sql stable as $$
  select format('select public.report_absence(%L, array[%L]::uuid[], %L)', tests.v(p_swimmer), tests.ms(p_label), p_reason)
$$;
grant execute on function tests.ms(text), tests.report(text, text, text) to authenticated;

-- ===== A parent, for their own child only =====
select set_config('request.jwt.claim.sub', tests.who('nparent')::text, false);
set role authenticated;
select tests.eq('a parent reports two sessions at once', public.report_absence(tests.v('nia'),
  array[tests.ms('Miss 1'), tests.ms('Miss 2')], 'school'), 2);
select tests.eq('saying it again changes the reason', public.report_absence(tests.v('nia'),
  array[tests.ms('Miss 1')], 'medical', '  Fever since last night '), 1);
select tests.eq('the parent sees both', (select count(*) from public.absence_notices), 2);
select tests.ok('...with the new reason', (select reason = 'medical' from public.absence_notices
  where session_id = tests.ms('Miss 1')));
select tests.ok('...and the message, tidied', (select note = 'Fever since last night' from public.absence_notices
  where session_id = tests.ms('Miss 1')));
select tests.fails('a message has a limit', format('select public.report_absence(%L, array[%L]::uuid[], ''school'', %L)',
  tests.v('nia'), tests.ms('Miss 2'), repeat('x', 201)));
select tests.fails('not for someone else''s child', tests.report('ola', 'Miss 1', 'school'));
select tests.fails('a reason is needed', tests.report('nia', 'Miss 1', null));
select tests.fails('only the three reasons', tests.report('nia', 'Miss 1', 'lazy'));
select tests.fails('not a cancelled session', tests.report('nia', 'Miss off', 'school'));
select tests.fails('not another group''s session', tests.report('nia', 'Miss gold', 'school'));
select tests.fails('not a session that is over', tests.report('nia', 'Miss past', 'school'));
select tests.fails('at least one session', format('select public.report_absence(%L, ''{}'', ''school'')', tests.v('nia')));
select tests.fails('one bad session stops them all', format(
  'select public.report_absence(%L, array[%L, %L]::uuid[], ''family'')', tests.v('nia'), tests.ms('Miss 2'), tests.ms('Miss gold')));
select tests.ok('...so the good one is unchanged', (select reason = 'school' from public.absence_notices
  where session_id = tests.ms('Miss 2')));
select tests.fails('no writing around the function',
  format('insert into public.absence_notices values (%L, %L, %L, ''school'')', tests.ms('Miss 1'), tests.v('ola'), tests.v('clubA')));
reset role;

-- ===== A teammate sees nothing, and reports only for themselves =====
select set_config('request.jwt.claim.sub', tests.who('vic')::text, false);
set role authenticated;
select tests.eq('a teammate can''t see it', (select count(*) from public.absence_notices), 0);
select tests.fails('a teammate can''t take it back',
  format('select public.cancel_absence(%L, %L)', tests.v('nia'), tests.ms('Miss 1')));
select tests.eq('a swimmer reports for themselves',
  public.report_absence(tests.v('vic'), array[tests.ms('Miss 1')], 'family'), 1);
reset role;

-- ===== Coaches =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.eq('the coach sees everyone''s', (select count(*) from public.absence_notices
  where session_id = tests.ms('Miss 1')), 2);
select tests.fails('a coach uses attendance instead', tests.report('ola', 'Miss 1', 'school'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('another club''s coach sees nothing', (select count(*) from public.absence_notices), 0);
reset role;

-- ===== Taking it back, until attendance is taken =====
select set_config('request.jwt.claim.sub', tests.who('nparent')::text, false);
set role authenticated;
select public.cancel_absence(tests.v('nia'), tests.ms('Miss 2'));
select tests.eq('taken back', (select count(*) from public.absence_notices), 1);
reset role;
insert into public.attendance (club_id, session_id, swimmer_id, status, excuse_reason)
values (tests.v('clubA'), tests.ms('Miss 1'), tests.v('nia'), 'excused', 'medical');
set role authenticated;
select tests.fails('not after attendance is taken', tests.report('nia', 'Miss 1', 'family'));
select tests.fails('...nor taking it back',
  format('select public.cancel_absence(%L, %L)', tests.v('nia'), tests.ms('Miss 1')));
reset role;

-- ===== Someone who left =====
update public.swimmers set status = 'left' where id = tests.v('vic');
select set_config('request.jwt.claim.sub', tests.who('vic')::text, false);
set role authenticated;
select tests.fails('not after leaving the club', tests.report('vic', 'Miss 2', 'school'));
reset role;

rollback;
