-- Deleting accounts and unlinking logins (2026-12-05).
--
-- 1. delete_my_account(): anyone can delete their own login. Google Play
--    requires this. Their login, name, email, phone, birthday, alerts and
--    links are removed. Swimmer records (times, attendance) belong to the
--    club and stay, without the login. To remove those too, the club's
--    head coach deletes the swimmer.
--    Not allowed for a head coach (make someone else head coach first),
--    the only admin of a school, or the app owner (superadmin).
--
-- 2. unlink_swimmer_login(swimmer): a coach removes the login from a
--    swimmer record (for example the wrong person used the link). The
--    record and its history stay. The login leaves the club.
--
-- 3. unlink_parent(swimmer, parent): a coach removes a parent from a
--    swimmer. The parent also leaves the club unless they have another
--    child there. (Before, the link went but the parent stayed a member.)
--
-- 4. delete_linked_login(swimmer, user): the head coach deletes the whole
--    login of a swimmer or parent linked to that swimmer, but only when the
--    login belongs to their club alone. The app owner (superadmin) can do
--    it even when the login is in other clubs too. Coaches' logins can't be
--    deleted this way.
--
-- Safe to run more than once.

-- ---------- The shared delete (not callable from the app) ------------

create or replace function public.delete_login(p_user uuid, p_by text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_school text;
  v_club text;
begin
  if p_user is null or not exists (select 1 from auth.users where id = p_user) then
    raise exception 'That account doesn''t exist any more.';
  end if;
  if exists (select 1 from public.superadmins where user_id = p_user) then
    raise exception 'The app owner''s account can''t be deleted here.' using errcode = '42501';
  end if;
  select c.name into v_club
    from public.club_members m join public.clubs c on c.id = m.club_id
   where m.user_id = p_user and m.role = 'head_coach'
   limit 1;
  if v_club is not null then
    raise exception 'This account is the head coach of %. Make someone else head coach first.', v_club;
  end if;
  select s.name into v_school
    from public.school_admins a join public.schools s on s.id = a.school_id
   where a.user_id = p_user
     and not exists (select 1 from public.school_admins o
                      where o.school_id = a.school_id and o.user_id <> p_user)
   limit 1;
  if v_school is not null then
    raise exception 'This account is the only admin of %. Add another admin first.', v_school;
  end if;

  -- A short note in each club's log, without personal details.
  insert into public.audit_log (club_id, actor_id, action, details)
  select distinct m.club_id, auth.uid(), 'account_deleted',
         jsonb_build_object('by', p_by,
           'roles', (select jsonb_agg(distinct m2.role) from public.club_members m2
                      where m2.user_id = p_user and m2.club_id = m.club_id))
    from public.club_members m where m.user_id = p_user;

  -- Name copies kept next to times a parent entered.
  update public.unofficial_times set entered_by_name = 'Deleted account'
   where entered_by = p_user;

  -- The login itself. Profile, memberships, parent links, alerts, push
  -- sign-ups and requests go with it; swimmer records lose the login.
  delete from auth.users where id = p_user;
end;
$$;
revoke execute on function public.delete_login(uuid, text) from public, anon, authenticated;

-- ---------- 1. Delete my own account ---------------------------------

create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.delete_login(public.require_signed_in(), 'self');
end;
$$;
revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- ---------- 2. Unlink a swimmer's own login --------------------------

create or replace function public.unlink_swimmer_login(p_swimmer_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id for update;
  if v_swimmer.id is null or not public.is_coach(v_swimmer.club_id) then
    raise exception 'Only coaches of this swimmer''s club can unlink their login.' using errcode = '42501';
  end if;
  if v_swimmer.user_id is null then
    return;
  end if;

  update public.swimmers set user_id = null where id = p_swimmer_id;
  delete from public.club_members m
   where m.club_id = v_swimmer.club_id and m.user_id = v_swimmer.user_id and m.role = 'swimmer'
     and not exists (select 1 from public.swimmers s
                      where s.club_id = m.club_id and s.user_id = m.user_id);

  perform public.write_audit(v_swimmer.club_id, 'swimmer_login_unlinked',
    jsonb_build_object('swimmer_id', p_swimmer_id));
end;
$$;
revoke execute on function public.unlink_swimmer_login(uuid) from public, anon;
grant execute on function public.unlink_swimmer_login(uuid) to authenticated;

-- ---------- 3. Unlink a parent ---------------------------------------

create or replace function public.unlink_parent(p_swimmer_id uuid, p_parent_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id;
  if v_club is null or not public.is_coach(v_club) then
    raise exception 'Only coaches of this swimmer''s club can unlink parents.' using errcode = '42501';
  end if;

  delete from public.parent_links
   where swimmer_id = p_swimmer_id and parent_user_id = p_parent_user_id;
  delete from public.club_members m
   where m.club_id = v_club and m.user_id = p_parent_user_id and m.role = 'parent'
     and not exists (select 1 from public.parent_links l
                      where l.club_id = m.club_id and l.parent_user_id = m.user_id);

  perform public.write_audit(v_club, 'parent_unlinked',
    jsonb_build_object('swimmer_id', p_swimmer_id));
end;
$$;
revoke execute on function public.unlink_parent(uuid, uuid) from public, anon;
grant execute on function public.unlink_parent(uuid, uuid) to authenticated;

-- ---------- 4. Delete a linked login ---------------------------------

create or replace function public.delete_linked_login(p_swimmer_id uuid, p_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_admin boolean := public.is_superadmin();
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id;
  if v_club is null or not (public.is_head_coach(v_club) or v_admin) then
    raise exception 'Only the head coach of this swimmer''s club can delete linked logins.' using errcode = '42501';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'To delete your own account, use My details.';
  end if;
  if not exists (select 1 from public.swimmers where id = p_swimmer_id and user_id = p_user_id)
     and not exists (select 1 from public.parent_links
                      where swimmer_id = p_swimmer_id and parent_user_id = p_user_id) then
    raise exception 'That login isn''t linked to this swimmer.';
  end if;
  if exists (select 1 from public.club_members
              where user_id = p_user_id and role in ('head_coach', 'assistant_coach')) then
    raise exception 'This login is a coach. Coaches delete their own account in My details.';
  end if;
  if not v_admin and exists (select 1 from public.club_members
                              where user_id = p_user_id and club_id <> v_club) then
    raise exception 'This login is also used in another club, so it can''t be deleted here. Unlink it instead.';
  end if;

  perform public.delete_login(p_user_id, case when v_admin then 'superadmin' else 'head_coach' end);
end;
$$;
revoke execute on function public.delete_linked_login(uuid, uuid) from public, anon;
grant execute on function public.delete_linked_login(uuid, uuid) to authenticated;
