-- =====================================================================
-- SwimHQ update: the coaches' training plan
-- =====================================================================
-- Plain-English summary:
--   * A club can keep its training plan in SwimHQ: for each group and each
--     day, the focus (such as Technique), the metres and the goal.
--   * The head coach uploads a plan. Any coach can change one day, put it
--     back, and write down what the group really swam.
--   * ONLY COACHES can see any of it. Swimmers and parents can't, not even
--     by asking the database directly.
--   * Uploading a new plan replaces its days from today on. Days that are
--     over, and the metres already written down, stay.
--
-- Nothing that is already in SwimHQ changes.
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- ---------- 1. The plan ------------------------------------------------

-- One group's plan for one day. The metres are empty on meet days, and a
-- range (from and to differ) when the plan gives one.
create table if not exists public.training_plan_days (
  group_id     uuid not null,
  club_id      uuid not null,
  day          date not null,
  focus        text not null check (char_length(focus) between 1 and 60),
  metres_from  integer check (metres_from between 0 and 50000),
  metres_to    integer check (metres_to between 0 and 50000),
  optional     boolean not null default false,
  goal         text not null default '' check (char_length(goal) <= 500),
  easy_week    boolean not null default false,
  -- What the uploaded plan said, once a coach changed the day.
  before       jsonb,
  changed_by   uuid references auth.users (id) on delete set null,
  changed_at   timestamptz,
  primary key (group_id, day),
  foreign key (group_id, club_id) references public.groups (id, club_id) on delete cascade,
  check ((metres_from is null) = (metres_to is null)),
  check (metres_to >= metres_from)
);
create index if not exists training_plan_days_club_idx on public.training_plan_days (club_id, day);

-- A note for the whole week, such as the meet that week.
create table if not exists public.training_plan_weeks (
  club_id  uuid not null references public.clubs (id) on delete cascade,
  monday   date not null check (extract(isodow from monday) = 1),
  note     text not null check (char_length(note) between 1 and 300),
  primary key (club_id, monday)
);

-- What a group really swam on a day. From and to are the same number,
-- unless the coach said "as planned" and the plan gives a range.
create table if not exists public.training_swum (
  group_id     uuid not null,
  club_id      uuid not null,
  day          date not null,
  metres_from  integer not null check (metres_from between 0 and 50000),
  metres_to    integer not null check (metres_to between 0 and 50000),
  note         text check (char_length(note) <= 300),
  saved_by     uuid references auth.users (id) on delete set null,
  saved_at     timestamptz not null default now(),
  primary key (group_id, day),
  foreign key (group_id, club_id) references public.groups (id, club_id) on delete cascade,
  check (metres_to >= metres_from)
);
create index if not exists training_swum_club_idx on public.training_swum (club_id, day);

-- ---------- 2. Only coaches read it ------------------------------------

alter table public.training_plan_days enable row level security;
alter table public.training_plan_weeks enable row level security;
alter table public.training_swum enable row level security;

drop policy if exists "Only coaches read the training plan" on public.training_plan_days;
create policy "Only coaches read the training plan" on public.training_plan_days
  for select to authenticated using (
    club_id in (select public.my_coach_club_ids()) or (select public.is_superadmin()));
drop policy if exists "Only coaches read the week notes" on public.training_plan_weeks;
create policy "Only coaches read the week notes" on public.training_plan_weeks
  for select to authenticated using (
    club_id in (select public.my_coach_club_ids()) or (select public.is_superadmin()));
drop policy if exists "Only coaches read what was swum" on public.training_swum;
create policy "Only coaches read what was swum" on public.training_swum
  for select to authenticated using (
    club_id in (select public.my_coach_club_ids()) or (select public.is_superadmin()));

-- Reading goes through the rules above; changes only through the
-- functions below.
revoke all on public.training_plan_days from public, anon, authenticated;
revoke all on public.training_plan_weeks from public, anon, authenticated;
revoke all on public.training_swum from public, anon, authenticated;
grant select on public.training_plan_days to authenticated;
grant select on public.training_plan_weeks to authenticated;
grant select on public.training_swum to authenticated;

