-- =====================================================================
-- SwimHQ update: easier ways for parents and swimmers to link up
-- =====================================================================
-- Plain-English summary:
--   1. Invite LINKS. The one-time invite codes now also travel as a link
--      (https://swimhq.github.io/?invite=KX7P29QD). The codes themselves
--      don't change: each still works once and expires after 7 days.
--      This file only adds invite_details(), which shows a signed-in
--      person what an invite is for ("Parent of Ana Reyes, Manila
--      Marlins") before they accept it.
--
--   2. "Find my child". A parent (or a swimmer) picks a club, picks the
--      child's name and types the child's birthday. If the birthday is
--      right, the club's coaches get a request to approve. Nothing about
--      the child (times, attendance, birthday) is shown until a coach
--      approves. Before that, only first and last names are listed.
--      * 5 wrong birthdays in 24 hours and the account has to wait.
--      * At most 5 requests waiting at once per account.
--      * Only approved clubs and active swimmers can be picked.
--      * Coaches see who is asking (name and email) and tap Approve or
--        Decline. The person asking gets a notification either way.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- Two new kinds of notification ----------------------------

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  -- Added later by the monthly dues update; listed here so
                  -- running this file again doesn't turn dues reminders off.
                  'dues'));

-- ---------- 1. What an invite is for ----------------------------------

