-- Checks active / inactive swimmers: the automatic rule, coming back,
-- the attendance totals, the monthly dues, and who may change what.
-- Has its own club; everything is undone at the end.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

select tests.add_person(n) from unnest(array['iahead', 'iaasst', 'iasec', 'iakid']) n;
insert into public.clubs (name, status) values ('Inactive Club', 'approved');
select tests.set_v('iaclub', (select id from public.clubs where name = 'Inactive Club'));
insert into public.club_members (club_id, user_id, role, is_secretary) values
  (tests.v('iaclub'), tests.who('iahead'), 'head_coach', false),
  (tests.v('iaclub'), tests.who('iaasst'), 'assistant_coach', false),
  (tests.v('iaclub'), tests.who('iasec'), 'assistant_coach', true),
  (tests.v('iaclub'), tests.who('iakid'), 'swimmer', false);
insert into public.groups (club_id, name, level) values (tests.v('iaclub'), 'IRed', 2), (tests.v('iaclub'), 'IBlue', 1);
select tests.set_v(lower(name), id) from public.groups where club_id = tests.v('iaclub');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on, user_id)
select tests.v('iaclub'), n, 'I', '2010-01-01', 'male', tests.v('ired'), '2026-01-01', case when n = 'Iagone' then tests.who('iakid') end
  from unnest(array['Iahere', 'Iagone', 'Iasick', 'Ianine', 'Iablank']) n;
select tests.set_v(lower(first_name), id) from public.swimmers where club_id = tests.v('iaclub');
update public.group_moves set effective_date = '2026-01-01' where club_id = tests.v('iaclub');
insert into public.dues_settings (club_id, monthly_fee, due_day, start_month) values (tests.v('iaclub'), 1000, 5, '2026-01-01');

create temp table ia_today (d date);
insert into ia_today values ('2026-12-12');
grant select on ia_today to public;
create or replace function public.club_today(p_club_id uuid) returns date language sql stable as $$ select d from ia_today $$;

create function tests.ia_mark(p_swimmer text, p_day date, p_status text) returns void language sql as $$
  insert into public.attendance (club_id, session_id, swimmer_id, status, excuse_reason)
  select s.club_id, s.id, tests.v(p_swimmer), p_status::public.attendance_status, case when p_status = 'excused' then 'school' end::public.excuse_reason
    from public.sessions s where s.group_id = tests.v('ired') and s.session_date = p_day
  on conflict (session_id, swimmer_id) do update set status = excluded.status, excuse_reason = excluded.excuse_reason $$;
create function tests.ia_active(p_swimmer text) returns boolean language sql stable security definer as $$
  select not exists (select 1 from public.swimmer_breaks where swimmer_id = tests.v(p_swimmer) and active_on is null) $$;
create function tests.ia_fee(p_swimmer text, p_month date) returns integer language sql stable security definer as $$
  select case when exists (select 1 from public.dues_inactive_in(tests.v(p_swimmer), p_month)) then 0 else 1000 end $$;
create function tests.ia_absent(p_swimmer text) returns bigint language sql stable as $$
  select coalesce(sum(absent), 0) from public.club_attendance_summary(tests.v('iaclub'), '2026-12-01', '2026-12-31')
   where swimmer_id = tests.v(p_swimmer) $$;
grant execute on function tests.ia_active(text), tests.ia_fee(text, date), tests.ia_absent(text) to authenticated;

-- Training every day from 1 December, except the 4th (cancelled) and the
-- 5th (attendance never taken).
insert into public.sessions (club_id, group_id, session_date, start_time, end_time)
select tests.v('iaclub'), tests.v('ired'), d::date, '16:00', '17:00' from generate_series(date '2026-12-01', date '2027-01-31', '1 day') d;
update public.sessions set status = 'cancelled' where group_id = tests.v('ired') and session_date = '2026-12-04';
select tests.ia_mark('iahere', d::date, 'present'), tests.ia_mark('iagone', d::date, 'absent'),
       tests.ia_mark('iasick', d::date, case when d = date '2026-12-03' then 'excused' else 'absent' end),
       tests.ia_mark('ianine', d::date, case when d = date '2026-12-01' then 'late' else 'absent' end)
  from generate_series(date '2026-12-01', date '2026-12-12', '1 day') d where d not in ('2026-12-04', '2026-12-05');
-- Iablank is never marked at all, though in the group.

