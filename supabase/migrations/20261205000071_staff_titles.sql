-- =====================================================================
-- SwimHQ update: staff shown as Assistant coach or Secretary
-- =====================================================================
-- Plain-English summary:
--   * On each assistant's card in Club Management the head coach picks
--     their role: Assistant coach or Secretary. This only changes the
--     name shown; they can still do what an assistant coach can.
--   * The separate "Monthly dues" switch on the card decides who can see
--     and tick dues, whatever their role.
--
--   Only the head coach can change either, checked on the server.
--   Safe to run more than once. Run this once in the Supabase SQL Editor.
-- =====================================================================

-- False = shown as "Secretary" instead of "Assistant coach".
alter table public.club_members add column if not exists shows_as_coach boolean not null default true;

-- Head coach: p_title is 'coach' or 'secretary'. Label only.
drop function if exists public.set_staff_title(uuid, text);
create function public.set_staff_title(p_member_id uuid, p_title text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_member public.club_members;
begin
  perform public.require_signed_in();
  if p_title is null or p_title not in ('coach', 'secretary') then
    raise exception 'Pick Assistant coach or Secretary.';
  end if;
  select * into v_member from public.club_members where id = p_member_id;
  if v_member.id is null or not public.is_head_coach(v_member.club_id) then
    raise exception 'Only the head coach can change coach permissions.' using errcode = '42501';
  end if;
  if v_member.role <> 'assistant_coach' then
    raise exception 'Only assistant coaches can be made secretary.';
  end if;
  update public.club_members set shows_as_coach = p_title = 'coach'
   where id = p_member_id;
  perform public.write_audit(v_member.club_id, 'staff_title_changed',
    jsonb_build_object('coach', v_member.user_id, 'title', p_title));
end;
$$;

-- The dues switch: only who can see and tick dues (as in the first
-- dues update), not the role shown.
create or replace function public.set_coach_secretary(p_member_id uuid, p_is_secretary boolean)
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
    raise exception 'Only assistant coaches can be made secretary.';
  end if;
  update public.club_members set is_secretary = coalesce(p_is_secretary, false)
   where id = p_member_id;
  perform public.write_audit(v_member.club_id, 'coach_secretary_changed',
    jsonb_build_object('coach', v_member.user_id, 'is_secretary', coalesce(p_is_secretary, false)));
end;
$$;

revoke execute on function public.set_staff_title(uuid, text) from public, anon;
revoke execute on function public.set_coach_secretary(uuid, boolean) from public, anon;
grant execute on function public.set_staff_title(uuid, text) to authenticated;
grant execute on function public.set_coach_secretary(uuid, boolean) to authenticated;
