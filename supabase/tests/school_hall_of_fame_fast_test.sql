-- Checks that the faster school Hall of Fame (one course and age at a
-- time) gives exactly the same records as the full school_team_records.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

create table tests.hof_diff (school_id uuid, n bigint);
grant all on tests.hof_diff to authenticated;
do $$
declare v record; v_course text; v_age integer;
begin
  for v in select a.school_id, a.user_id from public.school_admins a loop
    perform set_config('request.jwt.claim.sub', v.user_id::text, false);
    set local role authenticated;
    for v_course in select unnest(array['lcm', 'scm']) loop
      for v_age in select null::integer union all
                   select distinct age from public.school_record_ages(v.school_id) loop
        insert into tests.hof_diff
        select v.school_id, count(*) from (
          (select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name, time_cs, swim_date
             from public.school_team_records(v.school_id)
            where course = v_course and age is not distinct from v_age
           except all
           select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name, time_cs, swim_date
             from public.school_hall_of_fame(v.school_id, v_course, v_age))
          union all
          (select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name, time_cs, swim_date
             from public.school_hall_of_fame(v.school_id, v_course, v_age)
           except all
           select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name, time_cs, swim_date
             from public.school_team_records(v.school_id)
            where course = v_course and age is not distinct from v_age)) d;
      end loop;
    end loop;
    reset role;
  end loop;
end $$;
select tests.eq('the fast school Hall of Fame matches the full one',
  (select coalesce(sum(n), 0)::bigint from tests.hof_diff), 0);
select tests.eq('...checked on at least one school with records',
  (select count(*) > 0 from public.swim_results r join public.clubs c on c.id = r.club_id
    where c.school_id in (select school_id from tests.hof_diff))::int, 1);

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('someone outside the school can''t see it',
  format('select public.school_hall_of_fame(%L, %L)',
         (select school_id from public.school_admins limit 1), 'lcm'));
reset role;
