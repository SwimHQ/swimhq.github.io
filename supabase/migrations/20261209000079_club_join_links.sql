-- =====================================================================
-- SwimHQ update: one join link (and QR code) for the whole club
-- =====================================================================
-- Plain-English summary:
--   * The head coach, a Secretary, or the superadmin makes a link for
--     the club, like https://swimhq.github.io/?join=K7P2QD9XMR4T, and
--     shares it (group chat, poster with a QR code). Many people can use
--     the same link.
--   * Each link says who may use it: Parents, Swimmers and/or Coaches.
--     A club can have several links at once (say one for families and
--     one for staff), up to 10.
--   * A link can last forever or stop after a number of days, and can be
--     turned off at any time.
--   * Parents and swimmers: after signing in they pick their child (or
--     themselves) from the club's list and type the birthday, exactly
--     like "Find my child's club". If the swimmer isn't on the list yet,
--     they type the swimmer's details and ask the coach to add them.
--   * Coaches: they ask to join as an assistant coach. Only the head
--     coach can approve that.
--   * Nobody sees anything until a coach approves. Approving a new
--     swimmer adds them to the club (in "Unassigned", no group yet).
--   * Swimmers under 13 still get their login through a parent.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- The links ------------------------------------------------

create table if not exists public.club_join_links (
  id            uuid primary key default gen_random_uuid(),
  club_id       uuid not null references public.clubs (id) on delete cascade,
  token         text not null unique,
  -- A name for the link, like "Families 2027" (optional).
  label         text check (label is null or length(label) <= 60),
  -- Who may use it.
  for_parents   boolean not null default true,
  for_swimmers  boolean not null default true,
  for_coaches   boolean not null default false,
  created_by    uuid references auth.users (id) on delete set null,
  created_at    timestamptz not null default now(),
  -- Empty = never runs out.
  expires_at    timestamptz,
  turned_off_at timestamptz,
  constraint club_join_links_someone check (for_parents or for_swimmers or for_coaches)
);
create index if not exists club_join_links_club_idx on public.club_join_links (club_id);
-- One waiting coach request per person per club.
create unique index if not exists link_requests_one_pending_coach
  on public.link_requests (club_id, user_id) where status = 'pending' and role = 'assistant_coach';

alter table public.club_join_links enable row level security;
-- Read and changed only through the functions below.
revoke all on public.club_join_links from anon, authenticated;

-- ---------- Requests can now be for a swimmer who isn't listed yet ---

alter table public.link_requests alter column swimmer_id drop not null;
-- Coaches can now ask too ('assistant_coach').
alter table public.link_requests drop constraint if exists link_requests_role_check;
alter table public.link_requests add constraint link_requests_role_check
  check (role in ('parent', 'swimmer', 'assistant_coach'));
alter table public.link_requests add column if not exists join_link_id uuid
  references public.club_join_links (id) on delete set null;
alter table public.link_requests add column if not exists new_first_name text;
alter table public.link_requests add column if not exists new_last_name text;
alter table public.link_requests add column if not exists new_birth_date date;
alter table public.link_requests add column if not exists new_gender public.swimmer_gender;
alter table public.link_requests drop constraint if exists link_requests_swimmer_or_new;
alter table public.link_requests add constraint link_requests_swimmer_or_new
  check (role = 'assistant_coach'
         or swimmer_id is not null
         or (new_first_name is not null and new_last_name is not null
             and new_birth_date is not null and new_gender is not null));

-- ---------- Who may make and share the link ---------------------------

