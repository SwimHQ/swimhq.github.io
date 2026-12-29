-- =====================================================================
-- SwimHQ update: turn the Saturday playday game on or off
-- =====================================================================
-- Plain-English summary:
--   * The head coach, and coaches who can create groups, can turn the
--     Saturday playday game off, and on again.
--   * While it is off, swimmers don't see the race or the Saturday wording.
--   * Nothing is deleted: the teams, their goals and the "Trains with
--     another club" list are still there when it is turned on again.
--   * The game starts out on, as it is now.
--
--   No marks are changed. Every rule is checked on the server.
-- Run saturday_playday.sql before this one, and don't run that one again
-- after it. Run this once in the Supabase SQL Editor. Running it again is
-- safe. It is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- The clubs that turned the game off. Only used by the functions below.
create table if not exists public.playday_off (
  club_id     uuid primary key references public.clubs (id) on delete cascade,
  turned_off  timestamptz not null default now()
);
alter table public.playday_off enable row level security;
revoke all on public.playday_off from public, anon, authenticated;

create or replace function public.playday_is_on(p_club_id uuid)
returns boolean language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  return not exists (select 1 from public.playday_off o where o.club_id = p_club_id);
end;
$$;

create or replace function public.set_playday_on(p_club_id uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_groups(p_club_id) then
    raise exception 'Only the head coach, or coaches who can create groups, can change this.' using errcode = '42501';
  end if;
  if p_on is null then
    raise exception 'Choose on or off.';
  elsif p_on then
    delete from public.playday_off where club_id = p_club_id;
  else
    insert into public.playday_off (club_id) values (p_club_id) on conflict (club_id) do nothing;
  end if;
end;
$$;

-- The same as in saturday_playday.sql, but with no row while the game is off.
create or replace function public.swimmer_playday(p_swimmer_id uuid)
returns table (
  team_id uuid, group_ids uuid[], group_names text[], goal integer, always_fun boolean,
  percent integer, is_final boolean, is_playday boolean, saturday date, saturday_group_ids uuid[],
  is_own boolean
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_club uuid;
  v_team uuid;
  v_fun boolean;
begin
  perform public.require_signed_in();
  select s.club_id, t.id, t.always_fun into v_club, v_team, v_fun
    from public.swimmers s
    join public.playday_team_groups tg on tg.group_id = s.current_group_id
    join public.playday_teams t on t.id = tg.team_id
   where s.id = p_swimmer_id and s.status = 'active'
     and not exists (select 1 from public.playday_off o where o.club_id = s.club_id)
     and (public.is_self_or_parent_of(s.id) or public.is_coach(s.club_id) or public.is_superadmin());
  if v_team is null then
    return;
  end if;
  return query
  select w.*, w.team_id = v_team
    from public.work_out_playday(v_club, case when v_fun then v_team end) w
   where w.team_id = v_team or not w.always_fun
   order by w.team_id = v_team desc, w.group_names;
end;
$$;

revoke execute on function public.playday_is_on(uuid) from public, anon;
revoke execute on function public.set_playday_on(uuid, boolean) from public, anon;
revoke execute on function public.swimmer_playday(uuid) from public, anon;
grant execute on function public.playday_is_on(uuid) to authenticated;
grant execute on function public.set_playday_on(uuid, boolean) to authenticated;
grant execute on function public.swimmer_playday(uuid) to authenticated;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.set_playday_on(uuid, boolean)', 'execute')
             and not has_function_privilege('anon', 'public.set_playday_on(uuid, boolean)', 'execute')
             and not has_table_privilege('authenticated', 'public.playday_off', 'select')
            then 'The on/off switch for the Saturday playday game is ready'
            else 'Something is missing - send a screenshot to Claude' end as result;
