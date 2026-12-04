-- =====================================================================
-- SwimHQ update: server checks for admin actions
-- =====================================================================
-- Plain-English summary:
--   A check of every admin screen and database call (2026-12-04) found
--   that the database already refuses anyone without the right role.
--   This file closes two tiny gaps and then checks YOUR live database:
--
--   1. Any signed-in person could ask "is person X a coach in club Y?"
--      if they knew both hidden ids. Now only that club's head coach
--      (or its school admins) gets an answer, when assigning coaches
--      to a group.
--   2. A new group's "created by" name could be set to someone else by
--      a hand-made request. It is now always the person who made it.
--   3. At the end it lists anything in the live database that is not
--      protected (for example an update file that was never run). If
--      everything is fine you see one row: "All checks passed".
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- 1. Group coach assignment asks the question on the server only.
create or replace function public.can_assign_group_coach(p_club_id uuid, p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_head_coach(p_club_id) and public.is_coach_in_club(p_club_id, p_user_id)
$$;
revoke execute on function public.can_assign_group_coach(uuid, uuid) from public, anon;
grant execute on function public.can_assign_group_coach(uuid, uuid) to authenticated, service_role;

drop policy if exists "Head coach assigns coaches" on public.group_coaches;
create policy "Head coach assigns coaches" on public.group_coaches
  for insert to authenticated with check (public.can_assign_group_coach(club_id, user_id));

-- The app never calls this directly; only the rules above and the
-- database's own triggers use it.
revoke execute on function public.is_coach_in_club(uuid, uuid) from public, anon, authenticated;
grant execute on function public.is_coach_in_club(uuid, uuid) to service_role;

-- 2. "Created by" on a new group is always the signed-in person.
create or replace function public.stamp_group_creator()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is not null then
    new.created_by := auth.uid();
  end if;
  return new;
end;
$$;
revoke execute on function public.stamp_group_creator() from public, anon, authenticated;

drop trigger if exists groups_stamp_creator on public.groups;
create trigger groups_stamp_creator
  before insert on public.groups
  for each row execute function public.stamp_group_creator();

-- 3. Check the live database. Each row is something to fix; send a
--    screenshot to Claude if you see anything other than
--    "All checks passed".
with problems as (
  -- Every table needs privacy rules (RLS) switched on.
  select 'Table has no privacy rules (RLS off)' as problem, c.relname::text as item
    from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
     and not c.relrowsecurity
  union all
  -- Signed-out visitors should not reach any table or view.
  select 'Signed-out visitors can open this table', c.relname::text
    from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm')
     and has_table_privilege('anon', c.oid, 'select, insert, update, delete')
  union all
  -- Signed-out visitors should not run any SwimHQ function.
  select 'Signed-out visitors can run this function', p.proname::text
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and has_function_privilege('anon', p.oid, 'execute')
     and not exists (select 1 from pg_depend d
                      where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e')
  union all
  -- Functions that skip the privacy rules must pin where they look.
  select 'Admin function has no fixed search path', p.proname::text
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prosecdef
     and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) x where x like 'search_path=%')
  union all
  -- One function from each admin update: if one is missing, that
  -- update file was never run.
  select 'Update not run yet (function missing)', f
    from unnest(array[
      'approve_club', 'set_coach_permissions', 'transfer_head_coach', 'move_swimmers',
      'save_attendance', 'save_event', 'save_swim_result', 'delete_swimmer',
      'import_swim_results', 'merge_swimmers', 'update_relay_type', 'save_unofficial_time',
      'update_child_details', 'register_school', 'school_club_stats', 'post_school_announcement',
      'move_swimmer_to_club', 'set_school_logo', 'delete_club', 'set_result_places',
      'set_club_logo', 'save_meet_swimmers', 'can_assign_group_coach']) f
   where not exists (select 1 from pg_proc p
                      where p.pronamespace = 'public'::regnamespace and p.proname = f)
)
select problem, item from problems
union all
select 'All checks passed', '' where not exists (select 1 from problems)
order by 1, 2;
