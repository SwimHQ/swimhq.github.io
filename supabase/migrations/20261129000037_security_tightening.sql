-- =====================================================================
-- SwimHQ update: security tightening (from the security check)
-- =====================================================================
-- Plain-English summary:
--   * People who are NOT signed in can no longer call any of the app's
--     database actions at all. Before, about 30 of them could be called
--     (they all refused because nobody was signed in, so nothing leaked,
--     but it is safer if they can't be reached at all).
--   * Signed-in people keep exactly the actions they had before.
--   * New actions added later are closed to signed-out people too.
--   * Invite codes now come from a secure random source, so they can't
--     be predicted.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- 1. Keep what signed-in users (and the server) can call today, by
--    granting it to them directly...
do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as sig,
           has_function_privilege('authenticated', p.oid, 'execute') as for_users,
           has_function_privilege('service_role', p.oid, 'execute') as for_server
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f'
  loop
    if f.for_users then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
    if f.for_server then
      execute format('grant execute on function %s to service_role', f.sig);
    end if;
  end loop;
end $$;

-- 2. ...then take every action away from "everyone" and from signed-out
--    visitors.
revoke execute on all functions in schema public from public, anon;

-- 3. The same for actions added in later updates.
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from public, anon;
alter default privileges in schema public grant execute on functions to authenticated, service_role;

-- 4. Invite codes from a secure random source (gen_random_uuid) instead
--    of random(), which is predictable.
create or replace function public.generate_code()
returns text language plpgsql volatile set search_path = public as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  bytes bytea := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid());
  v text := '';
  b int;
  i int := 0;
  n int := 0;
begin
  -- Bytes 6-8 of a random uuid hold version bits, so skip them.
  while n < 8 loop
    if i % 16 not in (6, 8) then
      b := get_byte(bytes, i);
      -- 248 = 31 * 8: dropping bigger bytes keeps every letter equally likely.
      if b < 248 then
        v := v || substr(alphabet, 1 + b % 31, 1);
        n := n + 1;
        if n = 4 then v := v || '-'; end if;
      end if;
    end if;
    i := i + 1;
    if i >= 32 then
      bytes := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid());
      i := 0;
    end if;
  end loop;
  return v;
end;
$$;
revoke execute on function public.generate_code() from public, anon, authenticated;
