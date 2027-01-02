-- =====================================================================
-- SwimHQ update: the head coach can set coaches' nicknames
-- =====================================================================
-- Plain-English summary:
--   * In Club Management the head coach can give any coach in their club
--     a nickname (30 letters at most), or take it away.
--   * It is the same nickname coaches can set for themselves under
--     "My details": the last change counts. It shows on their training
--     groups, e.g. "Coach in charge: Coach Migs".
--   * Only the head coach can do this, checked on the server.
--
-- Safe to run more than once. Run this once in the Supabase SQL Editor.
-- =====================================================================

-- An empty p_nickname takes the nickname away.
create or replace function public.set_coach_nickname(p_member_id uuid, p_nickname text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_member public.club_members;
  v_nickname text := nullif(trim(regexp_replace(coalesce(p_nickname, ''), '\s+', ' ', 'g')), '');
begin
  perform public.require_signed_in();
  select * into v_member from public.club_members where id = p_member_id;
  if v_member.id is null or not public.is_head_coach(v_member.club_id) then
    raise exception 'Only the head coach can change coach nicknames.' using errcode = '42501';
  end if;
  if v_member.role not in ('head_coach', 'assistant_coach') then
    raise exception 'Only coaches can get a nickname here.';
  end if;
  if length(v_nickname) > 30 then
    raise exception 'A nickname can have 30 letters at most.';
  end if;
  update public.profiles set nickname = v_nickname where id = v_member.user_id;
  perform public.write_audit(v_member.club_id, 'coach_nickname_changed',
    jsonb_build_object('coach', v_member.user_id, 'nickname', v_nickname));
end;
$$;

revoke execute on function public.set_coach_nickname(uuid, text) from public, anon;
grant execute on function public.set_coach_nickname(uuid, text) to authenticated;

-- Lets the app use the new function right away.
notify pgrst, 'reload schema';

-- ---------- Check ----------------------------------------------------
-- Shows "The head coach can set nicknames" when everything is in place.
select case when has_function_privilege('authenticated', 'public.set_coach_nickname(uuid, text)', 'EXECUTE')
            then 'The head coach can set nicknames' else 'Something is missing - send a screenshot to Claude' end as result;
