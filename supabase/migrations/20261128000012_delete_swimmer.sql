-- Lets the head coach delete a swimmer for good.
--
-- This is for mistakes (a swimmer added twice, or by accident). A swimmer
-- who stops coming should be marked as left instead, which keeps their
-- history and times.
--
-- Deleting removes the swimmer and everything about them in this club:
-- attendance, times and PBs, group history, parent links, invite codes,
-- and the change history of their marks and times. Their login (and any
-- parent's login) is not deleted, but it leaves the club. A parent stays
-- only if they have another child in the club.
--
-- Only the club's head coach can do this. The app owner (superadmin) is
-- read only inside clubs, so they can't either.

create function public.delete_swimmer(p_swimmer_id uuid)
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
