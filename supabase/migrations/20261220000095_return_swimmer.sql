-- =====================================================================
-- SwimHQ update: swimmers who left can come back
-- =====================================================================
-- Plain-English summary:
--   * The roster now has a "Left the club" section. Each swimmer there
--     has a "Return to club" button.
--   * Returning puts the swimmer back in the club, in the group the
--     coach picks (or no group). Their old attendance, times and move
--     history are all still there.
--   * If the swimmer has their own login, they can see the club again
--     straight away. Parent links ended when they left, so parents link
--     again (QR code, invite link or "Find my child's club").
--   * If the coach already added them again as a new swimmer, this
--     stops and says to use "Merge with another swimmer" instead.
--   * Any coach of the club can do this (the same coaches who can mark
--     a swimmer as left). Checked on the server.
--
--   Safe to run more than once. Run this once in the Supabase SQL Editor.
-- =====================================================================

create or replace function public.return_swimmer(p_swimmer_id uuid, p_group_id uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_today date;
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id for update;
  if v_swimmer.id is null or not public.is_coach(v_swimmer.club_id) then
    raise exception 'Only coaches of this swimmer''s club can do this.' using errcode = '42501';
  end if;
  if v_swimmer.status = 'active' then
    return;
  end if;
  if p_group_id is not null and not exists (
    select 1 from public.groups g
    where g.id = p_group_id and g.club_id = v_swimmer.club_id and g.archived_at is null
  ) then
    raise exception 'Choose one of this club''s training groups.';
  end if;

  -- Re-added as a new swimmer while away? Don't make a second copy.
  if exists (
    select 1 from public.swimmers s
    where s.club_id = v_swimmer.club_id and s.status = 'active' and s.id <> v_swimmer.id
      and s.birth_date = v_swimmer.birth_date
      and public.swimmer_name_key(s.first_name, s.last_name)
          = public.swimmer_name_key(v_swimmer.first_name, v_swimmer.last_name)
  ) then
    raise exception '% % is already back in the club as a new swimmer. Open that swimmer and use "Merge with another swimmer" instead.',
      v_swimmer.first_name, v_swimmer.last_name using errcode = '23505';
  end if;

  v_today := public.club_today(v_swimmer.club_id);
  insert into public.group_moves
    (club_id, swimmer_id, from_group_id, to_group_id, direction, effective_date, notify, moved_by)
  values
    (v_swimmer.club_id, p_swimmer_id, null, p_group_id, 'joined', v_today, false, auth.uid());

  update public.swimmers
     set status = 'active', left_on = null, current_group_id = p_group_id
   where id = p_swimmer_id;
end;
$$;

revoke execute on function public.return_swimmer(uuid, uuid) from public, anon;
grant execute on function public.return_swimmer(uuid, uuid) to authenticated;
