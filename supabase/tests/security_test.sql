-- Checks the security tightening (runs last).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.eq('signed-out visitors can call no app actions',
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')), 0);

select tests.ok('signed-in users can still call the app actions',
  has_function_privilege('authenticated', 'public.save_attendance(uuid, jsonb)', 'execute')
  and has_function_privilege('authenticated', 'public.is_club_member(uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.redeem_invite_code(text)', 'execute'));

select tests.ok('internal helpers stay closed to users',
  not has_function_privilege('authenticated', 'public.write_audit(uuid, text, jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.get_push_keys()', 'execute')
  and not has_function_privilege('authenticated', 'public.generate_code()', 'execute'));

select tests.ok('the push sender can still reach its helpers',
  has_function_privilege('service_role', 'public.get_push_keys()', 'execute')
  and has_function_privilege('service_role', 'public.claim_push_batch(integer)', 'execute'));

create function public.zz_new_function_check() returns int language sql as $$ select 1 $$;
select tests.ok('actions added later are closed to signed-out visitors but open to users',
  not has_function_privilege('anon', 'public.zz_new_function_check()', 'execute')
  and has_function_privilege('authenticated', 'public.zz_new_function_check()', 'execute'));
drop function public.zz_new_function_check();

select tests.ok('invite codes look right',
  (select bool_and(public.generate_code() ~ '^[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}$') from generate_series(1, 200)));
select tests.eq('invite codes are all different',
  (select count(distinct public.generate_code()) from generate_series(1, 500)), 500::bigint);

-- Guards for every later update: these catch a new table or action that
-- forgot the usual protections.
select tests.eq('every table has row level security turned on',
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity), 0);

select tests.eq('every action that runs with extra rights has a fixed search path',
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')), 0);

select tests.eq('signed-out visitors can read no tables or views',
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'm')
      and has_table_privilege('anon', c.oid, 'select')), 0);

select tests.ok('the private push key stays unreadable for users',
  not has_table_privilege('authenticated', 'public.push_keys', 'select'));

\echo All security tests passed.
