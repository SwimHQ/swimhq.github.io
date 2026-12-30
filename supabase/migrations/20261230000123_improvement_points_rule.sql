-- =====================================================================
-- SwimHQ update: each club decides how improvement points are counted
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can choose between:
--       1. Seconds dropped: how many seconds a swimmer has to drop for 1
--          point, set for each distance.
--       2. Percent faster: 1 point for every 1% faster.
--   * Until they do, the club keeps the SwimHQ formula it has now: 0.5 s
--     in a 50, 1 s in a 100, 2 s in a 200, 4 s in a 400, 8 s in an 800
--     and 15 s in a 1500. Nobody's points change by running this.
--   * Everyone in the club can read the rule. Nobody outside it can.
--
-- Run this once in the Supabase SQL Editor, after the file ending in
-- most_improved_leaves_out_groups.sql. Running it again is safe. It is
-- all or nothing: if any line fails, nothing changes.
-- (If you ever run saved_club_lists.sql or
-- most_improved_leaves_out_groups.sql again, run this one after it.)
-- =====================================================================

begin;

-- No row = the club uses the SwimHQ formula.
create table if not exists public.club_improvement_rules (
  club_id    uuid primary key references public.clubs (id) on delete cascade,
  method     text not null check (method in ('seconds', 'percent')),
  -- Seconds to drop for 1 point, by distance: {"50": 0.5, "100": 1, ...}
  seconds    jsonb not null default '{}',
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null
);

alter table public.club_improvement_rules enable row level security;

drop policy if exists "Club members read the points rule" on public.club_improvement_rules;
create policy "Club members read the points rule" on public.club_improvement_rules
  for select to authenticated using (
    public.is_club_member(club_id) or public.is_superadmin()
  );

-- Reading goes through the rule above; changes only through
-- set_improvement_rule() below.
revoke all on public.club_improvement_rules from public, anon, authenticated;
grant select on public.club_improvement_rules to authenticated;

-- Saves the club's own rule or (with null) goes back to the SwimHQ one.
create or replace function public.set_improvement_rule(p_club_id uuid, p_method text, p_seconds jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_distance text;
  v_seconds jsonb := '{}';
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change how points are counted.' using errcode = '42501';
  end if;

  if p_method is null then
    delete from public.club_improvement_rules where club_id = p_club_id;
  else
    if p_method not in ('seconds', 'percent') then
      raise exception 'Choose seconds dropped or percent faster.';
    end if;
    if p_method = 'seconds' then
      foreach v_distance in array array['50', '100', '200', '400', '800', '1500'] loop
        if jsonb_typeof(p_seconds->v_distance) is distinct from 'number'
           or not round((p_seconds->>v_distance)::numeric, 2) between 0.01 and 100 then
          raise exception 'The seconds for every distance must be from 0.01 to 100.';
        end if;
        v_seconds := v_seconds
          || jsonb_build_object(v_distance, round((p_seconds->>v_distance)::numeric, 2));
      end loop;
    end if;
    insert into public.club_improvement_rules (club_id, method, seconds, updated_at, updated_by)
    values (p_club_id, p_method, v_seconds, now(), v_user)
    on conflict (club_id) do update
      set method = excluded.method, seconds = excluded.seconds,
          updated_at = now(), updated_by = v_user;
  end if;

  -- The saved Most improved lists of this club are out of date now.
  perform public.note_club_list_change(array[p_club_id], array['times']);
end;
$$;

revoke all on function public.set_improvement_rule(uuid, text, jsonb) from public, anon;
grant execute on function public.set_improvement_rule(uuid, text, jsonb) to authenticated;

-- Same list as before; only the sum for each swim follows the club's rule.
create or replace function public.work_out_season_improvement(p_club_id uuid, p_year integer, p_names boolean)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               points numeric, meets integer, improved_swims integer)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_method text;
  v_seconds jsonb;
begin
  select r.method, r.seconds into v_method, v_seconds
    from public.club_improvement_rules r where r.club_id = p_club_id;
  return query
  with swims as (
    -- Official times only: swim_results holds only coach-entered and
    -- uploaded times (parents' unofficial times are kept elsewhere).
    select r.swimmer_id, r.course, r.stroke, r.distance, r.time_cs, r.seed_cs,
           r.meet_name, r.swim_date
      from public.swim_results r
      join public.swimmers sw on sw.id = r.swimmer_id and sw.club_id = r.club_id
     where r.club_id = p_club_id
       and r.source in ('manual', 'import')
       and sw.status = 'active'
  ),
  season_swims as (
    select * from swims
     where swim_date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)
  ),
  totals as (
    select swimmer_id,
           coalesce(sum(event_points), 0) as points,
           count(distinct (meet_name, swim_date))::integer as meets,
           (count(*) filter (where event_points > 0))::integer as improved_swims
      from (
        -- Every swim (heats and finals each). No seed or slower = 0.
        -- The app does the same sum in lib/improvement_rule.dart.
        select x.*,
               case
                 when x.seed_cs is null or x.seed_cs <= x.time_cs then 0
                 when v_method = 'percent' then
                   round((x.seed_cs - x.time_cs) * 100::numeric / x.seed_cs, 2)
                 else
                   -- hundredths dropped / hundredths needed for 1 point;
                   -- without a number of its own: 1 s for every 100 m
                   round((x.seed_cs - x.time_cs)::numeric
                         / coalesce((v_seconds->>x.distance::text)::numeric * 100, x.distance), 2)
               end as event_points
          from season_swims x
      ) p
     group by swimmer_id
  ),
  ranked as (
    select t.*, sw.first_name, sw.last_name, sw.gender::text as gender, g.name as group_name,
           dense_rank() over (order by t.points desc)::integer as place
      from totals t
      join public.swimmers sw on sw.id = t.swimmer_id
      left join public.groups g on g.id = sw.current_group_id
     where t.points > 0
       -- groups left out of rankings (e.g. Alumni / Masters) aren't listed
       and not coalesce(g.left_out_of_attendance, false)
  )
  select r.place,
         case when p_names then r.swimmer_id end,
         case when p_names then trim(r.first_name) || ' ' || trim(r.last_name) end,
         case when p_names then r.group_name end,
         r.gender,
         r.points, r.meets, r.improved_swims
    from ranked r
   order by r.place, case when p_names then r.last_name end, case when p_names then r.first_name end,
            r.swimmer_id;
end;
$$;

revoke execute on function public.work_out_season_improvement(uuid, integer, boolean) from public, anon, authenticated;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.set_improvement_rule(uuid, text, jsonb)', 'execute')
             and not has_function_privilege('anon', 'public.set_improvement_rule(uuid, text, jsonb)', 'execute')
             and not has_table_privilege('authenticated', 'public.club_improvement_rules', 'insert')
             and pg_get_functiondef('public.work_out_season_improvement(uuid, integer, boolean)'::regprocedure)
                 like '%club_improvement_rules%'
            then 'Clubs can now choose how improvement points are counted'
            else 'Something is missing - send a screenshot to Claude' end as result;
