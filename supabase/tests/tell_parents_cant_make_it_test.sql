-- Checks the alert parents get when their swimmer uses "Can't make it".
-- Has its own club; everything is undone at the end.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

select tests.add_person(n) from unnest(array['tphead', 'tpkid', 'tpmom', 'tpdad', 'tpother', 'tpmate']) n;
insert into public.clubs (name, status) values ('Tell Club', 'approved');
select tests.set_v('tpclub', (select id from public.clubs where name = 'Tell Club'));
insert into public.club_members (club_id, user_id, role)
select tests.v('tpclub'), tests.who(n), r::public.club_role
  from (values ('tphead', 'head_coach'), ('tpkid', 'swimmer'), ('tpmate', 'swimmer'),
               ('tpmom', 'parent'), ('tpdad', 'parent'), ('tpother', 'parent')) x (n, r);
insert into public.groups (club_id, name, level) values (tests.v('tpclub'), 'TpGroup', 1);
select tests.set_v('tpgroup', (select id from public.groups where name = 'TpGroup'));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id, user_id)
select tests.v('tpclub'), initcap(n), 'T', '2012-01-01', 'male', tests.v('tpgroup'), tests.who(n)
  from unnest(array['tpkid', 'tpmate']) n;
select tests.set_v(lower(first_name), id) from public.swimmers where club_id = tests.v('tpclub');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
select tests.v('tpclub'), tests.v(k), tests.who(p)
  from (values ('tpkid', 'tpmom'), ('tpkid', 'tpdad'), ('tpmate', 'tpother')) x (k, p);
insert into public.sessions (club_id, group_id, session_date, start_time, end_time, label)
select tests.v('tpclub'), tests.v('tpgroup'), tests.today() + n, '17:30', '19:30', 'Tell ' || n
  from generate_series(1, 5) n;
create function tests.ts(p_days integer[]) returns uuid[] language sql stable security definer as $$
  select array_agg(s.id) from public.sessions s where s.label in (select 'Tell ' || n from unnest(p_days) n) $$;
-- Who was told, then forgets it.
create function tests.told() returns text language sql stable as $$
  select coalesce(string_agg(p, ' ' order by p), '')
    from unnest(array['tphead', 'tpkid', 'tpmom', 'tpdad', 'tpother', 'tpmate']) p
    join public.notifications n on n.user_id = tests.who(p) where n.kind = 'absence' $$;
create function tests.told_mom() returns text language sql stable as $$
  select title || ' | ' || body from public.notifications
   where kind = 'absence' and user_id = tests.who('tpmom') $$;
create function tests.day(n integer) returns text language sql stable as $$
  select to_char(tests.today() + n, 'Dy FMDD Mon') || ', 5:30 PM' $$;
grant execute on function tests.ts(integer[]) to authenticated;

-- ===== The swimmer says it =====
select set_config('request.jwt.claim.sub', tests.who('tpkid')::text, false);
set role authenticated;
select public.report_absence(tests.v('tpkid'), tests.ts('{1}'), 'school', ' Exam until 5 PM ');
reset role;
select tests.ok('both parents are told, nobody else', tests.told() = 'tpdad tpmom');
select tests.ok('...with the day, the reason and the message',
  tests.told_mom() = 'Tpkid can''t make training | ' || tests.day(1) || '. Reason: School - Exam until 5 PM');
delete from public.notifications;

set role authenticated;
select public.report_absence(tests.v('tpkid'), tests.ts('{1}'), 'school', 'Exam until 5 PM');
reset role;
select tests.ok('the same thing again is no news', tests.told() = '');

set role authenticated;
select public.report_absence(tests.v('tpkid'), tests.ts('{1}'), 'medical');
reset role;
select tests.ok('a changed reason is',
  tests.told_mom() = 'Tpkid can''t make training | ' || tests.day(1) || '. Reason: Medical.');
delete from public.notifications;

set role authenticated;
select public.report_absence(tests.v('tpkid'), tests.ts('{5,2,3,4}'), 'family');
reset role;
select tests.ok('several days are one alert, soonest first', tests.told() = 'tpdad tpmom'
  and tests.told_mom() = 'Tpkid can''t make training | ' || tests.day(2) || '; ' || tests.day(3) || '; '
      || tests.day(4) || ' and 1 more. Reason: Family.');
delete from public.notifications;

-- ===== The swimmer takes it back =====
set role authenticated;
select public.cancel_absence(tests.v('tpkid'), (tests.ts('{1}'))[1]);
reset role;
select tests.ok('parents hear it is off', tests.told() = 'tpdad tpmom'
  and tests.told_mom() = 'Tpkid can make training after all | ' || tests.day(1) || '.');
delete from public.notifications;
set role authenticated;
select public.cancel_absence(tests.v('tpkid'), (tests.ts('{1}'))[1]);
select tests.fails('the alert can''t be sent by hand', format(
  'select public.tell_parents_absence(%L, %L, ''school'', ''hi'')', tests.v('tpkid'), tests.ts('{1}')));
reset role;
select tests.ok('nothing to take back, nothing said', tests.told() = '');

-- ===== A parent says it =====
select set_config('request.jwt.claim.sub', tests.who('tpmom')::text, false);
set role authenticated;
select public.report_absence(tests.v('tpkid'), tests.ts('{1}'), 'family');
select public.cancel_absence(tests.v('tpkid'), (tests.ts('{1}'))[1]);
reset role;
select tests.ok('no alert when a parent does it', tests.told() = '');

rollback;
\echo 'All "tell parents" tests passed.'
