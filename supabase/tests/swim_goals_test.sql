-- Checks "My goals". Uses its own club; everything is undone at the end.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

select tests.add_person(n) from unnest(array['gcoach', 'gana', 'gben', 'gpar']) n;
insert into public.clubs (name, status) values ('Goal Club', 'approved');
select tests.set_v('clubG', (select id from public.clubs where name = 'Goal Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('clubG'), tests.who('gcoach'), 'head_coach'),
  (tests.v('clubG'), tests.who('gana'), 'swimmer'),
  (tests.v('clubG'), tests.who('gben'), 'swimmer'),
  (tests.v('clubG'), tests.who('gpar'), 'parent');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, user_id) values
  (tests.v('clubG'), 'Ana', 'Goal', '2012-01-01', 'female', tests.who('gana')),
  (tests.v('clubG'), 'Ben', 'Goal', '2012-01-01', 'male', tests.who('gben'));
select tests.set_v('g' || lower(first_name), id) from public.swimmers where club_id = tests.v('clubG');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubG'), tests.v('gana'), tests.who('gpar'));
create function tests.swim(p_cs integer) returns void language sql security definer as $$
  insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date)
  values (tests.v('clubG'), tests.v('gana'), 'lcm', 'free', 50, p_cs, 'Meet', current_date - 1)
$$;
create function tests.goal(p_cs integer, p_who text default 'gana', p_dist integer default 50) returns text language sql stable as $$
  select format('select public.save_swim_goal(%L, ''lcm'', ''free'', %s, %s)', tests.v(p_who), p_dist, coalesce(p_cs::text, 'null'))
$$;
grant execute on function tests.goal(integer, text, integer) to authenticated;
select tests.swim(3100);

-- ===== The swimmer =====
select set_config('request.jwt.claim.sub', tests.who('gana')::text, false);
set role authenticated;
select public.save_swim_goal(tests.v('gana'), 'lcm', 'free', 50, 3000);
select tests.ok('the goal starts from the best time', (select target_cs = 3000 and start_cs = 3100 from public.swim_goals));
select public.save_swim_goal(tests.v('gana'), 'scm', 'im', 100, 7000);
select tests.ok('no time yet is fine', (select start_cs is null from public.swim_goals where course = 'scm'));
select tests.fails('not slower than the best', tests.goal(3100));
select tests.fails('a time is needed', tests.goal(null));
select tests.fails('a real event is needed', tests.goal(2000, 'gana', 75));
select tests.fails('not for a teammate', tests.goal(2000, 'gben'));
select tests.fails('no writing around the function', 'update public.swim_goals set target_cs = 1');
reset role;

-- Getting closer keeps the start; reaching it starts over.
select tests.swim(3050);
set role authenticated;
select public.save_swim_goal(tests.v('gana'), 'lcm', 'free', 50, 2990);
select tests.ok('changing the target keeps the start', (select target_cs = 2990 and start_cs = 3100
  from public.swim_goals where course = 'lcm'));
reset role;
select tests.swim(2980);
set role authenticated;
select public.save_swim_goal(tests.v('gana'), 'lcm', 'free', 50, 2900);
select tests.ok('a new goal after reaching one starts from today''s best', (select target_cs = 2900 and start_cs = 2980
  from public.swim_goals where course = 'lcm'));
reset role;

-- ===== Who sees and changes them =====
select set_config('request.jwt.claim.sub', tests.who('gben')::text, false);
set role authenticated;
select tests.eq('a teammate sees none', (select count(*) from public.swim_goals), 0);
select tests.fails('...and can''t remove one',
  format('select public.delete_swim_goal(%L, ''lcm'', ''free'', 50)', tests.v('gana')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('gcoach')::text, false);
set role authenticated;
select tests.eq('the coach sees them', (select count(*) from public.swim_goals), 2);
select tests.fails('...but doesn''t set them', tests.goal(2800));
reset role;
select set_config('request.jwt.claim.sub', tests.who('gpar')::text, false);
set role authenticated;
select tests.eq('the parent sees them', (select count(*) from public.swim_goals), 2);
select public.save_swim_goal(tests.v('gana'), 'lcm', 'free', 50, 2850);
select public.delete_swim_goal(tests.v('gana'), 'scm', 'im', 100);
select tests.ok('...can change and remove them', (select count(*) = 1 and min(target_cs) = 2850 from public.swim_goals));
select tests.fails('...but only for their own child', tests.goal(2000, 'gben'));
reset role;
update public.swimmers set status = 'left' where id = tests.v('gana');
set role authenticated;
select tests.fails('no new goals after leaving', tests.goal(2800));
reset role;

rollback;
