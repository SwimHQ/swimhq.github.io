-- Checks that people can set their own birthday, not someone else's, and
-- that coaches can see each other's birthdays.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
update public.profiles set birth_date = '1990-03-04' where id = tests.who('asst1');
-- Changing another person's birthday is quietly ignored (no rows match).
update public.profiles set birth_date = '1980-01-01' where id = tests.who('hc1');
select tests.fails('a birthday can''t be in the future',
  format('update public.profiles set birth_date = %L where id = %L',
         current_date + 1, tests.who('asst1')));
reset role;

select tests.eq('own birthday saved',
  (select count(*) from public.profiles
    where id = tests.who('asst1') and birth_date = '1990-03-04'), 1);
select tests.eq('someone else''s birthday not changed',
  (select count(*) from public.profiles
    where id = tests.who('hc1') and birth_date is not null), 0);

select set_config('request.jwt.claim.sub', tests.who('hc1')::text, false);
set role authenticated;
select tests.eq('the head coach sees the assistant''s birthday',
  (select count(*) from public.profiles
    where id = tests.who('asst1') and birth_date = '1990-03-04'), 1);
reset role;
