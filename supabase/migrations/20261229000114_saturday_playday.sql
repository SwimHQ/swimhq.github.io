-- =====================================================================
-- SwimHQ update: Saturday relay / playday game
-- =====================================================================
-- Plain-English summary:
--   * Coaches can put groups together (for example two groups as a pair)
--     and pick a goal, normally 60%. The attendance of everyone in those
--     groups from Monday to Friday is added up into one percentage. If it
--     reaches the goal, their Saturday is a relay / playday. If not, it is
--     a regular training day.
--   * A group can also be set to "always fun": every Saturday is a fun one.
--   * Attendance counts the same way as everywhere else: Present and
--     Competition = 1, Late / Early-Up / Did not finish = half, Excused is
--     left out, extra sessions count half and only if they came.
--   * Coaches can mark a swimmer as "trains with another club". They stay
--     in their group and keep their own attendance, but they don't count
--     in the game. Only coaches can see who is marked.
--   * Swimmers and parents see the race between the teams: only each
--     team's total, never anyone else's marks.
--
--   No marks are changed. Every rule is checked on the server.
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- ---------- 1. Which groups play together ------------------------------

create table if not exists public.playday_teams (
  id          uuid primary key default gen_random_uuid(),
  club_id     uuid not null references public.clubs (id) on delete cascade,
  goal        integer not null default 60 check (goal between 1 and 100),
  always_fun  boolean not null default false,
  created_at  timestamptz not null default now(),
  unique (id, club_id)
);
create index if not exists playday_teams_club_idx on public.playday_teams (club_id);

-- A group plays in one team at most.
create table if not exists public.playday_team_groups (
  group_id  uuid primary key,
  team_id   uuid not null,
  club_id   uuid not null,
  foreign key (group_id, club_id) references public.groups (id, club_id) on delete cascade,
  foreign key (team_id, club_id) references public.playday_teams (id, club_id) on delete cascade
);
create index if not exists playday_team_groups_team_idx on public.playday_team_groups (team_id);

