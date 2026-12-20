-- =====================================================================
-- SwimHQ update: wrong birthday? Ask the head coach instead
-- =====================================================================
-- Plain-English summary:
--   * When a parent or swimmer joins with the club QR code and the
--     birthday they type doesn't match, they can tap "Ask the head coach"
--     to claim the profile anyway.
--   * Only the HEAD COACH sees and answers these requests (assistants
--     don't), marked "Birthday didn't match", so they check carefully.
--   * The 2-parents-per-swimmer limit and the 5 waiting requests limit
--     still apply.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

-- Marks requests sent without a matching birthday.
alter table public.link_requests
  add column if not exists birthday_unverified boolean not null default false;

-- ---------- Asking the head coach ------------------------------------

-- Returns {"status": "sent"} or {"status": "already_sent"}.
create or replace function public.ask_head_coach_to_link(
  p_token text, p_swimmer_id uuid, p_role text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_link public.club_join_links;
  v_swimmer public.swimmers;
  v_id uuid;
  v_asker text;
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
  select * into v_swimmer from public.swimmers
   where id = p_swimmer_id and club_id = v_link.club_id and status = 'active';
  if v_swimmer.id is null then
    raise exception 'That swimmer isn''t in this club.';
  end if;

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
    if exists (select 1 from public.swimmers where club_id = v_link.club_id and user_id = v_user) then
      raise exception 'Your account is already a swimmer in this club.';
    end if;
  else
    if v_swimmer.user_id = v_user then
      raise exception 'You can''t link to yourself as a parent.';
    end if;
    if exists (select 1 from public.parent_links where swimmer_id = v_swimmer.id and parent_user_id = v_user) then
      raise exception 'You are already linked to this swimmer.';
    end if;
    if (select count(*) from public.parent_links where swimmer_id = v_swimmer.id)
       >= public.max_parents_per_swimmer() then
      raise exception 'This swimmer already has % parents linked. Ask your coach if that''s a mistake.',
        public.max_parents_per_swimmer();
    end if;
  end if;

  if exists (select 1 from public.link_requests
              where swimmer_id = v_swimmer.id and user_id = v_user and status = 'pending') then
    return jsonb_build_object('status', 'already_sent');
  end if;
  if (select count(*) from public.link_requests where user_id = v_user and status = 'pending') >= 5 then
    raise exception 'You have 5 requests waiting. Wait for a coach to answer them first.';
  end if;

  insert into public.link_requests (club_id, swimmer_id, user_id, role, join_link_id, birthday_unverified)
  values (v_link.club_id, v_swimmer.id, v_user, p_role, v_link.id, true)
  returning id into v_id;

  select coalesce(nullif(trim(full_name), ''), email, 'Someone') into v_asker
    from public.profiles where id = v_user;
  insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
  select m.user_id, v_link.club_id, 'link_request', v_swimmer.id,
         'Link request (birthday didn''t match)',
         coalesce(v_asker, 'Someone') || ' asks to be linked as '
           || case when p_role = 'parent' then 'a parent of ' else '' end
           || v_swimmer.first_name || ' ' || v_swimmer.last_name
           || ', but the birthday they typed didn''t match. Approve or decline it on your home screen.',
         jsonb_build_object('request_id', v_id),
         'link_request:' || v_id
    from public.club_members m
   where m.club_id = v_link.club_id and m.role = 'head_coach' and m.user_id <> v_user;

  return jsonb_build_object('status', 'sent');
end;
$$;

-- ---------- Only the head coach sees and answers them ----------------

drop function if exists public.coach_link_requests();
create function public.coach_link_requests()
returns table (request_id uuid, club_id uuid, club_name text, swimmer_id uuid, swimmer_name text,
               role text, asker_name text, asker_email text, created_at timestamptz,
               is_new boolean, new_birth_date date, new_gender text,
               birthday_unverified boolean)
language sql stable security definer set search_path = public as $$
  select r.id, r.club_id, c.name, r.swimmer_id,
         coalesce(s.first_name || ' ' || s.last_name, r.new_first_name || ' ' || r.new_last_name, ''),
         r.role, p.full_name, p.email, r.created_at,
         r.swimmer_id is null and r.role <> 'assistant_coach', r.new_birth_date, r.new_gender::text,
         r.birthday_unverified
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

-- answer_link_request() is used for every request. This guard stops an
-- assistant coach from approving or declining a wrong-birthday request.
-- (The asker can still cancel their own request.)
create or replace function public.link_requests_head_coach_only()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.birthday_unverified and old.status = 'pending' and new.status in ('approved', 'declined')
     and not public.is_head_coach(old.club_id) then
    raise exception 'Only the head coach can answer this request (the birthday didn''t match).'
      using errcode = '42501';
  end if;
  return new;
end;
$$;
drop trigger if exists link_requests_head_coach_only on public.link_requests;
create trigger link_requests_head_coach_only before update on public.link_requests
  for each row execute function public.link_requests_head_coach_only();

-- ---------- Who can run what -----------------------------------------

revoke execute on function public.link_requests_head_coach_only() from public, anon, authenticated;
revoke execute on function public.ask_head_coach_to_link(text, uuid, text) from public, anon;
revoke execute on function public.coach_link_requests() from public, anon;
grant execute on function public.ask_head_coach_to_link(text, uuid, text) to authenticated;
grant execute on function public.coach_link_requests() to authenticated;

-- ---------- Check ----------------------------------------------------
select case when exists (select 1 from pg_proc where proname = 'ask_head_coach_to_link')
             and exists (select 1 from information_schema.columns
                          where table_name = 'link_requests' and column_name = 'birthday_unverified')
            then 'Ask the head coach is ready' else 'Something is missing - send a screenshot to Claude' end as result;
