-- Coaches in charge of each group.
--
-- Coaches could already be ticked for a group (Group page > menu > Assign
-- coaches), and swimmers and parents will now see them on their home page,
-- e.g. "Seniors - Coach Miguel and Coach Jhazee". This tightens two things
-- so that list is always right:
--   * only a head coach or assistant coach of the same club can be put in
--     charge of a group (before, any person could be added);
--   * when a coach leaves or is removed from the club, they come off every
--     group automatically.

-- Is this person a coach (head or assistant) in this club?
create function public.is_coach_in_club(p_club_id uuid, p_user_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.club_members
    where club_id = p_club_id and user_id = p_user_id
      and role in ('head_coach', 'assistant_coach')
  )
$$;
revoke execute on function public.is_coach_in_club(uuid, uuid) from public, anon;
grant execute on function public.is_coach_in_club(uuid, uuid) to authenticated;

drop policy "Group managers assign coaches" on public.group_coaches;
create policy "Group managers assign coaches" on public.group_coaches
  for insert to authenticated with check (
    public.can_manage_groups(club_id) and public.is_coach_in_club(club_id, user_id)
  );

-- Take a coach off their groups once they stop being a coach in the club.
create function public.drop_group_coach_on_leave()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.role in ('head_coach', 'assistant_coach')
     and not public.is_coach_in_club(old.club_id, old.user_id) then
    delete from public.group_coaches
    where club_id = old.club_id and user_id = old.user_id;
  end if;
  return null;
end;
$$;
revoke execute on function public.drop_group_coach_on_leave() from public, anon, authenticated;

create trigger club_members_drop_group_coach
  after delete or update of role on public.club_members
  for each row execute function public.drop_group_coach_on_leave();

-- Clean up anyone already listed who is no longer a coach in the club.
delete from public.group_coaches gc
where not public.is_coach_in_club(gc.club_id, gc.user_id);
