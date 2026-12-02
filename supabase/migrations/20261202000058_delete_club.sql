-- Lets the app owner (superadmin) delete a club for good.
--
-- Only the superadmin can do this. Not head coaches, not school admins.
-- The app asks for the club's name to be typed, and the database checks
-- it again, so a wrong tap can't delete a club.
--
-- Deleting a club removes everything that belongs to it: swimmers,
-- groups, training schedules and sessions, attendance, meets and events,
-- times and relays, uploaded results, invite codes, alerts and the club's
-- own change log.
--
-- It does NOT delete anyone's login. Coaches, swimmers and parents keep
-- their accounts and stay in any other club they belong to. Someone whose
-- only club this was sees "You are not in a club yet" and can join another
-- club with a code.
--
-- A swimmer who is also in another club of the same school keeps their
-- record and times in that other club; only this club's record goes.
-- Times that were copied to another club when a swimmer moved clubs stay
-- in that other club.
--
-- A short note (club name, who deleted it, how much was removed) is kept
-- in the audit log, and in the school's log if the club was in a school.
-- Nightly backups are the only way to bring the data back.

-- How much would go. The app shows this before asking for the name.
create or replace function public.club_delete_preview(p_club_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_club public.clubs;
  v_result jsonb;
begin
  perform public.require_signed_in();
  if not public.is_superadmin() then
    raise exception 'Only the app owner can delete clubs.' using errcode = '42501';
  end if;
  select * into v_club from public.clubs where id = p_club_id;
  if v_club.id is null then
    raise exception 'Club not found.';
  end if;

  select jsonb_build_object(
    'name', v_club.name,
    'status', v_club.status,
    'school', (select s.name from public.schools s where s.id = v_club.school_id),
    'swimmers', (select count(*) from public.swimmers where club_id = p_club_id),
    'groups', (select count(*) from public.groups where club_id = p_club_id),
    'coaches', (select count(*) from public.club_members
                 where club_id = p_club_id and role in ('head_coach', 'assistant_coach')),
    'parents', (select count(*) from public.club_members
                 where club_id = p_club_id and role = 'parent'),
    'attendance', (select count(*) from public.attendance where club_id = p_club_id),
    'times', (select count(*) from public.swim_results where club_id = p_club_id),
    'relays', (select count(*) from public.relay_results where club_id = p_club_id),
    'events', (select count(*) from public.events where club_id = p_club_id),
    'invite_codes', (select count(*) from public.invite_codes where club_id = p_club_id),
    -- Logins whose only club is this one. They are kept, but end up in
    -- no club at all.
    'left_without_club', (
      select count(distinct m.user_id) from public.club_members m
       where m.club_id = p_club_id
         and not exists (select 1 from public.club_members o
                          where o.user_id = m.user_id and o.club_id <> p_club_id)
         and not exists (select 1 from public.school_admins a where a.user_id = m.user_id)),
    -- Deleting your own club is allowed, but the app warns about it.
    'you_are_member', exists (select 1 from public.club_members
                               where club_id = p_club_id and user_id = auth.uid())
  ) into v_result;
  return v_result;
end;
$$;
revoke execute on function public.club_delete_preview(uuid) from public, anon;
grant execute on function public.club_delete_preview(uuid) to authenticated;

-- Deletes the club. p_confirm_name must be the club's name (capitals and
-- extra spaces don't matter).
create or replace function public.delete_club(p_club_id uuid, p_confirm_name text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club public.clubs;
  v_summary jsonb;
  v_norm text;
begin
  perform public.require_signed_in();
  if not public.is_superadmin() then
    raise exception 'Only the app owner can delete clubs.' using errcode = '42501';
  end if;
  select * into v_club from public.clubs where id = p_club_id for update;
  if v_club.id is null then
    raise exception 'Club not found.';
  end if;

  v_norm := lower(regexp_replace(trim(coalesce(p_confirm_name, '')), '\s+', ' ', 'g'));
  if v_norm <> lower(regexp_replace(trim(v_club.name), '\s+', ' ', 'g')) then
    raise exception 'The name you typed doesn''t match the club''s name, so nothing was deleted.'
      using errcode = '22023';
  end if;

  v_summary := public.club_delete_preview(p_club_id)
    - 'you_are_member' - 'status'
    || jsonb_build_object('club_id', p_club_id, 'country', v_club.country,
                          'created_at', v_club.created_at);

  -- Attendance first: sessions that have attendance refuse to be removed
  -- on their own (that protects coaches from losing marks by mistake).
  delete from public.attendance where club_id = p_club_id;
  -- Group history and swimmers point at groups, so they go before the
  -- groups do.
  delete from public.group_moves where club_id = p_club_id;
  delete from public.swimmers where club_id = p_club_id;

  -- Everything else belongs to the club and goes with it.
  delete from public.clubs where id = p_club_id;

  -- Kept outside the club, so it survives the delete.
  insert into public.audit_log (club_id, actor_id, action, details)
  values (null, auth.uid(), 'club_deleted', v_summary);
  if v_club.school_id is not null then
    insert into public.school_audit_log (school_id, actor_id, action, details)
    values (v_club.school_id, auth.uid(), 'club_deleted',
            jsonb_build_object('name', v_club.name, 'club_id', p_club_id));
  end if;
end;
$$;
revoke execute on function public.delete_club(uuid, text) from public, anon;
grant execute on function public.delete_club(uuid, text) to authenticated;

-- The superadmin can read the deleted-clubs notes (they belong to no club).
drop policy if exists "Superadmin reads club deletions" on public.audit_log;
create policy "Superadmin reads club deletions" on public.audit_log
  for select to authenticated
  using (club_id is null and action = 'club_deleted' and public.is_superadmin());
