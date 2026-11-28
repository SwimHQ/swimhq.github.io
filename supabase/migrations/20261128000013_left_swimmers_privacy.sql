-- Swimmers who left the club can't see the club any more, but can still
-- see their own times and personal bests.
--
-- Before this, "Mark as left" kept the swimmer's club membership, so their
-- login could still see teammates, schedules and events. Now:
--   * a swimmer login only counts as a member of the club while their
--     swimmer record there is active;
--   * a parent login only counts as a member while they are linked to a
--     swimmer there (links end when the child leaves);
--   * a former swimmer can still read the club's name, so the club still
--     shows on their home screen and opens their own times.
-- Their own record and times stay visible through the existing "own
-- swimmer" rules, which don't depend on membership.

-- Does this membership still count? Coaches always do. A swimmer only
-- while their swimmer record in the club is active; a parent only while
-- linked to a swimmer in the club.
create function public.membership_is_current(p_club_id uuid, p_user_id uuid, p_role public.club_role)
returns boolean language sql stable security definer set search_path = public as $$
  select case p_role
    when 'swimmer' then exists (
      select 1 from public.swimmers s
      where s.club_id = p_club_id and s.user_id = p_user_id and s.status = 'active')
    when 'parent' then exists (
      select 1 from public.parent_links l
      where l.club_id = p_club_id and l.parent_user_id = p_user_id)
    else true
  end
$$;
revoke execute on function public.membership_is_current(uuid, uuid, public.club_role) from public, anon, authenticated;

create or replace function public.has_club_role(p_club_id uuid, p_roles public.club_role[])
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.club_members m
    where m.club_id = p_club_id and m.user_id = auth.uid() and m.role = any (p_roles)
      and public.membership_is_current(m.club_id, m.user_id, m.role)
  )
$$;

create or replace function public.is_club_member(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.club_members m
    where m.club_id = p_club_id and m.user_id = auth.uid()
      and public.membership_is_current(m.club_id, m.user_id, m.role)
  )
$$;

-- A former swimmer still sees the club's name.
create policy "Former swimmers see their club's name" on public.clubs
  for select to authenticated using (
    exists (select 1 from public.swimmers s where s.club_id = clubs.id and s.user_id = auth.uid())
  );
