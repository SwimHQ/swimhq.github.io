-- =====================================================================
-- SwimHQ update: type the swimmer's name to join (no more name list)
-- =====================================================================
-- Plain-English summary:
--   * "Find my child's club" and the club QR code no longer show a list
--     of the club's swimmers. Parents and swimmers type the first name,
--     last name and birthday instead.
--   * All three have to match. If they don't, the answer doesn't say
--     which one was wrong, and it counts as one of the 5 tries a day.
--   * Capitals, accents, dashes and "Jr" don't matter, and "Ana" also
--     finds "Ana Maria". If two swimmers fit, the full first name is
--     needed.
--   * What happens after a match is the same as before: a coach approves,
--     or the QR code links right away when the last name and email check
--     out.
--   * With the QR code, someone unsure of the birthday can still ask the
--     head coach.
--   * The function that listed the names is closed to the app.
--
--   Everything is checked on the server. Safe to run more than once.
--   Publish the new app first, then run this in the Supabase SQL Editor.
--   (Running easier_parent_links.sql again opens the old name list, so
--   run this one again after it.)
-- =====================================================================

-- ---------- Finding the swimmer (never called by the app) ------------

-- A last name without accents, spaces or an ending like "Jr".
create or replace function public.last_name_key(p_name text)
returns text language sql immutable set search_path = public as $$
  select replace(regexp_replace(public.plain_name(p_name), ' (jr|sr|ii|iii|iv)$', ''), ' ', '')
$$;

-- The one active swimmer in the club with this name (and birthday, unless
-- it is null). An exact first name wins over a partly matching one. Null
-- when nobody fits, or when more than one does.
create or replace function public.swimmer_by_name(
  p_club_id uuid, p_first_name text, p_last_name text, p_birth_date date)
returns uuid language sql stable security definer set search_path = public as $$
  with typed as (
    select public.plain_name(p_first_name) as f, public.last_name_key(p_last_name) as l
  ), found as (
    select s.id,
           replace(public.plain_name(s.first_name), ' ', '') = replace(t.f, ' ', '') as exact
      from public.swimmers s, typed t
     where s.club_id = p_club_id and s.status = 'active'
       and (p_birth_date is null or s.birth_date = p_birth_date)
       and t.f <> '' and t.l <> ''
       and public.last_name_key(s.last_name) = t.l
       and public.plain_name(s.first_name) <> ''
       and (replace(public.plain_name(s.first_name), ' ', '') = replace(t.f, ' ', '')
            or public.plain_name(s.first_name) like t.f || ' %'
            or t.f like public.plain_name(s.first_name) || ' %')
  ), best as (
    select id from found where exact or not exists (select 1 from found where exact)
  )
  select case when count(*) = 1 then min(id::text)::uuid end from best
$$;

-- ---------- Asking to be linked --------------------------------------

-- With p_token (a club QR code / join link) the club is the link's club;
-- without it, p_club_id says which. Returns what request_link() and
-- request_link_with_join() return, or
--   {"status": "no_match", "tries_left": n}
create or replace function public.request_link_by_name(
  p_club_id uuid, p_first_name text, p_last_name text, p_birth_date date,
  p_role text, p_token text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_club uuid := p_club_id;
  v_swimmer uuid;
begin
  if p_role is null or p_role not in ('parent', 'swimmer') then
    raise exception 'Choose whether you are the parent or the swimmer.';
  end if;
  if p_token is not null then
    select club_id into v_club from public.live_join_link(p_token);
    if v_club is null then
      raise exception 'This join link has stopped working. Ask your coach for the new one.';
    end if;
  elsif not exists (select 1 from public.clubs where id = v_club and status = 'approved') then
    raise exception 'This club can''t take requests right now.';
  end if;
  if public.plain_name(p_first_name) = '' or public.plain_name(p_last_name) = '' then
    raise exception 'Type the swimmer''s first and last name.';
  end if;
  if p_birth_date is null then
    raise exception 'Enter the swimmer''s birthday.';
  end if;

  -- One try at a time, so the daily limit can't be dodged by sending many
  -- at once.
  perform pg_advisory_xact_lock(hashtextextended('link_try:' || v_user, 0));
  if public.link_tries_left(v_user) = 0 then
    raise exception 'You have no tries left today. Try again tomorrow, or ask your coach for an invite link.';
  end if;

  v_swimmer := public.swimmer_by_name(v_club, p_first_name, p_last_name, p_birth_date);
  if v_swimmer is null then
    insert into public.link_attempts (user_id) values (v_user);
    return jsonb_build_object('status', 'no_match', 'tries_left', public.link_tries_left(v_user));
  end if;

  if p_token is not null then
    return public.request_link_with_join(p_token, v_swimmer, p_birth_date, p_role);
  end if;
  return public.request_link(v_swimmer, p_birth_date, p_role);
end;
$$;

-- "Not sure of the birthday?" (QR code / join link only): the head coach
-- checks. Returns what ask_head_coach_to_link() returns, or
--   {"status": "not_found"}
create or replace function public.ask_head_coach_by_name(
  p_token text, p_first_name text, p_last_name text, p_role text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_club uuid;
  v_swimmer uuid;
begin
  select club_id into v_club from public.live_join_link(p_token);
  if v_club is null then
    raise exception 'This join link has stopped working. Ask your coach for the new one.';
  end if;
  if public.plain_name(p_first_name) = '' or public.plain_name(p_last_name) = '' then
    raise exception 'Type the swimmer''s first and last name.';
  end if;

  -- Still works after the 5 birthday tries, but not for guessing names.
  perform pg_advisory_xact_lock(hashtextextended('link_try:' || v_user, 0));
  if (select count(*) from public.link_attempts
       where user_id = v_user and created_at > now() - interval '24 hours') >= 10 then
    raise exception 'You have no tries left today. Try again tomorrow, or ask your coach for an invite link.';
  end if;

  v_swimmer := public.swimmer_by_name(v_club, p_first_name, p_last_name, null);
  if v_swimmer is null then
    insert into public.link_attempts (user_id) values (v_user);
    return jsonb_build_object('status', 'not_found');
  end if;
  return public.ask_head_coach_to_link(p_token, v_swimmer, p_role);
end;
$$;

-- ---------- Who can run what -----------------------------------------

-- The old name list: closed.
revoke execute on function public.club_swimmer_names(uuid) from public, anon, authenticated;

revoke execute on function public.last_name_key(text) from public, anon, authenticated;
revoke execute on function public.swimmer_by_name(uuid, text, text, date) from public, anon, authenticated;
revoke execute on function public.request_link_by_name(uuid, text, text, date, text, text) from public, anon;
revoke execute on function public.ask_head_coach_by_name(text, text, text, text) from public, anon;
grant execute on function public.request_link_by_name(uuid, text, text, date, text, text) to authenticated;
grant execute on function public.ask_head_coach_by_name(text, text, text, text) to authenticated;

-- Lets the app see the new functions right away.
notify pgrst, 'reload schema';

-- ---------- Check ----------------------------------------------------
-- Shows "Joining by name is ready" when everything above is in place.
select case when has_function_privilege('authenticated', 'public.request_link_by_name(uuid, text, text, date, text, text)', 'execute')
             and has_function_privilege('authenticated', 'public.ask_head_coach_by_name(text, text, text, text)', 'execute')
             and not has_function_privilege('authenticated', 'public.club_swimmer_names(uuid)', 'execute')
            then 'Joining by name is ready' else 'Something is missing - send a screenshot to Claude' end as result;
