-- =====================================================================
-- SwimHQ update: faster privacy checks
-- =====================================================================
-- Plain-English summary:
--   The database checks who may see each record. For attendance, sessions,
--   swimmers and most other lists it asked "is this person allowed?" again
--   for every single row, which gets slow as clubs grow. Now it works out
--   once which clubs and children are yours, then picks those rows. (Swim
--   times have worked this way since faster_times_less_storage.sql.)
--
--   Who can see what does NOT change. Only the rules for reading are
--   touched; the rules for adding, editing and removing stay as they are.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- ----- 1. "Which clubs are mine?", worked out once per question -----

-- Clubs of the schools you are an admin of. Same as is_school_admin_of_club().
create or replace function public.my_school_club_ids()
returns setof uuid language sql stable security definer rows 10 set search_path = '' as $$
  select c.id
    from public.school_admins a
    join public.schools s on s.id = a.school_id and s.status <> 'suspended'
    join public.clubs c on c.school_id = s.id
   where a.user_id = auth.uid()
$$;

-- Clubs you coach (or are a school admin of). Same as is_coach().
create or replace function public.my_coach_club_ids()
returns setof uuid language sql stable security definer rows 10 set search_path = '' as $$
  select m.club_id from public.club_members m
   where m.user_id = auth.uid()
     and m.role in ('head_coach', 'assistant_coach')
     and public.membership_is_current(m.club_id, m.user_id, m.role)
  union
  select public.my_school_club_ids()
$$;

-- Clubs you belong to in any role. Same as is_club_member().
create or replace function public.my_member_club_ids()
returns setof uuid language sql stable security definer rows 10 set search_path = '' as $$
  select m.club_id from public.club_members m
   where m.user_id = auth.uid()
     and public.membership_is_current(m.club_id, m.user_id, m.role)
  union
  select public.my_school_club_ids()
$$;

revoke all on function public.my_school_club_ids() from public, anon;
revoke all on function public.my_coach_club_ids() from public, anon;
revoke all on function public.my_member_club_ids() from public, anon;
grant execute on function public.my_school_club_ids() to authenticated, service_role;
grant execute on function public.my_coach_club_ids() to authenticated, service_role;
grant execute on function public.my_member_club_ids() to authenticated, service_role;

-- ----- 2. The same rules, asked once instead of per row -----
-- The (select ...) wrappers are what make Postgres work each list out once.

-- Only the club's coaches (and the app owner).
alter policy "Coaches see attendance" on public.attendance using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see attendance changes" on public.attendance_changes using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see DQ swims" on public.dq_swims using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see meet swimmers" on public.event_swimmers using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see move history" on public.group_moves using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see links in their club" on public.parent_links using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see uploads" on public.result_imports using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see the change history" on public.swim_result_changes using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see who sessions are for" on public.weekly_session_swimmers using (
  club_id in (select public.my_coach_club_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches see remembered names" on public.swimmer_name_aliases using (
  club_id in (select public.my_coach_club_ids())
);
alter policy "Coaches see all members of their club" on public.club_members using (
  club_id in (select public.my_coach_club_ids())
);

-- Coaches, plus the swimmer and their parents.
alter policy "Coaches and the family see absence notices" on public.absence_notices using (
  club_id in (select public.my_coach_club_ids())
  or swimmer_id in (select public.my_family_swimmer_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches and the family see goals" on public.swim_goals using (
  club_id in (select public.my_coach_club_ids())
  or swimmer_id in (select public.my_family_swimmer_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches and the family see unofficial times" on public.unofficial_times using (
  club_id in (select public.my_coach_club_ids())
  or swimmer_id in (select public.my_family_swimmer_ids())
  or (select public.is_superadmin())
);

-- Everyone in the club (and the app owner).
alter policy "Members see sessions" on public.sessions using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Members see weekly schedules" on public.weekly_sessions using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Members see rest days" on public.rest_days using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Members see events" on public.events using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Members see event groups" on public.event_groups using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Club members see meet files" on public.event_files using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Members see their club's groups" on public.groups using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Members see group coaches" on public.group_coaches using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Club members see relays" on public.relay_results using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);
alter policy "Members see their clubs" on public.clubs using (
  id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
);

-- Swimmers: coaches and teammates, parents for their own children.
alter policy "Coaches and teammates see swimmers" on public.swimmers using (
  club_id in (select public.my_team_club_ids())
);
alter policy "Parents see their own children" on public.swimmers using (
  id in (select public.my_family_swimmer_ids())
);
alter policy "Superadmin sees all swimmers" on public.swimmers using (
  (select public.is_superadmin())
);
alter policy "Swimmers see their own parents" on public.parent_links using (
  swimmer_id in (select public.my_family_swimmer_ids())
);

-- The app owner's own rules.
alter policy "Superadmin sees all members" on public.club_members using (
  (select public.is_superadmin())
);
alter policy "Superadmin sees all profiles" on public.profiles using (
  (select public.is_superadmin())
);

-- A few with their own shape.
-- (A program swim's club is always its swimmer's club, so "coach or
-- teammate of the club" is the same as can_see_swimmer().)
alter policy "See program swims" on public.event_program_swims using (
  club_id in (select public.my_team_club_ids())
  or swimmer_id in (select public.my_family_swimmer_ids())
  or (select public.is_superadmin())
);
alter policy "Coaches and the asker see link requests" on public.link_requests using (
  user_id = (select auth.uid())
  or club_id in (select public.my_coach_club_ids())
);
alter policy "Members see who the coaches are" on public.club_members using (
  role in ('head_coach', 'assistant_coach')
  and club_id in (select public.my_member_club_ids())
);
alter policy "Club members see the club logo" on public.club_logos using (
  club_id in (select public.my_member_club_ids())
  or (select public.is_superadmin())
  or exists (select 1 from public.swimmers s
              where s.club_id = club_logos.club_id and s.user_id = (select auth.uid()))
);
alter policy "Club members see relay swimmers" on public.relay_legs using (
  exists (select 1 from public.relay_results r
           where r.id = relay_legs.relay_id
             and (r.club_id in (select public.my_member_club_ids())
                  or (select public.is_superadmin())))
);
alter policy "See profiles of people in the same club" on public.profiles using (
  exists (select 1 from public.club_members them
           where them.user_id = profiles.id
             and (them.club_id in (select public.my_coach_club_ids())
                  or (them.role in ('head_coach', 'assistant_coach')
                      and them.club_id in (select public.my_member_club_ids()))))
);
alter policy "School admins see people in their clubs" on public.profiles using (
  exists (select 1 from public.club_members m
           where m.user_id = profiles.id
             and m.club_id in (select public.my_school_club_ids()))
  or exists (select 1 from public.school_admins a
              where a.user_id = profiles.id and public.is_school_admin(a.school_id))
);

commit;

select 'Done: privacy checks are faster' as result;
