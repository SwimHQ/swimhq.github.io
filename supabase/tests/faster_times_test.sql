-- Checks the faster privacy rule on swim times (everyone still sees exactly
-- the same times as with can_see_swimmer), club_best_times, and that the
-- attendance history no longer copies first marks.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Same times visible for every login as before =====
create table tests.visible_times (user_id uuid, new_rule bigint, old_rule bigint);
grant all on tests.visible_times to authenticated;
do $$
declare u uuid;
begin
  for u in select id from auth.users loop
    perform set_config('request.jwt.claim.sub', u::text, false);
    set local role authenticated;
    insert into tests.visible_times values (u,
      (select count(*) from public.swim_results),
      (select count(*) from public.swim_results r
        where public.can_see_swimmer(r.swimmer_id) or public.is_superadmin()));
    reset role;
  end loop;
end $$;
select tests.eq('every login sees the same times as with the old rule',
  (select count(*) from tests.visible_times where new_rule <> old_rule), 0);
select tests.eq('...and some logins do see times',
  (select count(*) > 0 from tests.visible_times where new_rule > 0)::int, 1);

-- ===== club_best_times: one best per current swimmer per event =====
select tests.set_v('btHead', (select user_id from public.club_members
  where club_id = tests.v('clubA') and role = 'head_coach'));
select set_config('request.jwt.claim.sub', tests.v('btHead')::text, false);
set role authenticated;
select tests.eq('one row per swimmer and event',
  (select count(*) from public.club_best_times(tests.v('clubA'))),
  (select count(distinct (r.swimmer_id, r.course, r.stroke, r.distance))
     from public.swim_results r join public.swimmers s on s.id = r.swimmer_id
    where r.club_id = tests.v('clubA') and s.status = 'active'));
select tests.eq('each row is the fastest time',
  (select count(*) from public.club_best_times(tests.v('clubA')) b
    where b.time_cs > (select min(o.time_cs) from public.swim_results o
                        where o.swimmer_id = b.swimmer_id and o.course = b.course
                          and o.stroke = b.stroke and o.distance = b.distance)), 0);
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.eq('another club''s coach gets nothing',
  (select count(*) from public.club_best_times(tests.v('clubA'))), 0);
reset role;

-- ===== Attendance history keeps changes, not first marks =====
select tests.eq('no saved copies of unchanged first marks',
  (select count(*) from public.attendance_changes c
    where c.old_status is null and c.new_status is not null
      and not exists (select 1 from public.attendance_changes o
                       where o.session_id = c.session_id and o.swimmer_id = c.swimmer_id
                         and o.id <> c.id)
      and exists (select 1 from public.attendance a
                   where a.session_id = c.session_id and a.swimmer_id = c.swimmer_id)), 0);
