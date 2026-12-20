-- =====================================================================
-- SwimHQ update: QR code / join link sign-ups need no coach approval
-- =====================================================================
-- Plain-English summary:
--   * A parent or swimmer who joins with the club's QR code (join link)
--     is linked RIGHT AWAY when:
--       1. the birthday they type matches the swimmer's birthday, and
--       2. the swimmer's last name is part of the name on their account
--          (so "Ana Cruz" can claim "Juan Cruz", but "Ana Reyes" can't).
--   * If the birthday matches but the last names are different (say a
--     mum who kept her own surname), the request goes to the coaches'
--     "Families waiting for your approval" list, like before.
--   * "My child isn't on the list": the swimmer is added to the club
--     straight away (in "Unassigned", no group yet) when the last names
--     match. Otherwise a coach approves it, like before.
--   * Coaches who scan a coach QR code still need the head coach to
--     approve them, because coaches can see every swimmer.
--   * "Find my child's club" without a QR code still needs a coach.
--   * Coaches get a notification each time someone joins this way.
--   * At most 2 parents per swimmer, however they are linked (QR code,
--     invite code, "Find my child's club"). A coach can unlink a parent
--     on the swimmer's page to make room. Clubs that already have a
--     swimmer with 3+ parents keep them; only new links are stopped.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- At most 2 parents per swimmer -----------------------------

create or replace function public.max_parents_per_swimmer()
returns integer language sql immutable as $$ select 2 $$;

create or replace function public.parent_links_limit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- Lock the swimmer so two parents linking at the same moment can't
  -- both get in.
  perform 1 from public.swimmers where id = new.swimmer_id for update;
  if (select count(*) from public.parent_links
       where swimmer_id = new.swimmer_id and parent_user_id <> new.parent_user_id)
     >= public.max_parents_per_swimmer() then
    raise exception 'This swimmer already has % parents linked. A coach can unlink one on the swimmer''s page first.',
      public.max_parents_per_swimmer();
  end if;
  return new;
end;
$$;
drop trigger if exists parent_links_limit on public.parent_links;
create trigger parent_links_limit before insert on public.parent_links
  for each row execute function public.parent_links_limit();
revoke execute on function public.parent_links_limit() from public, anon, authenticated;

-- ---------- Helpers ---------------------------------------------------

-- A name in plain lower-case letters with single spaces: accents taken
-- off ("Peñaflor" -> "penaflor"), dashes and dots become spaces.
create or replace function public.plain_name(p_name text)
returns text language sql immutable set search_path = public as $$
  select trim(regexp_replace(
           translate(lower(coalesce(p_name, '')),
                     'áàâäãåéèêëíìîïóòôöõúùûüñçý',
                     'aaaaaaeeeeiiiiooooouuuuncy'),
           '[^a-z]+', ' ', 'g'))
$$;

-- True when the swimmer's last name is in the account's name, as whole
-- words ("Dela Cruz" is found in "Maria Santos Dela Cruz").
create or replace function public.last_name_matches(p_user uuid, p_last_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select length(public.plain_name(p_last_name)) > 0
     and (' ' || public.plain_name((select full_name from public.profiles where id = p_user)) || ' ')
         like ('% ' || public.plain_name(p_last_name) || ' %')
$$;

-- Links an account to a swimmer right away (no coach needed), keeps a
-- record of it, and tells the club's coaches. The caller has already
-- checked the join link, the birthday and the last name.
create or replace function public.link_with_join_now(
  p_link public.club_join_links, p_swimmer_id uuid, p_role text, p_new_swimmer boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_swimmer public.swimmers;
  v_club public.clubs;
  v_name text;
  v_asker text;
begin
  select * into v_swimmer from public.swimmers where id = p_swimmer_id for update;
  select * into v_club from public.clubs where id = p_link.club_id;
  if v_swimmer.id is null or v_swimmer.club_id <> v_club.id or v_swimmer.status <> 'active' then
    raise exception 'That swimmer can''t be picked. Ask your coach.';
  end if;
  v_name := v_swimmer.first_name || ' ' || v_swimmer.last_name;

  if p_role = 'swimmer' then
    if public.needs_parent_for_login(v_swimmer.id) then
      raise exception 'Swimmers under % get their login from a parent. Ask your parent to make it in SwimHQ.', public.own_login_age();
    end if;
    if v_swimmer.user_id = v_user then
      raise exception 'You are already linked to this swimmer.';
    end if;
    if v_swimmer.user_id is not null then
      raise exception 'This swimmer already has a login. Ask your coach if that''s a mistake.';
    end if;
    if exists (select 1 from public.swimmers where club_id = v_club.id and user_id = v_user) then
      raise exception 'Your account is already a swimmer in this club.';
    end if;
    update public.swimmers set user_id = v_user where id = v_swimmer.id;
    insert into public.club_members (club_id, user_id, role)
    values (v_club.id, v_user, 'swimmer')
    on conflict (club_id, user_id, role) do nothing;
  else
    if v_swimmer.user_id = v_user then
      raise exception 'You can''t link to yourself as a parent.';
    end if;
    if exists (select 1 from public.parent_links where swimmer_id = v_swimmer.id and parent_user_id = v_user) then
      raise exception 'You are already linked to this swimmer.';
    end if;
    insert into public.parent_links (club_id, swimmer_id, parent_user_id)
    values (v_club.id, v_swimmer.id, v_user)
    on conflict (swimmer_id, parent_user_id) do nothing;
    insert into public.club_members (club_id, user_id, role)
    values (v_club.id, v_user, 'parent')
    on conflict (club_id, user_id, role) do nothing;
  end if;

  -- An older request for the same swimmer is no longer needed.
  update public.link_requests set status = 'cancelled', decided_at = now(), decided_by = v_user
   where user_id = v_user and swimmer_id = v_swimmer.id and status = 'pending';
  delete from public.notifications n
   using public.link_requests r
   where r.user_id = v_user and r.swimmer_id = v_swimmer.id and r.status = 'cancelled'
     and n.group_key = 'link_request:' || r.id;

  -- A record (also counts as a use of the link on the join links screen).
  insert into public.link_requests (club_id, swimmer_id, user_id, role, join_link_id,
                                    status, decided_at, decided_by)
  values (v_club.id, v_swimmer.id, v_user, p_role, p_link.id, 'approved', now(), v_user);

  perform public.write_audit(v_club.id, 'joined_with_link',
    jsonb_build_object('swimmer_id', v_swimmer.id, 'user_id', v_user, 'role', p_role,
                       'join_link_id', p_link.id, 'new_swimmer', p_new_swimmer));

  select coalesce(nullif(trim(full_name), ''), email, 'Someone') into v_asker
    from public.profiles where id = v_user;
  insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
  select m.user_id, v_club.id, 'link_answer', v_swimmer.id,
         case when p_new_swimmer then 'New swimmer joined' else 'New family member joined' end,
         coalesce(v_asker, 'Someone')
           || case when p_role = 'parent' then ' joined as a parent of ' else ' joined as ' end
           || v_name
           || case when p_new_swimmer then ' (new swimmer, in Unassigned)' else '' end
           || ' with the club QR code.',
         jsonb_build_object('swimmer_id', v_swimmer.id),
         'joined:' || v_swimmer.id || ':' || v_user
    from public.club_members m
   where m.club_id = v_club.id and m.role in ('head_coach', 'assistant_coach')
     and m.user_id <> v_user;

  return jsonb_build_object('status', 'linked', 'swimmer_name', v_name, 'club_name', v_club.name);
end;
$$;

-- ---------- Picking a listed swimmer ---------------------------------

-- Returns {"status": "linked"} (done, no coach needed),
-- {"status": "sent"} / {"status": "already_sent"} (last names differ, a
-- coach checks it), or {"status": "wrong_birthday", "tries_left": n}.
create or replace function public.request_link_with_join(
  p_token text, p_swimmer_id uuid, p_birth_date date, p_role text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_link public.club_join_links;
  v_swimmer public.swimmers;
  v_answer jsonb;
begin
  v_link := public.live_join_link(p_token);
  if v_link.id is null then
    raise exception 'This join link has stopped working. Ask your coach for the new one.';
  end if;
  if p_role is null or p_role not in ('parent', 'swimmer') then
    raise exception 'Choose whether you are the parent or the swimmer.';
  end if;
  if (p_role = 'parent' and not v_link.for_parents) or (p_role = 'swimmer' and not v_link.for_swimmers) then
    raise exception 'This link is not for %. Ask your coach for the right link.',
      case when p_role = 'parent' then 'parents' else 'swimmers' end;
  end if;
  select * into v_swimmer from public.swimmers where id = p_swimmer_id and club_id = v_link.club_id;
  if v_swimmer.id is null then
    raise exception 'That swimmer isn''t in this club.';
  end if;
  if p_role = 'parent'
     and not exists (select 1 from public.parent_links where swimmer_id = v_swimmer.id and parent_user_id = v_user)
     and (select count(*) from public.parent_links where swimmer_id = v_swimmer.id)
         >= public.max_parents_per_swimmer() then
    raise exception 'This swimmer already has % parents linked. Ask your coach if that''s a mistake.',
      public.max_parents_per_swimmer();
  end if;

  -- Birthday + last name: linked straight away.
  if public.link_tries_left(v_user) > 0
     and p_birth_date is not null and p_birth_date = v_swimmer.birth_date
     and v_swimmer.status = 'active'
     and public.last_name_matches(v_user, v_swimmer.last_name) then
    return public.link_with_join_now(v_link, v_swimmer.id, p_role, false);
  end if;

  -- Otherwise the old way: the birthday is checked (wrong tries are
  -- counted) and a coach approves.
  v_answer := public.request_link(p_swimmer_id, p_birth_date, p_role);
  if v_answer->>'status' = 'sent' then
    update public.link_requests set join_link_id = v_link.id
     where user_id = v_user and swimmer_id = p_swimmer_id and status = 'pending';
  end if;
  return v_answer;
end;
$$;

-- ---------- "My child isn't on the list" -----------------------------

-- Returns {"status": "linked"} (swimmer added and linked), or
-- {"status": "sent"} / {"status": "already_sent"} when the last names
-- differ and a coach has to approve.
create or replace function public.request_new_swimmer(
  p_token text, p_first_name text, p_last_name text, p_birth_date date,
  p_gender text, p_role text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_link public.club_join_links;
  v_club public.clubs;
  v_first text := trim(coalesce(p_first_name, ''));
  v_last text := trim(coalesce(p_last_name, ''));
  v_id uuid;
  v_swimmer_id uuid;
  v_asker text;
  v_today date := (now() at time zone 'Asia/Manila')::date;
begin
  v_link := public.live_join_link(p_token);
  select * into v_club from public.clubs where id = v_link.club_id;
  if v_link.id is null or v_club.status is distinct from 'approved' then
    raise exception 'This join link has stopped working. Ask your coach for the new one.';
  end if;
  if p_role is null or p_role not in ('parent', 'swimmer') then
    raise exception 'Choose whether you are the parent or the swimmer.';
  end if;
  if (p_role = 'parent' and not v_link.for_parents) or (p_role = 'swimmer' and not v_link.for_swimmers) then
    raise exception 'This link is not for %. Ask your coach for the right link.',
      case when p_role = 'parent' then 'parents' else 'swimmers' end;
  end if;
  if length(v_first) = 0 or length(v_last) = 0 then
    raise exception 'Type the swimmer''s first and last name.';
  end if;
  if length(v_first) > 60 or length(v_last) > 60 then
    raise exception 'That name is too long.';
  end if;
  if p_gender is null or p_gender not in ('male', 'female') then
    raise exception 'Choose Male or Female.';
  end if;
  if p_birth_date is null or p_birth_date > v_today or p_birth_date < date '1920-01-01' then
    raise exception 'Check the birthday.';
  end if;
  if p_role = 'swimmer'
     and p_birth_date > (v_today - make_interval(years => public.own_login_age()))::date then
    raise exception 'Swimmers under % get their login from a parent. Ask your parent to send this.', public.own_login_age();
  end if;
  if p_role = 'swimmer'
     and exists (select 1 from public.swimmers where club_id = v_club.id and user_id = v_user) then
    raise exception 'Your account is already a swimmer in this club.';
  end if;

  -- Last names match: add the swimmer (or use one with the same name and
  -- birthday, if a coach added them already) and link right away.
  if public.last_name_matches(v_user, v_last) then
    select s.id into v_swimmer_id from public.swimmers s
     where s.club_id = v_club.id and s.status = 'active'
       and lower(trim(s.first_name)) = lower(v_first)
       and lower(trim(s.last_name)) = lower(v_last)
       and s.birth_date = p_birth_date
     limit 1;
    if v_swimmer_id is null then
      insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
      values (v_club.id, v_first, v_last, p_birth_date, p_gender::public.swimmer_gender)
      returning id into v_swimmer_id;
      return public.link_with_join_now(v_link, v_swimmer_id, p_role, true);
    end if;
    return public.link_with_join_now(v_link, v_swimmer_id, p_role, false);
  end if;

  -- Last names differ: a coach approves, like before.
  if exists (select 1 from public.link_requests
              where club_id = v_club.id and user_id = v_user and status = 'pending'
                and swimmer_id is null
                and lower(new_first_name) = lower(v_first) and lower(new_last_name) = lower(v_last)
                and new_birth_date = p_birth_date) then
    return jsonb_build_object('status', 'already_sent');
  end if;
  if (select count(*) from public.link_requests where user_id = v_user and status = 'pending') >= 5 then
    raise exception 'You have 5 requests waiting. Wait for a coach to answer them first.';
  end if;

  insert into public.link_requests (club_id, swimmer_id, user_id, role, join_link_id,
                                    new_first_name, new_last_name, new_birth_date, new_gender)
  values (v_club.id, null, v_user, p_role, v_link.id,
          v_first, v_last, p_birth_date, p_gender::public.swimmer_gender)
  returning id into v_id;

  select coalesce(nullif(trim(full_name), ''), email, 'Someone') into v_asker
    from public.profiles where id = v_user;
  insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
  select m.user_id, v_club.id, 'link_request',
         'New swimmer request',
         coalesce(v_asker, 'Someone') || ' asks to add '
           || v_first || ' ' || v_last || ' to the club'
           || case when p_role = 'parent' then ' as their parent' else '' end
           || '. Approve or decline it on your home screen.',
         jsonb_build_object('request_id', v_id),
         'link_request:' || v_id
    from public.club_members m
   where m.club_id = v_club.id and m.role in ('head_coach', 'assistant_coach')
     and m.user_id <> v_user;

  return jsonb_build_object('status', 'sent');
end;
$$;

-- ---------- Who can run what -----------------------------------------

revoke execute on function public.max_parents_per_swimmer() from public, anon;
grant execute on function public.max_parents_per_swimmer() to authenticated;
revoke execute on function public.plain_name(text) from public, anon;
revoke execute on function public.last_name_matches(uuid, text) from public, anon, authenticated;
revoke execute on function public.link_with_join_now(public.club_join_links, uuid, text, boolean) from public, anon, authenticated;
revoke execute on function public.request_link_with_join(text, uuid, date, text) from public, anon;
revoke execute on function public.request_new_swimmer(text, text, text, date, text, text) from public, anon;
grant execute on function public.plain_name(text) to authenticated;
grant execute on function public.request_link_with_join(text, uuid, date, text) to authenticated;
grant execute on function public.request_new_swimmer(text, text, text, date, text, text) to authenticated;

-- ---------- Check ----------------------------------------------------
-- Shows "QR sign-ups are ready" when everything above is in place.
select case when exists (select 1 from pg_proc where proname = 'link_with_join_now')
             and exists (select 1 from pg_proc where proname = 'last_name_matches')
            then 'QR sign-ups are ready' else 'Something is missing - send a screenshot to Claude' end as result;
