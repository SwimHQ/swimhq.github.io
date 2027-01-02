-- Checks the training plan: only the club's coaches can see it, and who
-- can change what.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['tphead', 'tpasst', 'tpswimmer', 'tpparent', 'tpoutsider', 'tpboss']) n;
insert into public.clubs (name, status) values ('Plan Club', 'approved'), ('Plan Club Two', 'approved');
select tests.set_v('tpclub', (select id from public.clubs where name = 'Plan Club'));
select tests.set_v('tptwo', (select id from public.clubs where name = 'Plan Club Two'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('tpclub'), tests.who('tphead'), 'head_coach'),
  (tests.v('tpclub'), tests.who('tpasst'), 'assistant_coach'),
  (tests.v('tpclub'), tests.who('tpswimmer'), 'swimmer'),
  (tests.v('tpclub'), tests.who('tpparent'), 'parent'),
  (tests.v('tptwo'), tests.who('tpoutsider'), 'head_coach');
insert into public.groups (club_id, name, level) values
  (tests.v('tpclub'), 'Sharks', 2), (tests.v('tpclub'), 'Minnows', 1), (tests.v('tptwo'), 'Others', 1);
select tests.set_v('tpg1', (select id from public.groups where name = 'Sharks' and club_id = tests.v('tpclub')));
select tests.set_v('tpg2', (select id from public.groups where name = 'Minnows' and club_id = tests.v('tpclub')));
select tests.set_v('tpg3', (select id from public.groups where name = 'Others' and club_id = tests.v('tptwo')));

-- A plan for p_group: one line a day, from p_from days after today.
create function tests.plan_days(p_group uuid, p_from int, p_to int, p_focus text) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('group_id', p_group, 'day', public.club_today(tests.v('tpclub')) + n,
    'focus', p_focus, 'metres_from', 1000, 'metres_to', 1300, 'goal', 'Long strokes')) from generate_series(p_from, p_to) n
$$;
create function tests.save_plan(p_days jsonb) returns text language sql as $$
  select format('select public.save_training_plan(%L, %L)', tests.v('tpclub'), p_days)
$$;
create function tests.plan_day(n int) returns date language sql as $$ select public.club_today(tests.v('tpclub')) + n $$;
grant execute on all functions in schema tests to authenticated;

select set_config('request.jwt.claim.sub', tests.who('tphead')::text, false);
set role authenticated;
select tests.eq('the whole plan is saved',
  public.save_training_plan(tests.v('tpclub'), tests.plan_days(tests.v('tpg1'), -2, 5, 'Technique'),
    jsonb_build_array(jsonb_build_object('monday', date_trunc('week', tests.plan_day(0))::date, 'note', 'Lagoon Cup')))::int, 8);
select tests.eq('its span', (select (last_day - first_day)::int from public.training_plan_span(tests.v('tpclub'))), 7);
select tests.eq('its week note', (select count(*)::int from public.training_plan_weeks), 1);
select tests.fails('a group of another club', tests.save_plan(tests.plan_days(tests.v('tpg3'), 0, 1, 'Technique')));
select tests.fails('an empty plan', tests.save_plan('[]'));
select tests.fails('nobody writes the table directly',
  format('update public.training_plan_days set goal = %L where group_id = %L', 'x', tests.v('tpg1')));
reset role;

-- An assistant coach sees it, changes a day and puts it back.
select set_config('request.jwt.claim.sub', tests.who('tpasst')::text, false);
set role authenticated;
select tests.eq('an assistant coach sees the plan', (select count(*)::int from public.training_plan_days), 8);
select tests.fails('but can''t upload one', tests.save_plan(tests.plan_days(tests.v('tpg1'), 0, 1, 'Speed')));
select public.change_training_plan_day(tests.v('tpg1'), tests.plan_day(1), ' Aerobic ', 3200, null, false, 'Pull');
select public.change_training_plan_day(tests.v('tpg1'), tests.plan_day(1), 'Easy', 2000, null, true, 'Loosen up');
select tests.eq('a changed day', ((select focus || metres_to || optional || (before ->> 'focus') from public.training_plan_days
  where group_id = tests.v('tpg1') and day = tests.plan_day(1)) = 'Easy2000trueTechnique')::int, 1);
select public.put_back_training_plan_day(tests.v('tpg1'), tests.plan_day(1));
select tests.eq('put back', ((select focus || metres_from || '-' || metres_to || optional || (before is null) || goal from public.training_plan_days
  where group_id = tests.v('tpg1') and day = tests.plan_day(1)) = 'Technique1000-1300falsetrueLong strokes')::int, 1);
