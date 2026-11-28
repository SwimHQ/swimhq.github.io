-- Only the head coach chooses the coaches in charge of each group
-- (Miguel, 2026-11-28). Before, assistants with the "create groups"
-- switch could too.

drop policy "Group managers assign coaches" on public.group_coaches;
create policy "Head coach assigns coaches" on public.group_coaches
  for insert to authenticated with check (
    public.is_head_coach(club_id) and public.is_coach_in_club(club_id, user_id)
  );

drop policy "Group managers unassign coaches" on public.group_coaches;
create policy "Head coach unassigns coaches" on public.group_coaches
  for delete to authenticated using (public.is_head_coach(club_id));
