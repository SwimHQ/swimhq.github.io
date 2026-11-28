-- Checks that a swimmer can't be added twice and that the head coach can
-- merge two copies (runs last; in club A asst1 is the head coach).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- Two copies of one swimmer, as if added before this update.
alter table public.swimmers disable trigger swimmers_prevent_duplicate;
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubA'), 'Marco', 'Villa', '2011-02-03', 'male'),
       (tests.v('clubA'), 'Marco', 'Villa', '2011-02-03', 'male');
alter table public.swimmers enable trigger swimmers_prevent_duplicate;
select tests.set_v('keep', (select id from public.swimmers where first_name = 'Marco' order by created_at, id limit 1));
select tests.set_v('copy', (select id from public.swimmers where first_name = 'Marco' and id <> tests.v('keep')));

-- ===== Adding the same swimmer again is refused =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.fails('the same name and birthday can''t be added again',
  format('insert into public.swimmers (club_id, first_name, last_name, birth_date, gender) values (%L, ''marco '', '' VILLA'', ''2011-02-03'', ''male'')', tests.v('clubA')));
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubA'), 'Marco', 'Villa', '2012-05-06', 'male');
select tests.eq('another birthday is another swimmer', (select count(*) from public.swimmers where first_name = 'Marco'), 3);
reset role;

-- Times on both copies (one the same), a relay, an alias and a parent.
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
values (tests.v('clubA'), tests.v('keep'), 'lcm', 'free', 50, 3000, 'Meet A', current_date - 10, 'manual'),
       (tests.v('clubA'), tests.v('copy'), 'lcm', 'free', 50, 3000, 'Meet A', current_date - 10, 'manual'),
       (tests.v('clubA'), tests.v('copy'), 'lcm', 'back', 50, 3500, 'Meet A', current_date - 10, 'manual');
insert into public.relay_results (club_id, course, stroke, distance, leg_distance, gender, time_cs, meet_name, swim_date)
values (tests.v('clubA'), 'lcm', 'free', 200, 50, 'male', 15000, 'Meet A', current_date - 10);
insert into public.relay_legs (relay_id, leg, swimmer_id, printed_name)
select id, 1, tests.v('copy'), 'Marco Villa' from public.relay_results where meet_name = 'Meet A';
insert into public.swimmer_name_aliases (club_id, name_key, swimmer_id) values (tests.v('clubA'), 'marco villa jr', tests.v('copy'));
insert into public.parent_links (club_id, swimmer_id, parent_user_id) values (tests.v('clubA'), tests.v('copy'), tests.who('par2'));

-- ===== Running the update merges copies already in the app =====
\i supabase/migrations/20261128000020_duplicate_swimmers.sql

select tests.eq('the copy is gone', (select count(*) from public.swimmers where id = tests.v('copy')), 0);
select tests.eq('the kept swimmer has every time once', (select count(*) from public.swim_results where swimmer_id = tests.v('keep')), 2);
select tests.eq('relays point to the kept swimmer', (select count(*) from public.relay_legs where swimmer_id = tests.v('keep')), 1);
select tests.eq('remembered names point to the kept swimmer', (select count(*) from public.swimmer_name_aliases where swimmer_id = tests.v('keep')), 1);
select tests.eq('the parent link moves', (select count(*) from public.parent_links where swimmer_id = tests.v('keep')), 1);
select tests.eq('moving times leaves no "edited" notes',
  (select count(*) from public.swim_result_changes where swimmer_id in (tests.v('keep'), tests.v('copy'))), 0);
select tests.eq('the audit log says so', (select count(*) from public.audit_log where action = 'swimmers_merged'), 1);
select tests.eq('one Marco Villa born 2011 is left', (select count(*) from public.swimmers
  where first_name = 'Marco' and birth_date = '2011-02-03'), 1);

-- ===== Merging by hand (head coach) =====
select tests.set_v('other', (select id from public.swimmers where first_name = 'Marco' and birth_date = '2012-05-06'));
select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t merge',
  format('select public.merge_swimmers(%L, %L)', tests.v('keep'), tests.v('other')));
select tests.fails('the app can''t call the inside merge',
  format('select public.merge_swimmer_copy(%L, %L)', tests.v('keep'), tests.v('other')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t merge',
  format('select public.merge_swimmers(%L, %L)', tests.v('keep'), tests.v('other')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t be merged with themself',
  format('select public.merge_swimmers(%L, %L)', tests.v('keep'), tests.v('keep')));
select tests.eq('the head coach can merge', public.merge_swimmers(tests.v('keep'), tests.v('other')), 0);
reset role;
select tests.eq('only one Marco is left', (select count(*) from public.swimmers where first_name = 'Marco'), 1);

\echo 'All duplicate swimmer tests passed.'
