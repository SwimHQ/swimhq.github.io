-- Children's logins (2026-12-06), audit fix 3.
--
-- Swimmers younger than 13 can only get their own login through a parent
-- or guardian, never straight from a coach or a request:
--   * A coach can't make a swimmer login link for an under-13 swimmer.
--     The parent links first (parent link or "find my child's club"),
--     then makes the child's login link from their own account.
--   * A linked parent can now make a login link for their own child.
--   * Old coach-made swimmer links for under-13s stop working.
--   * "Find my child's club" requests as the swimmer are refused for
--     under-13s (parents can still ask).
-- Logins that already exist are not touched.
--
-- The age (13) is in own_login_age(): change the number there to change
-- the rule. Age counts from today's date in Manila.
--
-- Safe to run more than once.

create or replace function public.own_login_age()
returns integer language sql immutable as $$ select 13 $$;

-- True when the swimmer is younger than own_login_age() today.
create or replace function public.needs_parent_for_login(p_swimmer_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(
    (select s.birth_date > ((now() at time zone 'Asia/Manila')::date - make_interval(years => public.own_login_age()))::date
       from public.swimmers s where s.id = p_swimmer_id),
    false)
$$;

-- ---------- Invite codes: parents can make their child's login -------

create or replace function public.create_invite_code(p_club_id uuid, p_role invite_role, p_swimmer_id uuid default null)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_code text;
  v_status public.club_status;
  v_parent boolean := false;
begin
  perform public.require_signed_in();
  select status into v_status from public.clubs where id = p_club_id;

  if p_role = 'assistant_coach' then
    if not public.is_head_coach(p_club_id) then
      raise exception 'Only the head coach can invite coaches.' using errcode = '42501';
    end if;
    if p_swimmer_id is not null then
      raise exception 'A coach invite is not tied to a swimmer.';
    end if;
  else
    -- A parent may make a login link for their own child, nothing else.
    v_parent := p_role = 'swimmer' and not public.is_coach(p_club_id)
                and public.is_parent_of(p_swimmer_id);
    if not public.is_coach(p_club_id) and not v_parent then
      raise exception 'Only coaches can create invite codes.' using errcode = '42501';
    end if;
    if v_status <> 'approved' then
      raise exception 'Your club is waiting for approval. You can invite swimmers and parents once it is approved.';
    end if;
    if not exists (select 1 from public.swimmers
                   where id = p_swimmer_id and club_id = p_club_id and status = 'active') then
      raise exception 'Choose an active swimmer from your club.';
    end if;
    if p_role = 'swimmer' then
      if exists (select 1 from public.swimmers where id = p_swimmer_id and user_id is not null) then
        raise exception 'This swimmer already has a login.';
      end if;
      if not v_parent and public.needs_parent_for_login(p_swimmer_id)
         and not public.is_parent_of(p_swimmer_id) then
        raise exception 'This swimmer is under %, so a parent makes their login. Share a parent link; the parent can then make it from their account.', public.own_login_age();
      end if;
    end if;
  end if;

  if v_status = 'suspended' then
    raise exception 'This club is suspended.';
  end if;

  loop
    v_code := public.generate_code();
    exit when not exists (select 1 from public.invite_codes where code = v_code);
  end loop;

  insert into public.invite_codes (club_id, role, swimmer_id, code, created_by)
  values (p_club_id, p_role, p_swimmer_id, v_code, auth.uid());
  return v_code;
end;
$$;

-- ---------- Using a code ----------------------------------------------

CREATE OR REPLACE FUNCTION public.redeem_invite_code(p_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := public.require_signed_in();
  v_inv public.invite_codes;
  v_clean text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  if length(v_clean) <> 8 then
    raise exception 'That code doesn''t look right. Codes have 8 letters and numbers.';
  end if;
  v_clean := substr(v_clean, 1, 4) || '-' || substr(v_clean, 5, 4);

  select * into v_inv from public.invite_codes where code = v_clean for update;
  if v_inv.id is null or v_inv.used_at is not null or v_inv.expires_at < now() then
    raise exception 'This code is not valid or has expired. Ask your coach for a new one.';
  end if;
  if (select status from public.clubs where id = v_inv.club_id) = 'suspended' then
    raise exception 'This club is suspended.';
  end if;

  if v_inv.role = 'assistant_coach' then
    if exists (select 1 from public.club_members
               where club_id = v_inv.club_id and user_id = v_user and role in ('head_coach', 'assistant_coach')) then
      raise exception 'You are already a coach in this club.';
    end if;
    insert into public.club_members (club_id, user_id, role)
    values (v_inv.club_id, v_user, 'assistant_coach');

  elsif v_inv.role = 'swimmer' then
    if exists (select 1 from public.swimmers where id = v_inv.swimmer_id and user_id is not null) then
      raise exception 'This swimmer already has a login.';
    end if;
    -- Under-13s: only a code their parent made counts (see the top).
    if public.needs_parent_for_login(v_inv.swimmer_id)
       and not exists (select 1 from public.parent_links
                        where swimmer_id = v_inv.swimmer_id and parent_user_id = v_inv.created_by) then
      raise exception 'Swimmers under % get their login from a parent. Ask your parent to make it in SwimHQ.', public.own_login_age();
    end if;
    update public.swimmers set user_id = v_user where id = v_inv.swimmer_id;
    insert into public.club_members (club_id, user_id, role)
    values (v_inv.club_id, v_user, 'swimmer')
    on conflict (club_id, user_id, role) do nothing;

  else -- parent
    if exists (select 1 from public.swimmers where id = v_inv.swimmer_id and user_id = v_user) then
      raise exception 'You can''t link to yourself as a parent.';
    end if;
    insert into public.parent_links (club_id, swimmer_id, parent_user_id)
    values (v_inv.club_id, v_inv.swimmer_id, v_user)
    on conflict (swimmer_id, parent_user_id) do nothing;
    insert into public.club_members (club_id, user_id, role)
    values (v_inv.club_id, v_user, 'parent')
    on conflict (club_id, user_id, role) do nothing;
  end if;

  update public.invite_codes set used_at = now(), used_by = v_user where id = v_inv.id;
  return v_inv.club_id;
end;
$function$;

-- ---------- "Find my child's club" requests --------------------------

CREATE OR REPLACE FUNCTION public.request_link(p_swimmer_id uuid, p_birth_date date, p_role text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := public.require_signed_in();
  v_swimmer public.swimmers;
  v_club public.clubs;
  v_id uuid;
  v_asker text;
  v_left integer;
begin
  if p_role is null or p_role not in ('parent', 'swimmer') then
    raise exception 'Choose whether you are the parent or the swimmer.';
  end if;
  if public.link_tries_left(v_user) = 0 then
    raise exception 'Too many wrong birthdays. Try again tomorrow, or ask your coach for an invite link.';
  end if;

  select * into v_swimmer from public.swimmers where id = p_swimmer_id;
  select * into v_club from public.clubs where id = v_swimmer.club_id;
  if v_swimmer.id is null or v_swimmer.status <> 'active' or v_club.status is distinct from 'approved' then
    raise exception 'That swimmer can''t be picked. Ask your coach for an invite link.';
  end if;

  if p_birth_date is null or p_birth_date <> v_swimmer.birth_date then
    insert into public.link_attempts (user_id) values (v_user);
    v_left := public.link_tries_left(v_user);
    return jsonb_build_object('status', 'wrong_birthday', 'tries_left', v_left);
  end if;

  if p_role = 'swimmer' and public.needs_parent_for_login(v_swimmer.id) then
    raise exception 'Swimmers under % get their login from a parent. Ask your parent to make it in SwimHQ.', public.own_login_age();
  end if;

  if p_role = 'swimmer' then
    if v_swimmer.user_id = v_user then
      raise exception 'You are already linked to this swimmer.';
    end if;
    if v_swimmer.user_id is not null then
      raise exception 'This swimmer already has a login. Ask your coach if that''s a mistake.';
    end if;
    if exists (select 1 from public.swimmers where club_id = v_club.id and user_id = v_user) then
      raise exception 'Your account is already a swimmer in this club.';
    end if;
  else
    if v_swimmer.user_id = v_user then
      raise exception 'You can''t link to yourself as a parent.';
    end if;
    if exists (select 1 from public.parent_links where swimmer_id = v_swimmer.id and parent_user_id = v_user) then
      raise exception 'You are already linked to this swimmer.';
    end if;
  end if;

  if exists (select 1 from public.link_requests
              where swimmer_id = v_swimmer.id and user_id = v_user and status = 'pending') then
    return jsonb_build_object('status', 'already_sent');
  end if;
  if (select count(*) from public.link_requests where user_id = v_user and status = 'pending') >= 5 then
    raise exception 'You have 5 requests waiting. Wait for a coach to answer them first.';
  end if;

  insert into public.link_requests (club_id, swimmer_id, user_id, role)
  values (v_club.id, v_swimmer.id, v_user, p_role)
  returning id into v_id;

  select coalesce(nullif(trim(full_name), ''), email, 'Someone') into v_asker
    from public.profiles where id = v_user;
  insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
  select m.user_id, v_club.id, 'link_request', v_swimmer.id,
         'Link request',
         coalesce(v_asker, 'Someone') || ' asks to be linked as '
           || case when p_role = 'parent' then 'a parent of ' else '' end
           || v_swimmer.first_name || ' ' || v_swimmer.last_name
           || '. Approve or decline it on your home screen.',
         jsonb_build_object('request_id', v_id),
         'link_request:' || v_id
    from public.club_members m
   where m.club_id = v_club.id and m.role in ('head_coach', 'assistant_coach')
     and m.user_id <> v_user;

  return jsonb_build_object('status', 'sent');
end;
$function$;

CREATE OR REPLACE FUNCTION public.answer_link_request(p_request_id uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := public.require_signed_in();
  v_req public.link_requests;
  v_swimmer public.swimmers;
  v_club public.clubs;
begin
  select * into v_req from public.link_requests where id = p_request_id for update;
  if v_req.id is null or not public.is_coach(v_req.club_id) then
    raise exception 'Only a coach of this club can answer this request.' using errcode = '42501';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'This request was already answered.';
  end if;
  select * into v_club from public.clubs where id = v_req.club_id;
  select * into v_swimmer from public.swimmers where id = v_req.swimmer_id for update;

  if coalesce(p_approve, false) then
    if v_club.status <> 'approved' then
      raise exception 'Your club must be approved before families can join.';
    end if;
    if v_swimmer.status <> 'active' then
      raise exception 'This swimmer is no longer active in your club.';
    end if;
    if v_req.role = 'swimmer' and public.needs_parent_for_login(v_swimmer.id) then
      raise exception 'This swimmer is under %, so their login must come from a parent. Decline this and ask a parent to make it.', public.own_login_age();
    end if;
    if v_req.role = 'swimmer' then
      if v_swimmer.user_id is not null then
        raise exception 'This swimmer already has a login.';
      end if;
      if exists (select 1 from public.swimmers where club_id = v_club.id and user_id = v_req.user_id) then
        raise exception 'This account is already another swimmer in your club.';
      end if;
      update public.swimmers set user_id = v_req.user_id where id = v_swimmer.id;
      insert into public.club_members (club_id, user_id, role)
      values (v_club.id, v_req.user_id, 'swimmer')
      on conflict (club_id, user_id, role) do nothing;
    else
      insert into public.parent_links (club_id, swimmer_id, parent_user_id)
      values (v_club.id, v_swimmer.id, v_req.user_id)
      on conflict (swimmer_id, parent_user_id) do nothing;
      insert into public.club_members (club_id, user_id, role)
      values (v_club.id, v_req.user_id, 'parent')
      on conflict (club_id, user_id, role) do nothing;
    end if;
  end if;

  update public.link_requests
     set status = case when coalesce(p_approve, false) then 'approved' else 'declined' end,
         decided_at = now(), decided_by = v_user
   where id = v_req.id;

  perform public.write_audit(v_club.id,
    case when coalesce(p_approve, false) then 'link_request_approved' else 'link_request_declined' end,
    jsonb_build_object('request_id', v_req.id, 'swimmer_id', v_swimmer.id,
                       'user_id', v_req.user_id, 'role', v_req.role));

  -- The coaches' "please answer" alerts are no longer needed.
  delete from public.notifications where group_key = 'link_request:' || v_req.id;

  insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
  values (v_req.user_id, v_club.id, 'link_answer',
          case when coalesce(p_approve, false) then 'Request approved' else 'Request declined' end,
          case when coalesce(p_approve, false)
               then v_club.name || ' linked you to ' || v_swimmer.first_name || ' ' || v_swimmer.last_name || '.'
               else v_club.name || ' declined your request. Ask your coach for an invite link if this is a mistake.'
          end,
          jsonb_build_object('request_id', v_req.id),
          'link_answer:' || v_req.id);
end;
$function$;

-- ---------- Who can run what -----------------------------------------

revoke execute on function public.own_login_age() from public, anon;
grant execute on function public.own_login_age() to authenticated, service_role;
revoke execute on function public.needs_parent_for_login(uuid) from public, anon;
grant execute on function public.needs_parent_for_login(uuid) to authenticated, service_role;
