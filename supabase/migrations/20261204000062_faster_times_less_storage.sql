-- =====================================================================
-- Plain-English summary:
--   1. Faster times. The privacy rule on swim times used to check every
--      single time one by one ("can I see this swimmer?"). With a few
--      thousand times per club that took over a second. Now it works out
--      once which clubs and children you can see, then filters. Who can
--      see what does NOT change: coaches and swimmers of a club see its
--      times, parents see their own children's, school admins see their
--      school's clubs, the superadmin sees everything.
--   2. Team Rankings. A new function, club_best_times, sends the app only
--      each current swimmer's best time per event, instead of every time
--      ever swum (Supabase only sends 1000 rows at once, so the card was
--      missing times).
--   3. Less storage. The attendance history used to save a copy of every
--      first mark, which doubled the space attendance takes. Now it only
--      saves a mark when it gets changed or removed (and then also saves
--      what it was before, so nothing is lost). The old copies of marks
--      that were never changed are removed: the attendance itself still
--      shows who marked it and when.
--
-- Safe to run more than once.
-- =====================================================================

-- ----- 1. Faster privacy rule on swim times -----

-- The clubs whose times you can see as a coach or swimmer there (or as an
-- admin of the club's school). Same rules as has_club_role().
create or replace function public.my_team_club_ids()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select m.club_id from public.club_members m
   where m.user_id = auth.uid()
     and m.role in ('head_coach', 'assistant_coach', 'swimmer')
     and public.membership_is_current(m.club_id, m.user_id, m.role)
  union
  select c.id from public.clubs c
   where c.school_id is not null and public.is_school_admin_of_club(c.id)
$$;

-- Your own swimmer profiles and your children. Same as is_self_or_parent_of().
create or replace function public.my_family_swimmer_ids()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select s.id from public.swimmers s where s.user_id = auth.uid()
  union
  select l.swimmer_id from public.parent_links l where l.parent_user_id = auth.uid()
$$;

revoke all on function public.my_team_club_ids() from public, anon;
revoke all on function public.my_family_swimmer_ids() from public, anon;
grant execute on function public.my_team_club_ids() to authenticated;
grant execute on function public.my_family_swimmer_ids() to authenticated;

-- A time's club is always its swimmer's club (the table enforces it), so
-- "coach or swimmer of the time's club" is the same as can_see_swimmer().
-- The (select ...) wrappers make Postgres work each list out once.
drop policy if exists "See times of swimmers you can see" on public.swim_results;
create policy "See times of swimmers you can see" on public.swim_results
  for select to authenticated using (
    club_id in (select public.my_team_club_ids())
    or swimmer_id in (select public.my_family_swimmer_ids())
    or (select public.is_superadmin())
  );

-- ----- 2. Team Rankings: each current swimmer's best per event -----

-- Runs with your own permissions, so the privacy rule above still applies.
-- When a swimmer swam the same best time twice, the earliest one counts.
create or replace function public.club_best_times(p_club_id uuid)
returns setof public.swim_results
language sql stable security invoker set search_path = '' as $$
  select distinct on (r.swimmer_id, r.course, r.stroke, r.distance) r.*
    from public.swim_results r
    join public.swimmers s on s.id = r.swimmer_id
   where r.club_id = p_club_id
     and s.status = 'active'
   order by r.swimmer_id, r.course, r.stroke, r.distance, r.time_cs, r.swim_date, r.id
$$;

revoke all on function public.club_best_times(uuid) from public, anon;
grant execute on function public.club_best_times(uuid) to authenticated;

-- ----- 3. Attendance history only keeps changes -----

create or replace function public.log_attendance_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- A first mark isn't copied: the attendance row itself says who marked
  -- it and when.
  if tg_op = 'INSERT' then
    return null;
  end if;

  if tg_op = 'UPDATE'
     and new.status is not distinct from old.status
     and new.excuse_reason is not distinct from old.excuse_reason then
    return null;
  end if;

  -- Skip when the whole club is being removed.
  if tg_op = 'DELETE' and not exists (select 1 from public.clubs where id = old.club_id) then
    return null;
  end if;

  -- The first time a mark changes, save the original mark first (who
  -- marked it and when), so the history stays complete.
  if not exists (select 1 from public.attendance_changes c
                  where c.session_id = old.session_id and c.swimmer_id = old.swimmer_id) then
    insert into public.attendance_changes
      (club_id, session_id, swimmer_id, new_status, new_reason, changed_by, changed_at)
    values (old.club_id, old.session_id, old.swimmer_id, old.status, old.excuse_reason,
            old.marked_by, coalesce(old.marked_at, now()));
  end if;

  if tg_op = 'UPDATE' then
    insert into public.attendance_changes
      (club_id, session_id, swimmer_id, old_status, old_reason, new_status, new_reason, changed_by)
    values (new.club_id, new.session_id, new.swimmer_id, old.status, old.excuse_reason,
            new.status, new.excuse_reason, auth.uid());
  else
    insert into public.attendance_changes
      (club_id, session_id, swimmer_id, old_status, old_reason, changed_by)
    values (old.club_id, old.session_id, old.swimmer_id, old.status, old.excuse_reason, auth.uid());
  end if;
  return null;
end;
$$;

-- Remove the saved copies of first marks that were never changed: the
-- only history row for that swimmer and session, and the attendance
-- still has exactly that mark.
delete from public.attendance_changes c
 where c.old_status is null and c.old_reason is null and c.new_status is not null
   and exists (select 1 from public.attendance a
                where a.session_id = c.session_id and a.swimmer_id = c.swimmer_id
                  and a.status = c.new_status
                  and a.excuse_reason is not distinct from c.new_reason)
   and not exists (select 1 from public.attendance_changes o
                    where o.session_id = c.session_id and o.swimmer_id = c.swimmer_id
                      and o.id <> c.id);