-- The plan's first and last day, for "Week 1 of 26". Empty without a plan,
-- and for anyone who isn't a coach (the rules above apply here too).
create or replace function public.training_plan_span(p_club_id uuid)
returns table (first_day date, last_day date)
language sql stable security invoker set search_path = public as $$
  select min(day), max(day) from public.training_plan_days where club_id = p_club_id
$$;

-- ---------- 3. Changing it ---------------------------------------------

-- The group's club, if you coach it.
create or replace function public.require_plan_coach(p_group_id uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.groups where id = p_group_id;
  if v_club is null or not public.is_coach(v_club) then
    raise exception 'Only coaches can change the training plan.' using errcode = '42501';
  end if;
  return v_club;
end;
$$;

-- Saves an uploaded plan. p_days is a list of {group_id, day, focus,
-- metres_from, metres_to, optional, goal, easy_week}; p_weeks a list of
-- {monday, note}. From today until the plan's last day, what was there
-- before is replaced. Earlier days are only filled in where they are empty.
-- Returns how many days were saved.
create or replace function public.save_training_plan(p_club_id uuid, p_days jsonb, p_weeks jsonb default '[]')
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_from date;
  v_first date;
  v_last date;
  v_count integer;
begin
  perform public.require_signed_in();
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can upload the training plan.' using errcode = '42501';
  end if;
  if p_days is null or jsonb_typeof(p_days) <> 'array' or jsonb_array_length(p_days) = 0 then
    raise exception 'There are no days in this plan.';
  end if;
  if jsonb_array_length(p_days) > 10000 then
    raise exception 'This plan is too long. Please upload one season at a time.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_days) d
              where not exists (select 1 from public.groups g
                                 where g.id = (d ->> 'group_id')::uuid and g.club_id = p_club_id)) then
    raise exception 'Pick groups from this club.';
  end if;
  select min((d ->> 'day')::date), max((d ->> 'day')::date) into v_first, v_last
    from jsonb_array_elements(p_days) d;
  v_from := greatest(public.club_today(p_club_id), v_first);

  delete from public.training_plan_days
   where club_id = p_club_id and day between v_from and v_last;
  insert into public.training_plan_days
    (group_id, club_id, day, focus, metres_from, metres_to, optional, goal, easy_week)
  select (d ->> 'group_id')::uuid, p_club_id, (d ->> 'day')::date, btrim(d ->> 'focus'),
         (d ->> 'metres_from')::integer, (d ->> 'metres_to')::integer,
         coalesce((d ->> 'optional')::boolean, false), coalesce(btrim(d ->> 'goal'), ''),
         coalesce((d ->> 'easy_week')::boolean, false)
    from jsonb_array_elements(p_days) d
  on conflict (group_id, day) do nothing;
  get diagnostics v_count = row_count;

  delete from public.training_plan_weeks
   where club_id = p_club_id
     and monday between date_trunc('week', v_from)::date and v_last;
  insert into public.training_plan_weeks (club_id, monday, note)
  select p_club_id, (w ->> 'monday')::date, btrim(w ->> 'note')
    from jsonb_array_elements(coalesce(p_weeks, '[]')) w
   where btrim(w ->> 'note') <> ''
  on conflict (club_id, monday) do nothing;
  return v_count;
end;
$$;

