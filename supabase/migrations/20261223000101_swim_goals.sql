-- =====================================================================
-- SwimHQ update: my goals
-- =====================================================================
-- Plain-English summary:
--   * A swimmer, or a parent for their own child, sets a target time for
--     an event. The app shows how much is left to drop, and says so when
--     the target is reached.
--   * One goal per event and course. The target must be faster than the
--     swimmer's best time.
--   * The swimmer, their parents and the club's coaches can see goals.
--     Teammates can't.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create table if not exists public.swim_goals (
  swimmer_id  uuid not null,
  club_id     uuid not null,
  course      public.pool_course not null,
  stroke      public.swim_stroke not null,
  distance    integer not null,
  target_cs   integer not null check (target_cs > 0 and target_cs < 360000),
  -- The best time when the goal was set (empty = no time yet), so the app
  -- can show how far they have come.
  start_cs    integer,
  set_by      uuid references auth.users (id) on delete set null,
  set_at      timestamptz not null default now(),
  primary key (swimmer_id, course, stroke, distance),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade,
  constraint swim_goals_event_check check (public.is_swim_event(stroke, distance, course))
);

-- ---------- Privacy rules ---------------------------------------------

alter table public.swim_goals enable row level security;
drop policy if exists "Coaches and the family see goals" on public.swim_goals;
create policy "Coaches and the family see goals" on public.swim_goals
  for select to authenticated using (
    public.is_coach(club_id) or public.is_superadmin() or public.is_self_or_parent_of(swimmer_id));

-- Reading only. Every change goes through the functions below.
revoke all on public.swim_goals from anon;
revoke insert, update, delete on public.swim_goals from authenticated;
grant select on public.swim_goals to authenticated;

-- ---------- Setting and removing --------------------------------------

create or replace function public.save_swim_goal(
  p_swimmer_id uuid, p_course text, p_stroke text, p_distance integer, p_target_cs integer)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_best integer;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id and status = 'active';
  if v_club is null or not public.is_self_or_parent_of(p_swimmer_id) then
    raise exception 'Only the swimmer or their parent can set goals.' using errcode = '42501';
  end if;
  if not coalesce(public.is_swim_event(p_stroke::public.swim_stroke, p_distance, p_course::public.pool_course), false) then
    raise exception 'Pick an event.';
  end if;
  if p_target_cs is null or p_target_cs <= 0 or p_target_cs >= 360000 then
    raise exception 'Type a time, like 29.50 or 1:05.42.';
  end if;
  select min(time_cs) into v_best from public.swim_results
   where swimmer_id = p_swimmer_id and course = p_course::public.pool_course
     and stroke = p_stroke::public.swim_stroke and distance = p_distance;
  if p_target_cs >= v_best then
    raise exception 'Pick a time faster than the best time.';
  end if;

  insert into public.swim_goals as g (swimmer_id, club_id, course, stroke, distance, target_cs, start_cs, set_by)
  values (p_swimmer_id, v_club, p_course::public.pool_course, p_stroke::public.swim_stroke,
          p_distance, p_target_cs, v_best, auth.uid())
  on conflict (swimmer_id, course, stroke, distance) do update
    set target_cs = excluded.target_cs,
        -- A goal that was reached starts over from today's best.
        start_cs = case when g.start_cs is null or excluded.start_cs <= g.target_cs
                        then excluded.start_cs else g.start_cs end,
        set_by = excluded.set_by, set_at = now();
end;
$$;

create or replace function public.delete_swim_goal(
  p_swimmer_id uuid, p_course text, p_stroke text, p_distance integer)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.is_self_or_parent_of(p_swimmer_id) then
    raise exception 'Only the swimmer or their parent can remove goals.' using errcode = '42501';
  end if;
  delete from public.swim_goals
   where swimmer_id = p_swimmer_id and course = p_course::public.pool_course
     and stroke = p_stroke::public.swim_stroke and distance = p_distance;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.save_swim_goal(uuid, text, text, integer, integer) from public, anon;
revoke execute on function public.delete_swim_goal(uuid, text, text, integer) from public, anon;
grant execute on function public.save_swim_goal(uuid, text, text, integer, integer) to authenticated;
grant execute on function public.delete_swim_goal(uuid, text, text, integer) to authenticated;