-- ===== Who may change it =====
select tests.eq('off until someone turns it on', public.run_inactive_rule(), 0);
select set_config('request.jwt.claim.sub', tests.who('iaasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t turn it on', format('select public.set_inactive_rule(%L, 10)', tests.v('iaclub')));
select tests.fails('a plain assistant can''t mark inactive', format('select public.set_swimmer_active(%L, false)', tests.v('iahere')));
select tests.fails('nobody runs the check directly', 'select public.run_inactive_rule()');
select tests.fails('nobody writes the breaks directly', 'delete from public.swimmer_breaks');
select tests.eq('before: 10 absences count', tests.ia_absent('iagone'), 10);
reset role;
select set_config('request.jwt.claim.sub', tests.who('iahead')::text, false);
set role authenticated;

-- ===== Turning it on =====
select tests.eq('the preview: 10 days for two swimmers, not 9',
  (select count(*) from public.inactive_rule_preview(tests.v('iaclub'), 10) where missed = 10), 2);
select tests.fails('1 day is refused', format('select public.set_inactive_rule(%L, 1)', tests.v('iaclub')));
select tests.eq('two become inactive', public.set_inactive_rule(tests.v('iaclub'), 10), 2);
select tests.ok('missed 10: inactive', not tests.ia_active('iagone'));
select tests.ok('not marked at all for 10 days: inactive', not tests.ia_active('iablank'));
select tests.ok('9 missed and one excused: active', tests.ia_active('iasick'));
select tests.ok('9 missed after coming: active', tests.ia_active('ianine'));
select tests.eq('nothing new the second time', public.set_inactive_rule(tests.v('iaclub'), 10), 0);
select tests.eq('coaches see who is inactive', (select count(id) from public.swimmer_breaks), 2);

-- ===== Totals and dues =====
select tests.eq('no absences in the totals', tests.ia_absent('iagone'), 0);
select tests.eq('others still count', tests.ia_absent('ianine'), 9);
select tests.eq('their own attendance stays',
  (select count(*) from public.swimmer_attendance(tests.v('iagone'), '2026-12-01', '2026-12-31')), 10);
select tests.eq('December is charged', tests.ia_fee('iagone', '2026-12-01'), 1000);
select tests.eq('January is on hold', tests.ia_fee('iagone', '2027-01-01'), 0);
select tests.eq('and shows so on the dues list',
  (select count(*) from public.dues_list(tests.v('iaclub'), '2027-01-01') where monthly_fee = 0 and fee_name like 'Inactive since%'), 2);
reset role;
select set_config('request.jwt.claim.sub', tests.who('iakid')::text, false);
set role authenticated;
select tests.eq('swimmers don''t see the breaks', (select count(id) from public.swimmer_breaks), 0);
reset role;

-- ===== The nightly check =====
update ia_today set d = '2026-12-13';
select tests.ia_mark('iahere', '2026-12-13', 'present'), tests.ia_mark('ianine', '2026-12-13', 'absent'), tests.ia_mark('iagone', '2026-12-13', 'absent');
select tests.ok('still active until the check runs', tests.ia_active('ianine'));
select public.nightly_inactive_check();
select tests.ok('the 10th missed day, but they came this month: active', tests.ia_active('ianine'));
select set_config('request.jwt.claim.sub', tests.who('iahead')::text, false);
set role authenticated;
select tests.eq('nor in the preview', (select count(*) from public.inactive_rule_preview(tests.v('iaclub'), 10)), 0);
select tests.fails('nor by hand', format('select public.set_swimmer_active(%L, false)', tests.v('ianine')));
select tests.eq('the app can show who came this month', (select count(*) from public.swimmers_came_this_month(tests.v('iaclub'))), 2);
reset role;
update ia_today set d = '2026-12-31';
select public.nightly_inactive_check();
select tests.ok('the last day of the month: still active', tests.ia_active('ianine'));
update ia_today set d = '2027-01-01';
select public.nightly_inactive_check();
select tests.ok('the 1st of the next month: inactive', not tests.ia_active('ianine'));
select tests.eq('January is on hold', tests.ia_fee('ianine', '2027-01-01'), 0);
select tests.eq('December was charged', tests.ia_fee('ianine', '2026-12-01'), 1000);
select set_config('request.jwt.claim.sub', tests.who('iahead')::text, false);
set role authenticated;
select tests.eq('and December still counts in the totals', tests.ia_absent('ianine'), 10);
reset role;
select tests.ia_mark('ianine', '2026-12-12', 'present');
select tests.ok('a December day corrected: active', tests.ia_active('ianine'));
select tests.ia_mark('ianine', '2026-12-12', 'absent');
select tests.ok('and back: inactive', not tests.ia_active('ianine'));

-- ===== Coming back =====
update ia_today set d = '2027-02-10';
insert into public.sessions (club_id, group_id, session_date, start_time, end_time) values (tests.v('iaclub'), tests.v('ired'), '2027-02-10', '16:00', '17:00');
select tests.ia_mark('iagone', '2027-02-10', 'excused');
select tests.ok('excused doesn''t make them active', not tests.ia_active('iagone'));
select tests.ia_mark('iagone', '2027-02-10', 'late');
select tests.ok('marked: active right away', tests.ia_active('iagone'));
select tests.eq('January stays free', tests.ia_fee('iagone', '2027-01-01'), 0);
select tests.eq('February is charged', tests.ia_fee('iagone', '2027-02-01'), 1000);
select tests.eq('March too', tests.ia_fee('iagone', '2027-03-01'), 1000);
select tests.ia_mark('iagone', '2027-02-10', 'absent');
select tests.ok('a mistake changed back: inactive again', not tests.ia_active('iagone'));
select tests.eq('and on hold again', tests.ia_fee('iagone', '2027-02-01'), 0);
select tests.ia_mark('iagone', '2027-02-10', 'present');
select set_config('request.jwt.claim.sub', tests.who('iahead')::text, false);
set role authenticated;
select tests.eq('back: the 10 missed days count, the inactive day doesn''t', tests.ia_absent('iagone'), 10);
reset role;
-- The first days are corrected: they came on the 2nd after all, so it was 9 or fewer in a row.
select tests.ia_mark('iablank', '2026-12-02', 'present');
select tests.ok('an old day corrected: active', tests.ia_active('iablank'));

-- A meet put in ahead of time counts on its day.
insert into public.sessions (club_id, group_id, session_date, start_time, end_time) values (tests.v('iaclub'), tests.v('ired'), '2027-02-20', '16:00', '17:00');
select tests.ia_mark('ianine', '2027-02-20', 'competition');
select tests.ok('a meet next week: still inactive', not tests.ia_active('ianine'));
update ia_today set d = '2027-02-20';
select public.nightly_inactive_check();
select tests.ok('on the day of the meet: active', tests.ia_active('ianine'));

-- ===== By hand =====
select set_config('request.jwt.claim.sub', tests.who('iasec')::text, false);
set role authenticated;
select public.set_swimmer_active(tests.v('iahere'), false), public.set_swimmer_active(tests.v('iahere'), false);
select tests.ok('the secretary marks inactive: last came in December', not tests.ia_active('iahere'));
select tests.eq('March is on hold', tests.ia_fee('iahere', '2027-03-01'), 0);
select public.set_swimmer_active(tests.v('iahere'), true);
select tests.ok('and active again', tests.ia_active('iahere'));
select tests.eq('March is charged again', tests.ia_fee('iahere', '2027-03-01'), 1000);
-- The secretary's own dues date wins.
select public.set_swimmer_active(tests.v('iahere'), false);
select tests.eq('both times, one set of dues dates', (select count(*) from public.dues_inactive_list(tests.v('iaclub')) where swimmer_id = tests.v('iahere')), 1);
select public.change_dues_inactive(array(select id from public.dues_inactive_list(tests.v('iaclub')) where swimmer_id = tests.v('iahere')), '2027-05-01');
reset role;
insert into public.sessions (club_id, group_id, session_date, start_time, end_time) values (tests.v('iaclub'), tests.v('ired'), '2027-03-02', '16:00', '17:00');
update ia_today set d = '2027-03-02';
select tests.ia_mark('iahere', '2027-03-02', 'present');
select tests.ok('came: active', tests.ia_active('iahere'));
select tests.eq('April stays on hold as the secretary set', tests.ia_fee('iahere', '2027-04-01'), 0);

-- An earlier day of the month they were marked inactive in is filled in.
insert into public.sessions (club_id, group_id, session_date, start_time, end_time) values (tests.v('iaclub'), tests.v('ired'), '2027-03-01', '16:00', '17:00');
select set_config('request.jwt.claim.sub', tests.who('iahead')::text, false);
set role authenticated;
select public.set_swimmer_active(tests.v('iasick'), false);
reset role;
select tests.ok('marked by hand on the 2nd', not tests.ia_active('iasick'));
select tests.ia_mark('iasick', '2027-03-01', 'present');
select tests.ok('they came on the 1st after all: active', tests.ia_active('iasick'));

-- Turned off: nobody new.
select set_config('request.jwt.claim.sub', tests.who('iahead')::text, false);
set role authenticated;
select public.set_inactive_rule(tests.v('iaclub'), null);
reset role;
select tests.eq('off', public.run_inactive_rule(), 0);

rollback;
\echo All inactive swimmers tests passed.
