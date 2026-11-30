-- Checks that parents can fix their child's name and birthday (and
-- nothing else), and that other people can't.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['kidpar', 'otherpar']) n;
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('clubA'), 'Jonh', 'Smiht', '2014-05-01', 'male')
returning tests.set_v('kid', id);
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
values (tests.v('clubA'), tests.v('kid'), tests.who('kidpar'));

-- ===== The linked parent fixes the name and birthday =====
select set_config('request.jwt.claim.sub', tests.who('kidpar')::text, false);
set role authenticated;
select public.update_child_details(tests.v('kid'), ' John ', 'Smith', '2014-06-01');
select tests.fails('a parent can''t set an empty name',
  format('select public.update_child_details(%L, '''', ''Smith'', ''2014-06-01'')', tests.v('kid')));
select tests.fails('a parent can''t set a birthday in the future',
  format('select public.update_child_details(%L, ''John'', ''Smith'', %L)', tests.v('kid'), current_date + 1));
-- A direct edit is quietly ignored (row rules give the parent no rows to change).
update public.swimmers set gender = 'female' where id = tests.v('kid');
reset role;

select tests.eq('name and birthday were fixed',
  (select count(*) from public.swimmers
    where id = tests.v('kid') and first_name = 'John' and last_name = 'Smith'
      and birth_date = '2014-06-01' and gender = 'male'), 1);
select tests.eq('the change is in the audit log',
  (select count(*) from public.audit_log
    where action = 'parent_edited_swimmer' and details->>'swimmer_id' = tests.v('kid')::text), 1);

-- ===== Other people can't use it =====
select set_config('request.jwt.claim.sub', tests.who('otherpar')::text, false);
set role authenticated;
select tests.fails('a parent of another child can''t edit this swimmer',
  format('select public.update_child_details(%L, ''X'', ''Y'', ''2014-06-01'')', tests.v('kid')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.fails('a stranger can''t edit this swimmer',
  format('select public.update_child_details(%L, ''X'', ''Y'', ''2014-06-01'')', tests.v('kid')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.fails('the superadmin is read only',
  format('select public.update_child_details(%L, ''X'', ''Y'', ''2014-06-01'')', tests.v('kid')));
reset role;

-- ===== Not once the swimmer has left =====
update public.swimmers set status = 'left', left_on = current_date where id = tests.v('kid');
select set_config('request.jwt.claim.sub', tests.who('kidpar')::text, false);
set role authenticated;
select tests.fails('a parent can''t edit a swimmer who left',
  format('select public.update_child_details(%L, ''X'', ''Y'', ''2014-06-01'')', tests.v('kid')));
reset role;
\echo All parent edit tests passed.