-- Head coach, an assistant coach with the Secretary switch on, or the
-- superadmin.
create or replace function public.can_share_join_link(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_superadmin() or public.can_manage_dues(p_club_id)
$$;

-- A random 12-letter code from the strong random generator behind
-- gen_random_uuid(). No 0/O or 1/I so it can be typed from a poster.
create or replace function public.new_join_token()
returns text language plpgsql volatile set search_path = public as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_token text;
  i integer;
begin
  loop
    v_bytes := uuid_send(gen_random_uuid());
    v_token := '';
    -- Bytes 6-9 hold the uuid's fixed version bits; skip them.
    foreach i in array array[0, 1, 2, 3, 4, 5, 10, 11, 12, 13, 14, 15] loop
      v_token := v_token || substr(v_alphabet, 1 + (get_byte(v_bytes, i) % 32), 1);
    end loop;
    exit when not exists (select 1 from public.club_join_links where token = v_token);
  end loop;
  return v_token;
end;
$$;

-- True while a link can be used.
create or replace function public.join_link_is_live(l public.club_join_links)
returns boolean language sql stable as $$
  select l.turned_off_at is null and (l.expires_at is null or l.expires_at > now())
$$;

-- The club's links that work right now, newest first, for the people
-- who share them. "requests" counts the requests sent with each link.
drop function if exists public.list_join_links(uuid);
create function public.list_join_links(p_club_id uuid)
returns table (link_id uuid, token text, label text, for_parents boolean, for_swimmers boolean,
               for_coaches boolean, created_at timestamptz, expires_at timestamptz, requests integer)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_share_join_link(p_club_id) then
    raise exception 'Only the head coach or a Secretary can see the join links.' using errcode = '42501';
  end if;
  return query
    select l.id, l.token, l.label, l.for_parents, l.for_swimmers, l.for_coaches,
           l.created_at, l.expires_at,
           (select count(*)::int from public.link_requests r where r.join_link_id = l.id)
      from public.club_join_links l
     where l.club_id = p_club_id and public.join_link_is_live(l)
     order by l.created_at desc;
end;
$$;

-- Makes a new link. p_days empty = never runs out.
drop function if exists public.make_join_link(uuid, boolean, boolean, boolean, integer, text);
create function public.make_join_link(
  p_club_id uuid, p_for_parents boolean, p_for_swimmers boolean, p_for_coaches boolean,
  p_days integer default null, p_label text default null)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_status public.club_status;
  v_token text;
  v_label text := nullif(trim(coalesce(p_label, '')), '');
begin
  if not public.can_share_join_link(p_club_id) then
    raise exception 'Only the head coach or a Secretary can make a join link.' using errcode = '42501';
  end if;
  select status into v_status from public.clubs where id = p_club_id;
  if v_status is distinct from 'approved' then
    raise exception 'Your club must be approved before people can join.';
  end if;
  if not (coalesce(p_for_parents, false) or coalesce(p_for_swimmers, false) or coalesce(p_for_coaches, false)) then
    raise exception 'Tick at least one: Parents, Swimmers or Coaches.';
  end if;
  if p_days is not null and (p_days < 1 or p_days > 365) then
    raise exception 'Choose between 1 and 365 days, or no end date.';
  end if;
  if length(v_label) > 60 then
    raise exception 'Keep the link name under 60 letters.';
  end if;
  if (select count(*) from public.club_join_links l
       where l.club_id = p_club_id and public.join_link_is_live(l)) >= 10 then
    raise exception 'This club already has 10 working links. Turn one off first.';
  end if;

  v_token := public.new_join_token();
  insert into public.club_join_links (club_id, token, label, for_parents, for_swimmers, for_coaches,
                                      created_by, expires_at)
  values (p_club_id, v_token, v_label, coalesce(p_for_parents, false), coalesce(p_for_swimmers, false),
          coalesce(p_for_coaches, false), v_user,
          case when p_days is null then null else now() + make_interval(days => p_days) end);

  perform public.write_audit(p_club_id, 'join_link_made',
    jsonb_build_object('days', p_days, 'parents', coalesce(p_for_parents, false),
                       'swimmers', coalesce(p_for_swimmers, false),
                       'coaches', coalesce(p_for_coaches, false)));
  return v_token;
end;
$$;

-- Stops one link. People who already sent a request keep it.
drop function if exists public.turn_off_join_link(uuid);
create function public.turn_off_join_link(p_link_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.club_join_links where id = p_link_id;
  if v_club is null or not public.can_share_join_link(v_club) then
    raise exception 'Only the head coach or a Secretary can turn off a join link.' using errcode = '42501';
  end if;
  update public.club_join_links set turned_off_at = now()
   where id = p_link_id and turned_off_at is null;
  perform public.write_audit(v_club, 'join_link_turned_off', jsonb_build_object('link_id', p_link_id));
end;
$$;

-- The working link for a token (helper for the functions below).
create or replace function public.live_join_link(p_token text)
returns public.club_join_links language sql stable security definer set search_path = public as $$
  select l.* from public.club_join_links l
    join public.clubs c on c.id = l.club_id
   where l.token = upper(regexp_replace(coalesce(p_token, ''), '[^A-Za-z0-9]', '', 'g'))
     and public.join_link_is_live(l)
     and c.status = 'approved'
$$;

-- What a link is for: the club's name and who may use it, so the
-- sign-in screen can say "You're joining Xavier School Swim Club".
-- Nothing for a wrong, old or turned-off link. Works before signing in
-- (it only shows the club's name).
drop function if exists public.join_link_details(text);
create function public.join_link_details(p_token text)
returns table (club_id uuid, club_name text, school_name text,
               for_parents boolean, for_swimmers boolean, for_coaches boolean)
language sql stable security definer set search_path = public as $$
  select c.id, c.name, s.name, l.for_parents, l.for_swimmers, l.for_coaches
    from public.live_join_link(p_token) l
    join public.clubs c on c.id = l.club_id
    left join public.schools s on s.id = c.school_id
   where l.id is not null
$$;

-- ---------- Asking with a join link ----------------------------------

-- Same as "Find my child's club", but remembers which link was used.
create or replace function public.request_link_with_join(
  p_token text, p_swimmer_id uuid, p_birth_date date, p_role text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_link public.club_join_links;
  v_answer jsonb;
begin
  v_link := public.live_join_link(p_token);
  if v_link.id is null then
    raise exception 'This join link has stopped working. Ask your coach for the new one.';
  end if;
  if (p_role = 'parent' and not v_link.for_parents) or (p_role = 'swimmer' and not v_link.for_swimmers) then
    raise exception 'This link is not for %. Ask your coach for the right link.',
      case when p_role = 'parent' then 'parents' else 'swimmers' end;
  end if;
  if not exists (select 1 from public.swimmers where id = p_swimmer_id and club_id = v_link.club_id) then
    raise exception 'That swimmer isn''t in this club.';
  end if;
  v_answer := public.request_link(p_swimmer_id, p_birth_date, p_role);
  if v_answer->>'status' = 'sent' then
    update public.link_requests set join_link_id = v_link.id
     where user_id = v_user and swimmer_id = p_swimmer_id and status = 'pending';
  end if;
  return v_answer;
end;
$$;

-- "My child isn't on the list": asks the coaches to add a new swimmer.
-- Only with a working join link, so strangers can't fill a club's list.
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

-- A coach asks to join with a link that allows coaches. Only the head
-- coach is told, and only the head coach can approve.
-- Returns {"status": "sent"} or {"status": "already_sent"}.
create or replace function public.request_coach_join(p_token text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_link public.club_join_links;
  v_id uuid;
  v_asker text;
begin
  v_link := public.live_join_link(p_token);
  if v_link.id is null then
    raise exception 'This join link has stopped working. Ask the head coach for the new one.';
  end if;
  if not v_link.for_coaches then
    raise exception 'This link is not for coaches. Ask the head coach for a coach link.';
  end if;
  if exists (select 1 from public.club_members
              where club_id = v_link.club_id and user_id = v_user
                and role in ('head_coach', 'assistant_coach')) then
    raise exception 'You are already a coach in this club.';
  end if;
  if exists (select 1 from public.link_requests
              where club_id = v_link.club_id and user_id = v_user
                and role = 'assistant_coach' and status = 'pending') then
    return jsonb_build_object('status', 'already_sent');
  end if;
  if (select count(*) from public.link_requests where user_id = v_user and status = 'pending') >= 5 then
    raise exception 'You have 5 requests waiting. Wait for a coach to answer them first.';
  end if;

  insert into public.link_requests (club_id, swimmer_id, user_id, role, join_link_id)
  values (v_link.club_id, null, v_user, 'assistant_coach', v_link.id)
  returning id into v_id;

  select coalesce(nullif(trim(full_name), ''), email, 'Someone') into v_asker
    from public.profiles where id = v_user;
  insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
  select m.user_id, v_link.club_id, 'link_request',
         'Coach request',
         coalesce(v_asker, 'Someone') || ' asks to join as a coach. '
           || 'Approve or decline it on your home screen.',
         jsonb_build_object('request_id', v_id),
         'link_request:' || v_id
    from public.club_members m
   where m.club_id = v_link.club_id and m.role = 'head_coach' and m.user_id <> v_user;

  return jsonb_build_object('status', 'sent');
end;
$$;

-- ---------- Lists that now include new-swimmer and coach requests -----

create or replace function public.my_link_requests()
returns table (request_id uuid, club_name text, swimmer_name text, role text, status text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select r.id, c.name,
         coalesce(s.first_name || ' ' || s.last_name, r.new_first_name || ' ' || r.new_last_name, ''),
         r.role, r.status, r.created_at
    from public.link_requests r
    join public.clubs c on c.id = r.club_id
    left join public.swimmers s on s.id = r.swimmer_id
   where r.user_id = auth.uid()
     and (r.status = 'pending' or r.decided_at > now() - interval '30 days')
     and r.status <> 'cancelled'
   order by r.created_at desc
$$;

-- Adds is_new, new_birth_date and new_gender, so the coach can see
-- who would be added. (The return columns change, so drop it first.)
drop function if exists public.coach_link_requests();
create function public.coach_link_requests()
returns table (request_id uuid, club_id uuid, club_name text, swimmer_id uuid, swimmer_name text,
               role text, asker_name text, asker_email text, created_at timestamptz,
               is_new boolean, new_birth_date date, new_gender text)
language sql stable security definer set search_path = public as $$
  select r.id, r.club_id, c.name, r.swimmer_id,
         coalesce(s.first_name || ' ' || s.last_name, r.new_first_name || ' ' || r.new_last_name, ''),
         r.role, p.full_name, p.email, r.created_at,
         r.swimmer_id is null and r.role <> 'assistant_coach', r.new_birth_date, r.new_gender::text
    from public.link_requests r
    join public.clubs c on c.id = r.club_id
    left join public.swimmers s on s.id = r.swimmer_id
    left join public.profiles p on p.id = r.user_id
   where r.status = 'pending'
     and public.is_coach(r.club_id)
     -- Coach requests are for the head coach only.
     and (r.role <> 'assistant_coach' or public.is_head_coach(r.club_id))
   order by r.created_at
$$;

-- Approving a new-swimmer request adds the swimmer first (or uses one
-- with the same name and birthday, if a coach added them meanwhile),
-- then links the account as before.
create or replace function public.answer_link_request(p_request_id uuid, p_approve boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_req public.link_requests;
  v_swimmer public.swimmers;
  v_club public.clubs;
  v_swimmer_id uuid;
  v_name text;
begin
  select * into v_req from public.link_requests where id = p_request_id for update;
  if v_req.id is null or not public.is_coach(v_req.club_id) then
    raise exception 'Only a coach of this club can answer this request.' using errcode = '42501';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'This request was already answered.';
  end if;
  if v_req.role = 'assistant_coach' and not public.is_head_coach(v_req.club_id) then
    raise exception 'Only the head coach can answer a coach request.' using errcode = '42501';
  end if;
  select * into v_club from public.clubs where id = v_req.club_id;
  v_swimmer_id := v_req.swimmer_id;
  v_name := coalesce(v_req.new_first_name || ' ' || v_req.new_last_name, '');

  if coalesce(p_approve, false) then
    if v_club.status <> 'approved' then
      raise exception 'Your club must be approved before families can join.';
    end if;

    if v_req.role = 'assistant_coach' then
      if not exists (select 1 from public.club_members
                      where club_id = v_club.id and user_id = v_req.user_id
                        and role in ('head_coach', 'assistant_coach')) then
        insert into public.club_members (club_id, user_id, role)
        values (v_club.id, v_req.user_id, 'assistant_coach');
      end if;
    elsif v_swimmer_id is null then
      select s.id into v_swimmer_id from public.swimmers s
       where s.club_id = v_club.id and s.status = 'active'
         and lower(trim(s.first_name)) = lower(v_req.new_first_name)
         and lower(trim(s.last_name)) = lower(v_req.new_last_name)
         and s.birth_date = v_req.new_birth_date
       limit 1;
      if v_swimmer_id is null then
        insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
        values (v_club.id, v_req.new_first_name, v_req.new_last_name,
                v_req.new_birth_date, v_req.new_gender)
        returning id into v_swimmer_id;
      end if;
      update public.link_requests set swimmer_id = v_swimmer_id where id = v_req.id;
    end if;
  end if;

  if coalesce(p_approve, false) and v_req.role <> 'assistant_coach' then
    select * into v_swimmer from public.swimmers where id = v_swimmer_id for update;
    v_name := v_swimmer.first_name || ' ' || v_swimmer.last_name;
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
  elsif not coalesce(p_approve, false) and v_swimmer_id is not null then
    select * into v_swimmer from public.swimmers where id = v_swimmer_id;
    v_name := v_swimmer.first_name || ' ' || v_swimmer.last_name;
  end if;

  update public.link_requests
     set status = case when coalesce(p_approve, false) then 'approved' else 'declined' end,
         decided_at = now(), decided_by = v_user
   where id = v_req.id;

  perform public.write_audit(v_club.id,
    case when coalesce(p_approve, false) then 'link_request_approved' else 'link_request_declined' end,
    jsonb_build_object('request_id', v_req.id, 'swimmer_id', v_swimmer_id,
                       'user_id', v_req.user_id, 'role', v_req.role,
                       'new_swimmer', v_req.swimmer_id is null and v_req.role <> 'assistant_coach'));

  -- The coaches' "please answer" alerts are no longer needed.
  delete from public.notifications where group_key = 'link_request:' || v_req.id;

  insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
  values (v_req.user_id, v_club.id, 'link_answer',
          case when coalesce(p_approve, false) then 'Request approved' else 'Request declined' end,
          case when coalesce(p_approve, false)
               then case when v_req.role = 'assistant_coach'
                         then v_club.name || ' added you as a coach.'
                         else v_club.name || ' linked you to ' || v_name || '.' end
               else v_club.name || ' declined your request. Ask your coach for an invite link if this is a mistake.'
          end,
          jsonb_build_object('request_id', v_req.id),
          'link_answer:' || v_req.id);
end;
$$;

-- ---------- Who can run what -----------------------------------------

revoke execute on function public.can_share_join_link(uuid) from public, anon;
revoke execute on function public.new_join_token() from public, anon, authenticated;
revoke execute on function public.join_link_is_live(public.club_join_links) from public, anon;
revoke execute on function public.list_join_links(uuid) from public, anon;
revoke execute on function public.make_join_link(uuid, boolean, boolean, boolean, integer, text) from public, anon;
revoke execute on function public.live_join_link(text) from public, anon, authenticated;
revoke execute on function public.request_coach_join(text) from public, anon;
revoke execute on function public.turn_off_join_link(uuid) from public, anon;
revoke execute on function public.join_link_details(text) from public;
revoke execute on function public.request_link_with_join(text, uuid, date, text) from public, anon;
revoke execute on function public.request_new_swimmer(text, text, text, date, text, text) from public, anon;
revoke execute on function public.my_link_requests() from public, anon;
revoke execute on function public.coach_link_requests() from public, anon;
revoke execute on function public.answer_link_request(uuid, boolean) from public, anon;
grant execute on function public.can_share_join_link(uuid) to authenticated;
grant execute on function public.join_link_is_live(public.club_join_links) to authenticated;
grant execute on function public.list_join_links(uuid) to authenticated;
grant execute on function public.make_join_link(uuid, boolean, boolean, boolean, integer, text) to authenticated;
grant execute on function public.request_coach_join(text) to authenticated;
grant execute on function public.turn_off_join_link(uuid) to authenticated;
grant execute on function public.join_link_details(text) to anon, authenticated;
grant execute on function public.request_link_with_join(text, uuid, date, text) to authenticated;
grant execute on function public.request_new_swimmer(text, text, text, date, text, text) to authenticated;
grant execute on function public.my_link_requests() to authenticated;
grant execute on function public.coach_link_requests() to authenticated;
grant execute on function public.answer_link_request(uuid, boolean) to authenticated;

-- ---------- Check ----------------------------------------------------
select case when exists (select 1 from pg_proc where proname = 'request_new_swimmer')
             and exists (select 1 from pg_class where relname = 'club_join_links' and relrowsecurity)
            then 'Club join links are ready' else 'Something is missing - send a screenshot to Claude' end as result;
