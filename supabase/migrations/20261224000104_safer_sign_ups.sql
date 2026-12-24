-- =====================================================================
-- SwimHQ update: coaches check new swimmers and unconfirmed emails
-- =====================================================================
-- Plain-English summary:
--   * Joining with the club QR code (join link) still links a parent or
--     swimmer RIGHT AWAY when all of these are true:
--       1. the swimmer is already on the club's list,
--       2. the birthday they type is right,
--       3. the last name matches the name on their account, and
--       4. they have confirmed their email.
--   * Without a confirmed email, or with a different last name, the
--     request waits in the coaches' "Waiting for your approval" list.
--   * "Swimmer not on the list?" now always waits for a coach. Approving
--     adds the swimmer, or uses the one already on the list with the same
--     name and birthday.
--   * Coaches see when the person asking hasn't confirmed their email.
--   * Nobody who is already linked is changed.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor. (Running
--   qr_join_no_approval.sql or ask_head_coach_wrong_birthday.sql again
--   puts the old rules back, so run this one again after them.)
-- =====================================================================

-- ---------- Picking a listed swimmer ---------------------------------

-- Returns {"status": "linked"}, {"status": "sent", "reason": "email" or
-- "last_name"}, {"status": "already_sent"}, or
-- {"status": "wrong_birthday", "tries_left": n}.
create or replace function public.request_link_with_join(
  p_token text, p_swimmer_id uuid, p_birth_date date, p_role text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_link public.club_join_links;
  v_swimmer public.swimmers;
  v_answer jsonb;
  v_confirmed boolean;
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

  -- Birthday + last name + a confirmed email: linked straight away.
  v_confirmed := public.my_email_verified();
  if public.link_tries_left(v_user) > 0
     and p_birth_date is not null and p_birth_date = v_swimmer.birth_date
     and v_swimmer.status = 'active'
     and public.last_name_matches(v_user, v_swimmer.last_name)
     and v_confirmed then
    return public.link_with_join_now(v_link, v_swimmer.id, p_role, false);
  end if;

  -- Otherwise the old way: the birthday is checked (wrong tries are
  -- counted) and a coach approves.
  v_answer := public.request_link(p_swimmer_id, p_birth_date, p_role);
  if v_answer->>'status' = 'sent' then
    update public.link_requests set join_link_id = v_link.id
     where user_id = v_user and swimmer_id = p_swimmer_id and status = 'pending';
    -- Why a coach has to look, so the app can say it.
    v_answer := v_answer || jsonb_build_object('reason',
      case when not v_confirmed then 'email' else 'last_name' end);
  end if;
  return v_answer;
end;
$$;

-- ---------- "Swimmer not on the list?" -------------------------------

-- Returns {"status": "sent"} or {"status": "already_sent"}.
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

  -- A coach always checks someone who isn't on the club's list yet.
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

-- ---------- The coaches' waiting list --------------------------------

-- Adds email_confirmed. (The return columns change, so drop it first.)
drop function if exists public.coach_link_requests();
create function public.coach_link_requests()
returns table (request_id uuid, club_id uuid, club_name text, swimmer_id uuid, swimmer_name text,
               role text, asker_name text, asker_email text, created_at timestamptz,
               is_new boolean, new_birth_date date, new_gender text,
               birthday_unverified boolean, email_confirmed boolean)
language sql stable security definer set search_path = public as $$
  select r.id, r.club_id, c.name, r.swimmer_id,
         coalesce(s.first_name || ' ' || s.last_name, r.new_first_name || ' ' || r.new_last_name, ''),
         r.role, p.full_name, p.email, r.created_at,
         r.swimmer_id is null and r.role <> 'assistant_coach', r.new_birth_date, r.new_gender::text,
         r.birthday_unverified, p.email_verified_at is not null
    from public.link_requests r
    join public.clubs c on c.id = r.club_id
    left join public.swimmers s on s.id = r.swimmer_id
    left join public.profiles p on p.id = r.user_id
   where r.status = 'pending'
     and public.is_coach(r.club_id)
     -- Coach requests and wrong-birthday requests are for the head coach only.
     and ((r.role <> 'assistant_coach' and not r.birthday_unverified) or public.is_head_coach(r.club_id))
   order by r.created_at
$$;

-- ---------- Who can run what -----------------------------------------

revoke execute on function public.request_link_with_join(text, uuid, date, text) from public, anon;
revoke execute on function public.request_new_swimmer(text, text, text, date, text, text) from public, anon;
revoke execute on function public.coach_link_requests() from public, anon;
grant execute on function public.request_link_with_join(text, uuid, date, text) to authenticated;
grant execute on function public.request_new_swimmer(text, text, text, date, text, text) to authenticated;
grant execute on function public.coach_link_requests() to authenticated;

-- ---------- Check ----------------------------------------------------
-- Shows "Safer sign-ups are ready" when everything above is in place.
select case when exists (select 1 from pg_proc where proname = 'coach_link_requests'
                          and 'email_confirmed' = any (proargnames))
             and exists (select 1 from pg_proc where proname = 'request_link_with_join'
                          and prosrc like '%my_email_verified%')
             and not exists (select 1 from pg_proc where proname = 'request_new_swimmer'
                              and prosrc like '%link_with_join_now%')
            then 'Safer sign-ups are ready' else 'Something is missing - send a screenshot to Claude' end as result;
