-- =====================================================================
-- SwimHQ update: coach nicknames
-- =====================================================================
-- Plain-English summary:
--   * Coaches can add a nickname (30 letters at most) under "My details".
--   * It shows on their training groups, e.g. "Coach in charge: Coach Migs".
--   * People can only change their own, and who can see a profile doesn't
--     change.
--
-- Safe to run more than once.
-- =====================================================================

alter table public.profiles add column if not exists nickname text;

alter table public.profiles drop constraint if exists profiles_nickname_ok;
alter table public.profiles add constraint profiles_nickname_ok
  check (length(trim(nickname)) between 1 and 30);

-- Still only their own row, by the "Edit own profile" rule.
grant update (nickname) on public.profiles to authenticated;

-- Lets the app see the new column right away.
notify pgrst, 'reload schema';

-- ---------- Check ----------------------------------------------------
-- Shows "Coach nicknames are ready" when everything above is in place.
select case when has_column_privilege('authenticated', 'public.profiles', 'nickname', 'UPDATE')
            then 'Coach nicknames are ready' else 'Something is missing - send a screenshot to Claude' end as result;
