-- SwimHQ update: swimmers and parents no longer see group move history.
--
-- Miguel decided the history of moves (up / down a group) is for coaches
-- only. Families could read it through the family_group_history view;
-- this takes that access away. Coaches still see every move on the
-- swimmer page and the group's History tab (group_moves table, coaches
-- only). The swimmer's current group still shows on their home page.
--
-- Safe to run more than once.

revoke select on public.family_group_history from authenticated;
revoke all on public.family_group_history from anon;
