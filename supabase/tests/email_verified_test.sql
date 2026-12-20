-- Checks "sign in before confirming your email" (my_email_verified).
-- Runs inside a transaction that is rolled back.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;
begin;

-- A parent who signed up with Supabase's "Confirm email" switched off:
-- Supabase marks the account confirmed the moment it is made.
select tests.add_person('ev_new');
update auth.users set created_at = now() - interval '1 hour',
       email_confirmed_at = now() - interval '1 hour'
 where id = tests.who('ev_new');
-- Someone who confirmed through Supabase's own link (switch still on).
select tests.add_person('ev_link');
update auth.users set created_at = now() - interval '1 day',
       email_confirmed_at = now() - interval '2 hours'
 where id = tests.who('ev_link');

-- Running the file again doesn't mark new accounts confirmed.
\i supabase/migrations/20261220000092_email_verified.sql
select tests.ok('a new account is not confirmed yet',
  (select email_verified_at is null from public.profiles where id = tests.who('ev_new')));

-- Signed in with a password: still not confirmed.
select set_config('request.jwt.claim.sub', tests.who('ev_new')::text, false);
select set_config('request.jwt.claims', '{"amr":[{"method":"password","timestamp":1}]}', false);
set role authenticated;
select tests.ok('password sign-in is not confirmed', public.my_email_verified() = false);
select tests.fails('can''t mark yourself confirmed',
  format('update public.profiles set email_verified_at = now() where id = %L', tests.who('ev_new')));
reset role;
select tests.ok('still not confirmed',
  (select email_verified_at is null from public.profiles where id = tests.who('ev_new')));

-- Opened the link in the email: confirmed, and it stays that way.
select set_config('request.jwt.claims', '{"amr":[{"method":"otp","timestamp":2}]}', false);
set role authenticated;
select tests.ok('email link sign-in confirms', public.my_email_verified() = true);
reset role;
select set_config('request.jwt.claims', '{"amr":[{"method":"password","timestamp":3}]}', false);
set role authenticated;
select tests.ok('stays confirmed with a password sign-in later', public.my_email_verified() = true);
reset role;

-- Confirmed through Supabase's own link earlier.
select set_config('request.jwt.claim.sub', tests.who('ev_link')::text, false);
set role authenticated;
select tests.ok('Supabase confirm link counts', public.my_email_verified() = true);
reset role;

-- Not signed in.
select set_config('request.jwt.claim.sub', '', false);
select set_config('request.jwt.claims', '', false);
set role anon;
select tests.fails('signed-out people can''t call it', 'select public.my_email_verified()');
reset role;

rollback;
