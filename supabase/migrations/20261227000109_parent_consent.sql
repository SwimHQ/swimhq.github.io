-- =====================================================================
-- SwimHQ update: parents agree once for each child
-- =====================================================================
-- Plain-English summary:
--   * A parent has to agree to the club keeping their child's records in
--     SwimHQ. This saves who agreed, for which child, and when.
--   * It works for parents who are already linked, and for new ones,
--     however they were linked (invite link, typed code, QR code, "Find my
--     child's club", or a coach).
--   * A parent who ticked it on the form that asks to be linked isn't
--     asked again once the link is made.
--   * Only swimmers under 18 are asked about: from 18 on it is up to the
--     swimmer, not the parent.
--   * A line is also kept in the club's history, so there is still a
--     record after the parent deletes their account.
--   * The table itself is closed to the app. Miguel can read it in
--     Supabase > Table Editor > parent_consents.
--
-- Safe to run more than once.
-- =====================================================================

create table if not exists public.parent_consents (
  parent_user_id uuid not null references auth.users (id) on delete cascade,
  swimmer_id     uuid not null references public.swimmers (id) on delete cascade,
  -- The privacy policy that was in force.
  policy_version text not null check (length(policy_version) between 1 and 40),
  agreed_at      timestamptz not null default now(),
  primary key (parent_user_id, swimmer_id)
);
create index if not exists parent_consents_swimmer_idx on public.parent_consents (swimmer_id);

alter table public.parent_consents enable row level security;
revoke all on public.parent_consents from anon, authenticated;

-- Ticked on the form, before the link is made.
alter table public.link_requests add column if not exists parent_agreed_at timestamptz;
alter table public.link_requests add column if not exists parent_agreed_version text;

-- Saves one yes (never called by the app). The first one stays.
create or replace function public.save_parent_consent(
  p_parent uuid, p_swimmer_id uuid, p_version text, p_agreed_at timestamptz)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.parent_consents (parent_user_id, swimmer_id, policy_version, agreed_at)
  values (p_parent, p_swimmer_id, p_version, p_agreed_at)
  on conflict (parent_user_id, swimmer_id) do nothing;
  if found then
    insert into public.audit_log (club_id, actor_id, action, details)
    select s.club_id, p_parent, 'parent_agreed',
           jsonb_build_object('swimmer_id', s.id, 'user_id', p_parent,
                              'policy_version', p_version, 'agreed_at', p_agreed_at)
      from public.swimmers s where s.id = p_swimmer_id;
  end if;
end;
$$;

-- The children (under 18) this parent still has to agree for.
create or replace function public.children_to_agree()
returns table (swimmer_id uuid, first_name text, last_name text, club_name text)
language sql stable security definer set search_path = public as $$
  select s.id, s.first_name, s.last_name, c.name
    from public.parent_links l
    join public.swimmers s on s.id = l.swimmer_id
    join public.clubs c on c.id = s.club_id
   where l.parent_user_id = auth.uid()
     and s.birth_date > public.club_today(s.club_id) - interval '18 years'
     and not exists (select 1 from public.parent_consents p
                      where p.parent_user_id = l.parent_user_id and p.swimmer_id = s.id)
   order by s.last_name, s.first_name, c.name
$$;

-- The parent ticked these children and pressed Agree.
create or replace function public.agree_for_children(p_swimmer_ids uuid[], p_version text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_id uuid;
begin
  for v_id in select distinct unnest(p_swimmer_ids) loop
    if not exists (select 1 from public.parent_links
                    where parent_user_id = v_user and swimmer_id = v_id) then
      raise exception 'You are not linked to this swimmer.' using errcode = '42501';
    end if;
    perform public.save_parent_consent(v_user, v_id, p_version, now());
  end loop;
end;
$$;

-- Called right after the form with the tick was sent: notes the yes on that
-- request. If it was linked straight away, the yes counts now; if a coach
-- still has to approve, it counts from the moment they do.
create or replace function public.agree_on_link_request(p_version text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_req record;
begin
  -- Only the one just sent, so a tick for one child never counts for another.
  select id, swimmer_id into v_req from public.link_requests
   where user_id = v_user and role = 'parent' and status in ('pending', 'approved')
     and created_at > now() - interval '5 minutes'
   order by created_at desc limit 1;
  if v_req.id is null then return; end if;
  update public.link_requests
     set parent_agreed_at = now(), parent_agreed_version = p_version
   where id = v_req.id and parent_agreed_at is null;
  if exists (select 1 from public.parent_links
              where parent_user_id = v_user and swimmer_id = v_req.swimmer_id) then
    perform public.save_parent_consent(v_user, v_req.swimmer_id, p_version, now());
  end if;
end;
$$;

create or replace function public.parent_link_consent()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_req record;
begin
  select parent_agreed_at, parent_agreed_version into v_req from public.link_requests
   where user_id = new.parent_user_id and swimmer_id = new.swimmer_id
     and role = 'parent' and status in ('pending', 'approved')
     and parent_agreed_at is not null
   order by parent_agreed_at desc limit 1;
  if v_req.parent_agreed_at is not null then
    perform public.save_parent_consent(
      new.parent_user_id, new.swimmer_id, v_req.parent_agreed_version, v_req.parent_agreed_at);
  end if;
  return null;
end;
$$;
drop trigger if exists parent_link_consent on public.parent_links;
create trigger parent_link_consent after insert on public.parent_links
  for each row execute function public.parent_link_consent();

-- ---------- Who can run what -----------------------------------------

revoke execute on function public.save_parent_consent(uuid, uuid, text, timestamptz) from public, anon, authenticated;
revoke execute on function public.parent_link_consent() from public, anon, authenticated;
revoke execute on function public.children_to_agree() from public, anon;
revoke execute on function public.agree_for_children(uuid[], text) from public, anon;
revoke execute on function public.agree_on_link_request(text) from public, anon;
grant execute on function public.children_to_agree() to authenticated;
grant execute on function public.agree_for_children(uuid[], text) to authenticated;
grant execute on function public.agree_on_link_request(text) to authenticated;

-- Lets the app see the new functions right away.
notify pgrst, 'reload schema';

-- ---------- Check ----------------------------------------------------
-- Shows "Parent consent is ready" when everything above is in place.
select case when has_function_privilege('authenticated', 'public.children_to_agree()', 'execute')
             and has_function_privilege('authenticated', 'public.agree_for_children(uuid[], text)', 'execute')
             and has_function_privilege('authenticated', 'public.agree_on_link_request(text)', 'execute')
             and not has_table_privilege('authenticated', 'public.parent_consents', 'select')
             and exists (select 1 from pg_trigger where tgname = 'parent_link_consent')
            then 'Parent consent is ready' else 'Something is missing - send a screenshot to Claude' end as result;