-- Swimmers who also train with another club.
create table if not exists public.training_elsewhere (
  swimmer_id  uuid primary key,
  club_id     uuid not null,
  marked_at   timestamptz not null default now(),
  marked_by   uuid references auth.users (id) on delete set null,
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists training_elsewhere_club_idx on public.training_elsewhere (club_id);

-- The teams are only read and changed through the functions below.
alter table public.playday_teams enable row level security;
alter table public.playday_team_groups enable row level security;
alter table public.training_elsewhere enable row level security;
revoke all on public.playday_teams from public, anon, authenticated;
revoke all on public.playday_team_groups from public, anon, authenticated;
revoke all on public.training_elsewhere from public, anon, authenticated;

-- Who trains elsewhere: coaches only (and admins who can see the club's
-- attendance summary, so that they see the same percentages).
grant select on public.training_elsewhere to authenticated;
drop policy if exists "Coaches see who trains elsewhere" on public.training_elsewhere;
create policy "Coaches see who trains elsewhere" on public.training_elsewhere
  for select to authenticated using (
    club_id in (select public.my_coach_club_ids())
    or club_id in (select public.my_view_only_club_ids())
    or (select public.is_superadmin())
  );

-- ---------- 2. This week's score ---------------------------------------

-- One line per team, for the week (Monday to Sunday) today is in. Doesn't
-- ask who you are, so the app can't call it: the functions below ask first.
create or replace function public.work_out_playday(p_club_id uuid, p_team_id uuid default null)
returns table (
  team_id      uuid,
  group_ids    uuid[],
  group_names  text[],
  goal         integer,
  always_fun   boolean,
  percent      integer,  -- rounded down, so 59.9 never looks like 60. Null: nothing marked yet
  is_final     boolean,  -- the week's score won't grow any more
  is_playday   boolean,  -- the goal is reached (or always fun)
  saturday     date,
  saturday_group_ids uuid[]  -- the groups with training that Saturday
)
language sql stable security definer set search_path = public as $$
  with days as (
    select d.today, date_trunc('week', d.today)::date as monday
      from (select public.club_today(p_club_id) as today) d
  ), teams as (
    select t.id, t.goal, t.always_fun,
           array_agg(g.id order by g.level desc, g.name) as group_ids,
           array_agg(g.name order by g.level desc, g.name) as group_names
      from public.playday_teams t
      join public.playday_team_groups tg on tg.team_id = t.id
      join public.groups g on g.id = tg.group_id and g.archived_at is null
     where t.club_id = p_club_id and (p_team_id is null or t.id = p_team_id)
     group by t.id
  )
  select t.id, t.group_ids, t.group_names, t.goal, t.always_fun,
         case when m.counted > 0 then floor(m.points * 100 / m.counted)::integer end,
         d.today >= d.monday + 5 or (m.counted > 0 and not w.waiting),
         t.always_fun or (m.counted > 0 and m.points * 100 >= t.goal * m.counted),
         d.monday + 5,
         array(select distinct s.group_id from public.sessions s
                where s.group_id = any (t.group_ids) and s.session_date = d.monday + 5
                  and s.status <> 'cancelled')
    from teams t
    cross join days d
    cross join lateral (
      select coalesce(sum(case when x.is_extra then 0.5 else 1 end), 0) as counted,
             coalesce(sum(case when x.is_extra then 0.5
                               when a.status::text in ('present', 'competition') then 1
                               when a.status::text in ('late', 'early_up', 'dnf') then 0.5
                               else 0 end), 0) as points
        from public.sessions s
        join public.attendance a on a.session_id = s.id
        left join public.weekly_sessions ws on ws.id = s.weekly_session_id
        cross join lateral (
          select public.is_extra_day(s.session_date, ws.selected_from, ws.selected_until) as is_extra) x
       where s.group_id = any (t.group_ids)
         and s.session_date between d.monday and least(d.monday + 4, d.today)
         and a.status <> 'excused'
         and (a.status <> 'absent' or not x.is_extra)
         and not exists (select 1 from public.training_elsewhere e where e.swimmer_id = a.swimmer_id)
    ) m
    cross join lateral (
      -- Is attendance still to be taken this week? (Competition marks are
      -- put in ahead of time for meets, so they don't mean it was taken.)
      select exists (
        select 1 from public.sessions s
         where s.group_id = any (t.group_ids)
           and s.session_date between d.monday and d.monday + 4
           and s.status <> 'cancelled'
           and not exists (select 1 from public.attendance a
                            where a.session_id = s.id and a.status::text <> 'competition')
      ) as waiting
    ) w
$$;
revoke execute on function public.work_out_playday(uuid, uuid) from public, anon, authenticated;

-- For a swimmer's own page: the race. Their own team (is_own) and the other
-- teams running against it, or only their own when it is always fun. No row
-- when their group isn't in the game.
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

-- For coaches: every team of the club.
create or replace function public.club_playday(p_club_id uuid)
returns table (
  team_id uuid, group_ids uuid[], group_names text[], goal integer, always_fun boolean,
  percent integer, is_final boolean, is_playday boolean, saturday date, saturday_group_ids uuid[]
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  return query select * from public.work_out_playday(p_club_id) w
    order by w.always_fun, w.group_names;
end;
$$;

-- ---------- 3. Setting it up -------------------------------------------

-- Adds a team, or changes one when p_team_id is given.
create or replace function public.save_playday_team(
  p_club_id uuid, p_team_id uuid, p_group_ids uuid[], p_goal integer, p_always_fun boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_team uuid := p_team_id;
  v_taken text;
begin
  perform public.require_signed_in();
  if not public.can_manage_groups(p_club_id) then
    raise exception 'Only the head coach, or coaches who can create groups, can change this.' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_group_ids), 0) = 0 then
    raise exception 'Pick at least one group.';
  end if;
  if p_goal is null or p_goal not between 1 and 100 then
    raise exception 'The goal must be from 1 to 100.';
  end if;
  if exists (select 1 from unnest(p_group_ids) x
              where not exists (select 1 from public.groups g where g.id = x and g.club_id = p_club_id)) then
    raise exception 'Pick groups from this club.';
  end if;
  select g.name into v_taken
    from public.playday_team_groups tg join public.groups g on g.id = tg.group_id
   where tg.group_id = any (p_group_ids) and tg.team_id is distinct from p_team_id
   order by g.name limit 1;
  if v_taken is not null then
    raise exception '% is already in the game. Change or remove that one first.', v_taken;
  end if;
  if v_team is null then
    insert into public.playday_teams (club_id, goal, always_fun)
    values (p_club_id, p_goal, coalesce(p_always_fun, false)) returning id into v_team;
  else
    update public.playday_teams set goal = p_goal, always_fun = coalesce(p_always_fun, false)
     where id = v_team and club_id = p_club_id;
    if not found then
      raise exception 'This was removed. Go back and try again.';
    end if;
    delete from public.playday_team_groups where team_id = v_team;
  end if;
  insert into public.playday_team_groups (group_id, team_id, club_id)
  select distinct x, v_team, p_club_id from unnest(p_group_ids) x;
  return v_team;
end;
$$;

create or replace function public.delete_playday_team(p_team_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.playday_teams where id = p_team_id;
  if v_club is null then
    return;
  end if;
  if not public.can_manage_groups(v_club) then
    raise exception 'Only the head coach, or coaches who can create groups, can change this.' using errcode = '42501';
  end if;
  delete from public.playday_teams where id = p_team_id;
end;
$$;

-- Any coach of the club can mark a swimmer, or take the mark off.
create or replace function public.set_training_elsewhere(p_swimmer_id uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id;
  if v_club is null or not public.is_coach(v_club) then
    raise exception 'Only coaches can change this.' using errcode = '42501';
  end if;
  if p_on then
    insert into public.training_elsewhere (swimmer_id, club_id, marked_by)
    values (p_swimmer_id, v_club, auth.uid())
    on conflict (swimmer_id) do nothing;
  else
    delete from public.training_elsewhere where swimmer_id = p_swimmer_id;
  end if;
end;
$$;

revoke execute on function public.swimmer_playday(uuid) from public, anon;
revoke execute on function public.club_playday(uuid) from public, anon;
revoke execute on function public.save_playday_team(uuid, uuid, uuid[], integer, boolean) from public, anon;
revoke execute on function public.delete_playday_team(uuid) from public, anon;
revoke execute on function public.set_training_elsewhere(uuid, boolean) from public, anon;
grant execute on function public.swimmer_playday(uuid) to authenticated;
grant execute on function public.club_playday(uuid) to authenticated;
grant execute on function public.save_playday_team(uuid, uuid, uuid[], integer, boolean) to authenticated;
grant execute on function public.delete_playday_team(uuid) to authenticated;
grant execute on function public.set_training_elsewhere(uuid, boolean) to authenticated;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.swimmer_playday(uuid)', 'execute')
             and has_function_privilege('authenticated', 'public.club_playday(uuid)', 'execute')
             and not has_function_privilege('authenticated', 'public.work_out_playday(uuid, uuid)', 'execute')
             and not has_table_privilege('authenticated', 'public.playday_teams', 'select')
             and not has_table_privilege('anon', 'public.training_elsewhere', 'select')
            then 'The Saturday playday game is ready'
            else 'Something is missing - send a screenshot to Claude' end as result;