select public.put_back_training_plan_day(tests.v('tpg1'), tests.plan_day(1));
select tests.eq('putting back twice does no harm', (select count(*)::int from public.training_plan_days), 8);
select public.change_training_plan_day(tests.v('tpg2'), tests.plan_day(2), 'Kick', null, null, false, null);
select tests.eq('a day typed in', (select count(*)::int from public.training_plan_days where group_id = tests.v('tpg2') and metres_from is null), 1);
select public.change_training_plan_day(tests.v('tpg2'), tests.plan_day(2), 'Kick', 500, null, false, null);
select public.put_back_training_plan_day(tests.v('tpg2'), tests.plan_day(2));
select tests.eq('is taken away again', (select count(*)::int from public.training_plan_days where group_id = tests.v('tpg2')), 0);
select tests.fails('a day needs a focus', format('select public.change_training_plan_day(%L, %L, %L, 1, 1, false, null)', tests.v('tpg1'), tests.plan_day(1), ' '));
select tests.fails('another club''s group', format('select public.change_training_plan_day(%L, %L, %L, 1, 1, false, null)', tests.v('tpg3'), tests.plan_day(1), 'Easy'));
select public.save_training_swum(tests.v('tpg1'), tests.plan_day(0), 1000, 1300);
select public.save_training_swum(tests.v('tpg1'), tests.plan_day(-1), 900, null, ' Pool closed early ');
select tests.eq('what was swum', ((select string_agg(metres_from || '-' || metres_to || coalesce(note, ''), ',' order by day) from public.training_swum) = '900-900Pool closed early,1000-1300')::int, 1);
select tests.fails('not for tomorrow', format('select public.save_training_swum(%L, %L, 900)', tests.v('tpg1'), tests.plan_day(1)));
select tests.fails('nor another club', format('select public.save_training_swum(%L, %L, 900)', tests.v('tpg3'), tests.plan_day(0)));
select public.save_training_swum(tests.v('tpg1'), tests.plan_day(-1), null);
select tests.eq('taken away again', (select count(*)::int from public.training_swum), 1);
reset role;

-- A new plan replaces the days from today on, and only as far as it goes.
select set_config('request.jwt.claim.sub', tests.who('tphead')::text, false);
set role authenticated;
select public.save_training_plan(tests.v('tpclub'), tests.plan_days(tests.v('tpg1'), -3, 3, 'Speed'));
select tests.eq('past days and later days stay', ((select string_agg(left(focus, 1), '' order by day) from public.training_plan_days) = 'STTSSSSTT')::int, 1);
select tests.eq('and so does what was swum', (select count(*)::int from public.training_swum), 1);
reset role;

-- Swimmers, parents and other clubs see nothing at all and change nothing.
create function tests.plan_is_closed(p_name text) returns void language plpgsql as $$
begin
  perform tests.eq(p_name || ' sees no plan', (select count(*)::int from public.training_plan_days), 0);
  perform tests.eq(p_name || ' sees no week notes', (select count(*)::int from public.training_plan_weeks), 0);
  perform tests.eq(p_name || ' sees nothing swum', (select count(*)::int from public.training_swum), 0);
  perform tests.eq(p_name || ' gets no span', (select count(first_day)::int from public.training_plan_span(tests.v('tpclub'))), 0);
  perform tests.fails(p_name || ' can''t upload', tests.save_plan(tests.plan_days(tests.v('tpg1'), 0, 1, 'Speed')));
  perform tests.fails(p_name || ' can''t change a day', format('select public.change_training_plan_day(%L, %L, %L, 1, 1, false, null)', tests.v('tpg1'), tests.plan_day(1), 'Easy'));
  perform tests.fails(p_name || ' can''t put back', format('select public.put_back_training_plan_day(%L, %L)', tests.v('tpg1'), tests.plan_day(1)));
  perform tests.fails(p_name || ' can''t write metres', format('select public.save_training_swum(%L, %L, 900)', tests.v('tpg1'), tests.plan_day(0)));
end $$;
grant execute on function tests.plan_is_closed(text) to authenticated;
select set_config('request.jwt.claim.sub', tests.who('tpswimmer')::text, false);
set role authenticated;
select tests.plan_is_closed('a swimmer');
reset role;
select set_config('request.jwt.claim.sub', tests.who('tpparent')::text, false);
set role authenticated;
select tests.plan_is_closed('a parent');
reset role;
select set_config('request.jwt.claim.sub', tests.who('tpoutsider')::text, false);
set role authenticated;
select tests.plan_is_closed('another club''s coach');
reset role;
