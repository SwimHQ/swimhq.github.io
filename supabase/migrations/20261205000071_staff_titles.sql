-- =====================================================================
-- SwimHQ update: staff shown as Coach, Secretary, or both
-- =====================================================================
-- Plain-English summary:
--   * On each assistant's card in Club Management the head coach picks
--     Coach, Secretary or Both.
--       Coach     -> "Assistant coach" (no dues)
--       Secretary -> "Secretary" (can do dues)
--       Both      -> "Assistant coach · Secretary" (can do dues)
--   * This only changes the name shown. Everyone on the card can still do
--     what an assistant coach can (attendance, times, PDFs), as Miguel
--     chose on 2026-12-05.
--
--   Only the head coach can change it, checked on the server.
--   Safe to run more than once. Run this once in the Supabase SQL Editor.
-- =====================================================================

-- False = shown as "Secretary" only. Only matters when is_secretary is on.
alter table public.club_members add column if not exists shows_as_coach boolean not null default true;

-- Head coach: p_title is 'coach', 'secretary' or 'both'.
create or replace function public.set_staff_title(p_member_id uuid, p_title text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_member public.club_members;
begin
  perform public.require_signed_in();
  if p_title is null or p_title not in ('coach', 'secretary', 'both') then
    raise exception 'Pick Coach, Secretary or Both.';
  end if;
  select * into v_member from public.club_members where id = p_member_id;
  if v_member.id is null or not public.is_head_coach(v_member.club_id) then
    raise exception 'Only the head coach can change coach permissions.' using errcode = '42501';
  end if;
  if v_member.role <> 'assistant_coach' then
    raise exception 'Only assistant coaches can be made secretary.';
  end if;
  update public.club_members
     set is_secretary = p_title <> 'coach',
         shows_as_coach = p_title <> 'secretary'
   where id = p_member_id;
  perform public.write_audit(v_member.club_id, 'staff_title_changed',
    jsonb_build_object('coach', v_member.user_id, 'title', p_title));
end;
$$;

-- The old Secretary switch: turning it off makes them a plain coach again.
create or replace function public.set_coach_secretary(p_member_id uuid, p_is_secretary boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.set_staff_title(p_member_id,
    case when coalesce(p_is_secretary, false) then 'both' else 'coach' end);
end;
$$;

revoke execute on function public.set_staff_title(uuid, text) from public, anon;
revoke execute on function public.set_coach_secretary(uuid, boolean) from public, anon;
grant execute on function public.set_staff_title(uuid, text) to authenticated;
grant execute on function public.set_coach_secretary(uuid, boolean) to authenticated;
