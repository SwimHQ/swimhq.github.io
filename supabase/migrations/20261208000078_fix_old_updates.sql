-- =====================================================================
-- SwimHQ fix-up: finish two old updates that didn't fully apply
-- =====================================================================
-- Plain-English summary:
--   The "which updates ran" check showed two old files as not run:
--   * no_duplicate_clubs.sql: the rule "no two clubs in one country with
--     the same name" was never switched on. This adds it, but only if no
--     clubs already share a name. If some do, it lists them (in the
--     Results/Messages) and changes nothing, so you can fix the names first.
--   * delete_swimmer.sql: the "Delete swimmer" action is an older copy.
--     This puts back the current one.
--   Safe to run more than once.
-- =====================================================================

do $fix$
declare
  v_dupes text;
begin
  if to_regclass('public.clubs_unique_name_per_country') is not null then
    raise notice 'Duplicate club rule is already on.';
    return;
  end if;

  select string_agg(format('"%s" (%s) x%s', min_name, country, n), '; ')
    into v_dupes
    from (select min(name) as min_name, country, count(*) as n
            from public.clubs
           group by lower(regexp_replace(trim(name), '\s+', ' ', 'g')), country
          having count(*) > 1) d;

  if v_dupes is not null then
    raise warning 'Not switched on yet: these clubs share a name: %. Rename or delete the extra ones, then run this again.', v_dupes;
    return;
  end if;

  execute $sql$
    create unique index if not exists clubs_unique_name_per_country
      on public.clubs (lower(regexp_replace(trim(name), '\s+', ' ', 'g')), country)
  $sql$;
  raise notice 'Duplicate club rule switched on.';
end
$fix$;

-- Same as delete_swimmer.sql, but "create or replace" so it can run again.
create or replace function public.delete_swimmer(p_swimmer_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_parents uuid[];
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id for update;
  if v_swimmer.id is null or not public.is_head_coach(v_swimmer.club_id) then
    raise exception 'Only the head coach of this swimmer''s club can delete them.' using errcode = '42501';
  end if;

  select coalesce(array_agg(parent_user_id), '{}') into v_parents
    from public.parent_links where swimmer_id = p_swimmer_id;

  -- Removes the swimmer; attendance, times, group history, parent links
  -- and invite codes go with them.
  delete from public.swimmers where id = p_swimmer_id;

  -- The change history and pending alerts would otherwise stay behind.
  delete from public.attendance_changes   where swimmer_id = p_swimmer_id;
  delete from public.swim_result_changes  where swimmer_id = p_swimmer_id;
  delete from public.result_notifications where swimmer_id = p_swimmer_id;

  -- Their login stops being a swimmer of this club, so it can't see
  -- teammates any more.
  if v_swimmer.user_id is not null then
    delete from public.club_members
     where club_id = v_swimmer.club_id and user_id = v_swimmer.user_id and role = 'swimmer';
  end if;
  -- Their parents stop being parents in this club, unless they have
  -- another child here.
  delete from public.club_members m
   where m.club_id = v_swimmer.club_id and m.role = 'parent'
     and m.user_id = any (v_parents)
     and not exists (select 1 from public.parent_links l
                      where l.club_id = m.club_id and l.parent_user_id = m.user_id);

  -- Only the name is kept, so the head coach can see what happened.
  perform public.write_audit(v_swimmer.club_id, 'swimmer_deleted',
    jsonb_build_object('name', v_swimmer.first_name || ' ' || v_swimmer.last_name));
end;
$$;
revoke execute on function public.delete_swimmer(uuid) from public, anon;
grant execute on function public.delete_swimmer(uuid) to authenticated;

-- What happened (shown in Results):
select case
         when to_regclass('public.clubs_unique_name_per_country') is not null
           then 'Done. Duplicate club rule is on and Delete swimmer is up to date.'
         else 'Delete swimmer is up to date, but the duplicate club rule is NOT on yet because these clubs share a name: '
              || (select string_agg(format('"%s" (%s) x%s', min_name, country, n), '; ')
                    from (select min(name) as min_name, country, count(*) as n
                            from public.clubs
                           group by lower(regexp_replace(trim(name), '\s+', ' ', 'g')), country
                          having count(*) > 1) d)
              || '. Rename or delete the extra ones, then run this file again.'
       end as result;
