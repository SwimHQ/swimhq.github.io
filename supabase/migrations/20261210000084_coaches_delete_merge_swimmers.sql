-- Coaches can delete or merge swimmers.
--
-- Miguel, 2026-12-10: "Coaches should be able to delete or merge swimmers."
--   * New coach permission "Can delete and merge swimmers". The head coach
--     (and school admins) always can; an assistant coach can once the head
--     coach switches it on, like "Can move swimmers".
--   * delete_swimmer and merge_swimmers now use that permission.
--   * Merging now also moves everything added since the first merge was
--     written: parent-entered times, meet sign-ups, selected-swimmer
--     sessions, alerts, link requests, monthly dues ticks, fees and holds.
--
-- Safe to run twice. Run it after fix_old_updates.sql (if that file is
-- ever run again, run this one again after it).
-- =====================================================================

-- ---------- 1. The permission ----------------------------------------

alter table public.club_members
  add column if not exists can_delete_swimmers boolean not null default false;

-- Head coach or school admin, or an assistant coach with the switch on.
create or replace function public.can_delete_swimmers(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_head_coach(p_club_id)
      or exists (
        select 1 from public.club_members m
         where m.club_id = p_club_id and m.user_id = auth.uid()
           and m.role = 'assistant_coach' and m.can_delete_swimmers
           and public.membership_is_current(m.club_id, m.user_id, m.role))
$$;
revoke execute on function public.can_delete_swimmers(uuid) from public, anon;
grant execute on function public.can_delete_swimmers(uuid) to authenticated;

-- Only the head coach turns the switch on or off.
create or replace function public.set_coach_can_delete_swimmers(p_member_id uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_member public.club_members;
begin
  perform public.require_signed_in();
  select * into v_member from public.club_members where id = p_member_id;
  if v_member.id is null or not public.is_head_coach(v_member.club_id) then
    raise exception 'Only the head coach can change coach permissions.' using errcode = '42501';
  end if;
  if v_member.role <> 'assistant_coach' then
    raise exception 'This switch is only for assistant coaches.';
  end if;
  update public.club_members set can_delete_swimmers = coalesce(p_on, false)
   where id = p_member_id;
  perform public.write_audit(v_member.club_id, 'coach_permissions_changed',
    jsonb_build_object('coach', v_member.user_id, 'can_delete_swimmers', coalesce(p_on, false)));
end;
$$;
revoke execute on function public.set_coach_can_delete_swimmers(uuid, boolean) from public, anon;
grant execute on function public.set_coach_can_delete_swimmers(uuid, boolean) to authenticated;

-- ---------- 2. Delete a swimmer --------------------------------------

-- Same as before, but for every coach with the permission.
create or replace function public.delete_swimmer(p_swimmer_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_parents uuid[];
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id for update;
  if v_swimmer.id is null or not public.can_delete_swimmers(v_swimmer.club_id) then
    raise exception 'You don''t have permission to delete swimmers. Ask your head coach.' using errcode = '42501';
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

-- ---------- 3. Merge two swimmers ------------------------------------

-- Moves everything from p_copy to p_keep, then removes p_copy. Returns
-- how many times were moved. Only used by merge_swimmers and the
-- duplicate-swimmers update.
create or replace function public.merge_swimmer_copy(p_keep uuid, p_copy uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_keep public.swimmers;
  v_copy public.swimmers;
  v_moved integer;
begin
  select * into v_keep from public.swimmers where id = p_keep for update;
  select * into v_copy from public.swimmers where id = p_copy for update;
  if v_keep.id is null or v_copy.id is null then
    raise exception 'One of these swimmers is no longer in the app. Reload and try again.';
  end if;
  if v_keep.id = v_copy.id then
    raise exception 'Pick two different swimmers to merge.';
  end if;
  if v_keep.club_id <> v_copy.club_id then
    raise exception 'Both swimmers must be in the same club.';
  end if;
  if v_keep.user_id is not null and v_copy.user_id is not null then
    raise exception 'Both swimmers have their own login, so they can''t be merged. Unlink one login first.';
  end if;

  -- The login moves to the swimmer that is kept.
  if v_copy.user_id is not null then
    update public.swimmers set user_id = null where id = v_copy.id;
    update public.swimmers set user_id = v_copy.user_id where id = v_keep.id;
  end if;

  -- History rows first, so the clean-up below doesn't leave notes behind.
  update public.swim_result_changes  set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.attendance_changes   set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.result_notifications set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Times saved on both are kept once.
  delete from public.swim_results c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.swim_results k
                  where k.swimmer_id = v_keep.id and k.course = c.course and k.stroke = c.stroke
                    and k.distance = c.distance and k.time_cs = c.time_cs
                    and k.swim_date = c.swim_date);
  update public.swim_results set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  get diagnostics v_moved = row_count;

  -- Parent-entered (unofficial) times, also kept once.
  delete from public.unofficial_times c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.unofficial_times k
                  where k.swimmer_id = v_keep.id and k.course = c.course and k.stroke = c.stroke
                    and k.distance = c.distance and k.time_cs = c.time_cs
                    and k.swim_date = c.swim_date);
  update public.unofficial_times set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Attendance: when both were marked for one session, the kept
  -- swimmer's mark stays.
  delete from public.attendance c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.attendance k
                  where k.swimmer_id = v_keep.id and k.session_id = c.session_id);
  update public.attendance set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Moving rows writes "edited" notes in the history; they aren't real
  -- changes, so they are dropped.
  delete from public.swim_result_changes
   where swimmer_id in (v_keep.id, v_copy.id) and changed_at = now();
  delete from public.attendance_changes
   where swimmer_id in (v_keep.id, v_copy.id) and changed_at = now();

  update public.relay_legs set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.swimmer_name_aliases set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.notifications set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.swimmers set moved_from_id = v_keep.id where moved_from_id = v_copy.id;

  -- Meet sign-ups and "selected swimmers only" sessions.
  delete from public.event_swimmers c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.event_swimmers k
                  where k.swimmer_id = v_keep.id and k.event_id = c.event_id);
  update public.event_swimmers set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  delete from public.weekly_session_swimmers c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.weekly_session_swimmers k
                  where k.swimmer_id = v_keep.id and k.weekly_session_id = c.weekly_session_id);
  update public.weekly_session_swimmers set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Waiting link requests move unless the same person already asked.
  delete from public.link_requests c
   where c.swimmer_id = v_copy.id and c.status = 'pending'
     and exists (select 1 from public.link_requests k
                  where k.swimmer_id = v_keep.id and k.user_id = c.user_id and k.status = 'pending');
  update public.link_requests set swimmer_id = v_keep.id where swimmer_id = v_copy.id;

  -- Monthly dues: paid months move; the kept swimmer's own fee and
  -- on-hold setting win when both have one.
  delete from public.dues_payments c
   where c.swimmer_id = v_copy.id
     and exists (select 1 from public.dues_payments k
                  where k.swimmer_id = v_keep.id and k.month = c.month);
  update public.dues_payments set swimmer_id = v_keep.id where swimmer_id = v_copy.id;
  update public.dues_swimmer_fees set swimmer_id = v_keep.id
   where swimmer_id = v_copy.id
     and not exists (select 1 from public.dues_swimmer_fees where swimmer_id = v_keep.id);
  update public.dues_holds set swimmer_id = v_keep.id
   where swimmer_id = v_copy.id
     and not exists (select 1 from public.dues_holds where swimmer_id = v_keep.id);

  insert into public.parent_links (club_id, swimmer_id, parent_user_id, created_at)
  select club_id, v_keep.id, parent_user_id, created_at
    from public.parent_links where swimmer_id = v_copy.id
  on conflict (swimmer_id, parent_user_id) do nothing;

  -- Removes the copy (its group history, unused invite codes and
  -- anything left above go with it).
  delete from public.swimmers where id = v_copy.id;

  perform public.write_audit(v_keep.club_id, 'swimmers_merged',
    jsonb_build_object('name', v_keep.first_name || ' ' || v_keep.last_name,
                       'merged', v_copy.first_name || ' ' || v_copy.last_name,
                       'times_moved', v_moved));
  return v_moved;
end;
$$;
revoke execute on function public.merge_swimmer_copy(uuid, uuid) from public, anon, authenticated;

-- A coach with the permission merges two swimmers by hand.
create or replace function public.merge_swimmers(p_keep uuid, p_copy uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_keep;
  if v_club is null or not public.can_delete_swimmers(v_club) then
    raise exception 'You don''t have permission to merge swimmers. Ask your head coach.' using errcode = '42501';
  end if;
  return public.merge_swimmer_copy(p_keep, p_copy);
end;
$$;
revoke execute on function public.merge_swimmers(uuid, uuid) from public, anon;
grant execute on function public.merge_swimmers(uuid, uuid) to authenticated;