-- Returns one row for a usable code, nothing for a wrong, used or
-- expired one. Only for signed-in people.
create or replace function public.invite_details(p_code text)
returns table (club_name text, role text, swimmer_name text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_clean text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  perform public.require_signed_in();
  if length(v_clean) <> 8 then
    return;
  end if;
  v_clean := substr(v_clean, 1, 4) || '-' || substr(v_clean, 5, 4);
  return query
    select c.name, i.role::text,
           case when s.id is null then null else s.first_name || ' ' || s.last_name end
      from public.invite_codes i
      join public.clubs c on c.id = i.club_id
      left join public.swimmers s on s.id = i.swimmer_id
     where i.code = v_clean and i.used_at is null and i.expires_at >= now()
       and c.status <> 'suspended';
end;
$$;

-- ---------- 2. Requests to be linked ----------------------------------

create table if not exists public.link_requests (
  id          uuid primary key default gen_random_uuid(),
  club_id     uuid not null references public.clubs (id) on delete cascade,
  swimmer_id  uuid not null,
  user_id     uuid not null references auth.users (id) on delete cascade,
  -- 'parent' (a parent of the swimmer) or 'swimmer' (the swimmer's own login).
  role        text not null check (role in ('parent', 'swimmer')),
  status      text not null default 'pending'
              check (status in ('pending', 'approved', 'declined', 'cancelled')),
  created_at  timestamptz not null default now(),
  decided_at  timestamptz,
  decided_by  uuid references auth.users (id) on delete set null,
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists link_requests_club_idx on public.link_requests (club_id) where status = 'pending';
create index if not exists link_requests_user_idx on public.link_requests (user_id);
-- One waiting request per person per swimmer.
create unique index if not exists link_requests_one_pending
  on public.link_requests (swimmer_id, user_id) where status = 'pending';

-- Wrong-birthday tries, for the "wait 24 hours" rule.
create table if not exists public.link_attempts (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  created_at  timestamptz not null default now()
);
create index if not exists link_attempts_user_idx on public.link_attempts (user_id, created_at);

alter table public.link_requests enable row level security;
alter table public.link_attempts enable row level security;

-- Coaches see their club's requests; people see their own. Changes only
-- happen through the functions below.
drop policy if exists "Coaches and the asker see link requests" on public.link_requests;
create policy "Coaches and the asker see link requests" on public.link_requests
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_coach(club_id));
revoke all on public.link_requests from anon, authenticated;
grant select on public.link_requests to authenticated;
-- Nobody reads the tries from the app.
revoke all on public.link_attempts from anon, authenticated;

-- How many wrong birthdays are allowed in 24 hours.
create or replace function public.link_tries_left(p_user uuid)
returns integer language sql stable security definer set search_path = public as $$
  select greatest(0, 5 - (select count(*)::int from public.link_attempts
                           where user_id = p_user and created_at > now() - interval '24 hours'))
$$;
revoke execute on function public.link_tries_left(uuid) from public, anon, authenticated;

-- Clubs you can ask to join: approved clubs whose name (or school's
-- name) matches what you typed. At least 2 letters, at most 20 clubs.
create or replace function public.find_clubs_to_join(p_search text)
returns table (club_id uuid, club_name text, school_name text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_search text := trim(coalesce(p_search, ''));
begin
  perform public.require_signed_in();
  if length(v_search) < 2 then
    return;
  end if;
  v_search := '%' || replace(replace(replace(v_search, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
    select c.id, c.name, s.name
      from public.clubs c
      left join public.schools s on s.id = c.school_id
     where c.status = 'approved'
       and (c.name ilike v_search or s.name ilike v_search or s.short_name ilike v_search)
     order by c.name
     limit 20;
end;
$$;

-- The names (only) of a club's active swimmers, for picking your child.
create or replace function public.club_swimmer_names(p_club_id uuid)
returns table (swimmer_id uuid, first_name text, last_name text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not exists (select 1 from public.clubs where id = p_club_id and status = 'approved') then
    raise exception 'This club can''t take requests right now.';
  end if;
  return query
    select s.id, s.first_name, s.last_name
      from public.swimmers s
     where s.club_id = p_club_id and s.status = 'active'
     order by lower(s.last_name), lower(s.first_name);
end;
$$;

-- Sends a request to be linked. Returns
--   {"status": "sent"}                       request sent to the coaches
--   {"status": "already_sent"}               one is already waiting
--   {"status": "wrong_birthday", "tries_left": n}
create or replace function public.request_link(p_swimmer_id uuid, p_birth_date date, p_role text)
returns jsonb language plpgsql security definer set search_path = public as $$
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
$$;

-- Your own requests (waiting ones, and answers from the last 30 days).
create or replace function public.my_link_requests()
returns table (request_id uuid, club_name text, swimmer_name text, role text, status text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select r.id, c.name, s.first_name || ' ' || s.last_name, r.role, r.status, r.created_at
    from public.link_requests r
    join public.clubs c on c.id = r.club_id
    join public.swimmers s on s.id = r.swimmer_id
   where r.user_id = auth.uid()
     and (r.status = 'pending' or r.decided_at > now() - interval '30 days')
     and r.status <> 'cancelled'
   order by r.created_at desc
$$;

-- The person who asked can take a waiting request back.
create or replace function public.cancel_link_request(p_request_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
begin
  update public.link_requests set status = 'cancelled', decided_at = now(), decided_by = v_user
   where id = p_request_id and user_id = v_user and status = 'pending';
  if not found then
    raise exception 'That request is no longer waiting.';
  end if;
end;
$$;

-- Waiting requests in every club where you are a coach, with who is
-- asking (name and email) so the coach can tell who it is.
-- (Dropped first: the club join links update added columns to it.)
drop function if exists public.coach_link_requests();
create function public.coach_link_requests()
returns table (request_id uuid, club_id uuid, club_name text, swimmer_id uuid, swimmer_name text,
               role text, asker_name text, asker_email text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select r.id, r.club_id, c.name, r.swimmer_id, s.first_name || ' ' || s.last_name,
         r.role, p.full_name, p.email, r.created_at
    from public.link_requests r
    join public.clubs c on c.id = r.club_id
    join public.swimmers s on s.id = r.swimmer_id
    left join public.profiles p on p.id = r.user_id
   where r.status = 'pending'
     and public.is_coach(r.club_id)
   order by r.created_at
$$;

-- A coach approves or declines a request. Approving links the account
-- exactly like an invite code would.
create or replace function public.answer_link_request(p_request_id uuid, p_approve boolean)
returns void language plpgsql security definer set search_path = public as $$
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
$$;

-- ---------- Who can run what -----------------------------------------

revoke execute on function public.invite_details(text) from public, anon;
revoke execute on function public.find_clubs_to_join(text) from public, anon;
revoke execute on function public.club_swimmer_names(uuid) from public, anon;
revoke execute on function public.request_link(uuid, date, text) from public, anon;
revoke execute on function public.my_link_requests() from public, anon;
revoke execute on function public.cancel_link_request(uuid) from public, anon;
revoke execute on function public.coach_link_requests() from public, anon;
revoke execute on function public.answer_link_request(uuid, boolean) from public, anon;
grant execute on function public.invite_details(text) to authenticated;
grant execute on function public.find_clubs_to_join(text) to authenticated;
grant execute on function public.club_swimmer_names(uuid) to authenticated;
grant execute on function public.request_link(uuid, date, text) to authenticated;
grant execute on function public.my_link_requests() to authenticated;
grant execute on function public.cancel_link_request(uuid) to authenticated;
grant execute on function public.coach_link_requests() to authenticated;
grant execute on function public.answer_link_request(uuid, boolean) to authenticated;

-- ---------- Check ----------------------------------------------------
-- Shows "Easier linking is ready" when everything above is in place.
select case when exists (select 1 from pg_proc where proname = 'answer_link_request')
             and exists (select 1 from pg_class where relname = 'link_requests' and relrowsecurity)
            then 'Easier linking is ready' else 'Something is missing - send a screenshot to Claude' end as result;
