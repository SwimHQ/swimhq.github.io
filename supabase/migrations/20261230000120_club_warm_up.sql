-- =====================================================================
-- SwimHQ update: each club writes its own pre-swim warm-up
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can change the
--     "Pre-swim warm-up" page: its parts, moves, minutes and notes.
--   * Until they do, the club keeps the SwimHQ warm-up it has now. They
--     can go back to that one at any time.
--   * Everyone in the club can read it. Nobody outside the club can.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- No row = the club uses the SwimHQ warm-up that is built into the app.
create table if not exists public.club_warm_ups (
  club_id    uuid primary key references public.clubs (id) on delete cascade,
  content    jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null
);

alter table public.club_warm_ups enable row level security;

drop policy if exists "Club members read the warm-up" on public.club_warm_ups;
create policy "Club members read the warm-up" on public.club_warm_ups
  for select to authenticated using (
    public.is_club_member(club_id) or public.is_superadmin()
  );

-- Reading goes through the rule above; changes only through
-- set_club_warm_up() below.
revoke all on public.club_warm_ups from public, anon, authenticated;
grant select on public.club_warm_ups to authenticated;

-- Is this a text of 1 to p_max letters?
create or replace function public.is_short_text(p_value jsonb, p_max integer)
returns boolean language sql immutable set search_path = public as $$
  select coalesce(jsonb_typeof(p_value) = 'string'
                  and length(trim(p_value #>> '{}')) between 1 and p_max, false)
$$;

-- Is this a whole number from 1 to 120?
create or replace function public.is_warm_up_minutes(p_value jsonb)
returns boolean language sql immutable set search_path = public as $$
  select coalesce(jsonb_typeof(p_value) = 'number'
                  and p_value #>> '{}' ~ '^[0-9]{1,3}$'
                  and (p_value #>> '{}')::integer between 1 and 120, false)
$$;

-- Saves the club's own warm-up or (with null) goes back to the SwimHQ one.
create or replace function public.set_club_warm_up(p_club_id uuid, p_content jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_part jsonb;
  v_item jsonb;
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change the warm-up.' using errcode = '42501';
  end if;
  if p_content is null or jsonb_typeof(p_content) = 'null' then
    delete from public.club_warm_ups where club_id = p_club_id;
    return;
  end if;

  if jsonb_typeof(p_content) <> 'object' or length(p_content::text) > 40000 then
    raise exception 'This warm-up is too long to save.';
  end if;
  if not public.is_short_text(p_content->'title', 60) then
    raise exception 'Give the warm-up a name.';
  end if;
  if not public.is_short_text(p_content->'safety', 400) then
    raise exception 'Write a safety line.';
  end if;
  if not public.is_warm_up_minutes(p_content->'short_minutes') then
    raise exception 'The minutes must be from 1 to 120.';
  end if;
  if jsonb_typeof(p_content->'parts') is distinct from 'array'
     or jsonb_array_length(p_content->'parts') not between 1 and 12 then
    raise exception 'A warm-up needs 1 to 12 parts.';
  end if;
  for v_part in select * from jsonb_array_elements(p_content->'parts') loop
    if jsonb_typeof(v_part) <> 'object'
       or not public.is_short_text(v_part->'title', 60) then
      raise exception 'Every part needs a name.';
    end if;
    if not public.is_warm_up_minutes(v_part->'minutes') then
      raise exception 'The minutes must be from 1 to 120.';
    end if;
    if jsonb_typeof(v_part->'moves') is distinct from 'array'
       or jsonb_array_length(v_part->'moves') not between 1 and 30 then
      raise exception 'Every part needs 1 to 30 moves.';
    end if;
    for v_item in select * from jsonb_array_elements(v_part->'moves') loop
      if jsonb_typeof(v_item) <> 'object'
         or not public.is_short_text(v_item->'name', 120)
         or not public.is_short_text(v_item->'amount', 40)
         or jsonb_typeof(v_item->'short') is distinct from 'boolean' then
        raise exception 'Every move needs a name and how much to do.';
      end if;
    end loop;
  end loop;
  if jsonb_typeof(p_content->'notes') is distinct from 'array'
     or jsonb_array_length(p_content->'notes') > 12 then
    raise exception 'A warm-up can have up to 12 notes.';
  end if;
  for v_item in select * from jsonb_array_elements(p_content->'notes') loop
    if jsonb_typeof(v_item) <> 'object'
       or not public.is_short_text(v_item->'when', 60)
       or not public.is_short_text(v_item->'do', 160) then
      raise exception 'Every note needs both of its boxes filled in.';
    end if;
  end loop;

  insert into public.club_warm_ups (club_id, content, updated_at, updated_by)
  values (p_club_id, p_content, now(), v_user)
  on conflict (club_id) do update
    set content = excluded.content, updated_at = now(), updated_by = v_user;
end;
$$;

revoke all on function public.is_short_text(jsonb, integer) from public, anon, authenticated;
revoke all on function public.is_warm_up_minutes(jsonb) from public, anon, authenticated;
revoke all on function public.set_club_warm_up(uuid, jsonb) from public, anon;
grant execute on function public.set_club_warm_up(uuid, jsonb) to authenticated;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.set_club_warm_up(uuid, jsonb)', 'execute')
             and not has_function_privilege('anon', 'public.set_club_warm_up(uuid, jsonb)', 'execute')
             and not has_table_privilege('authenticated', 'public.club_warm_ups', 'insert')
            then 'Clubs can now write their own warm-up'
            else 'Something is missing - send a screenshot to Claude' end as result;