-- Changes one group's day, or plans a day that had nothing. Remembers what
-- the uploaded plan said, so it can be put back.
create or replace function public.change_training_plan_day(
  p_group_id uuid, p_day date, p_focus text, p_metres_from integer, p_metres_to integer,
  p_optional boolean, p_goal text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid := public.require_plan_coach(p_group_id);
begin
  if p_day is null then
    raise exception 'Pick a day.';
  end if;
  if coalesce(btrim(p_focus), '') = '' then
    raise exception 'Write what the day is about, for example Technique.';
  end if;
  insert into public.training_plan_days as t
    (group_id, club_id, day, focus, metres_from, metres_to, optional, goal, changed_by, changed_at)
  values (p_group_id, v_club, p_day, btrim(p_focus), p_metres_from, coalesce(p_metres_to, p_metres_from),
          coalesce(p_optional, false), coalesce(btrim(p_goal), ''), auth.uid(), now())
  on conflict (group_id, day) do update
    set before = coalesce(t.before, case when t.changed_at is null then jsonb_build_object(
          'focus', t.focus, 'metres_from', t.metres_from, 'metres_to', t.metres_to,
          'optional', t.optional, 'goal', t.goal) end),
        focus = excluded.focus, metres_from = excluded.metres_from, metres_to = excluded.metres_to,
        optional = excluded.optional, goal = excluded.goal,
        changed_by = excluded.changed_by, changed_at = excluded.changed_at;
end;
$$;

-- Puts back what the uploaded plan said. A day a coach typed in themselves
-- is taken away.
create or replace function public.put_back_training_plan_day(p_group_id uuid, p_day date)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_plan_coach(p_group_id);
  delete from public.training_plan_days
   where group_id = p_group_id and day = p_day and before is null and changed_at is not null;
  update public.training_plan_days
     set focus = before ->> 'focus', metres_from = (before ->> 'metres_from')::integer,
         metres_to = (before ->> 'metres_to')::integer, optional = (before ->> 'optional')::boolean,
         goal = before ->> 'goal', before = null, changed_by = null, changed_at = null
   where group_id = p_group_id and day = p_day and before is not null;
end;
$$;

-- Writes down what a group swam. Without metres it is taken away again.
create or replace function public.save_training_swum(
  p_group_id uuid, p_day date, p_metres_from integer, p_metres_to integer default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid := public.require_plan_coach(p_group_id);
begin
  if p_metres_from is null then
    delete from public.training_swum where group_id = p_group_id and day = p_day;
    return;
  end if;
  if p_day is null or p_day > public.club_today(v_club) then
    raise exception 'This day has not happened yet.';
  end if;
  insert into public.training_swum (group_id, club_id, day, metres_from, metres_to, note, saved_by, saved_at)
  values (p_group_id, v_club, p_day, p_metres_from, coalesce(p_metres_to, p_metres_from),
          nullif(btrim(p_note), ''), auth.uid(), now())
  on conflict (group_id, day) do update
    set metres_from = excluded.metres_from, metres_to = excluded.metres_to, note = excluded.note,
        saved_by = excluded.saved_by, saved_at = excluded.saved_at;
end;
$$;

revoke execute on function public.training_plan_span(uuid) from public, anon;
revoke execute on function public.require_plan_coach(uuid) from public, anon, authenticated;
revoke execute on function public.save_training_plan(uuid, jsonb, jsonb) from public, anon;
revoke execute on function public.change_training_plan_day(uuid, date, text, integer, integer, boolean, text) from public, anon;
revoke execute on function public.put_back_training_plan_day(uuid, date) from public, anon;
revoke execute on function public.save_training_swum(uuid, date, integer, integer, text) from public, anon;
grant execute on function public.training_plan_span(uuid) to authenticated;
grant execute on function public.save_training_plan(uuid, jsonb, jsonb) to authenticated;
grant execute on function public.change_training_plan_day(uuid, date, text, integer, integer, boolean, text) to authenticated;
grant execute on function public.put_back_training_plan_day(uuid, date) to authenticated;
grant execute on function public.save_training_swum(uuid, date, integer, integer, text) to authenticated;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ===== Check: this should say the training plan is ready =====
select case when has_table_privilege('authenticated', 'public.training_plan_days', 'select')
             and not has_table_privilege('authenticated', 'public.training_plan_days', 'insert')
             and not has_table_privilege('anon', 'public.training_plan_days', 'select')
             and not has_table_privilege('anon', 'public.training_swum', 'select')
             and (select count(*) from pg_class
                   where oid in ('public.training_plan_days'::regclass, 'public.training_plan_weeks'::regclass,
                                 'public.training_swum'::regclass) and relrowsecurity) = 3
             and has_function_privilege('authenticated', 'public.save_training_plan(uuid, jsonb, jsonb)', 'execute')
            then 'The training plan is ready, for coaches only'
            else 'Something is missing. Please send a screenshot to Claude.' end as result;
