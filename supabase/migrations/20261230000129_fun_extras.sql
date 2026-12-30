-- =====================================================================
-- SwimHQ update: each club turns its fun extras on or off
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can turn off:
--       1. Fire streaks.
--       2. High fives for new best times.
--       3. Leaderboards for swimmers and parents. Coaches always see them.
--   * All three stay on until the head coach turns one off. Nothing is
--     deleted by turning one off.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- (If you ever run high_fives.sql or saved_club_lists.sql again, run this
-- one after it.)
-- =====================================================================

begin;

-- ----- 1. The switches ------------------------------------------------

-- No row = everything on.
create table if not exists public.club_extras (
  club_id      uuid primary key references public.clubs (id) on delete cascade,
  streaks      boolean not null default true,
  high_fives   boolean not null default true,
  leaderboards boolean not null default true,
  updated_at   timestamptz not null default now(),
  updated_by   uuid references auth.users (id) on delete set null
);

alter table public.club_extras enable row level security;

drop policy if exists "Club members read the extras" on public.club_extras;
create policy "Club members read the extras" on public.club_extras
  for select to authenticated using (
    public.is_club_member(club_id) or public.is_superadmin()
    or public.is_school_viewer_of_club(club_id)
  );

-- Reading goes through the rule above; changes only through
-- set_club_extras() below.
revoke all on public.club_extras from public, anon, authenticated;
grant select on public.club_extras to authenticated;

create or replace function public.set_club_extras(
  p_club_id uuid, p_streaks boolean, p_high_fives boolean, p_leaderboards boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can turn these on or off.' using errcode = '42501';
  end if;
  insert into public.club_extras (club_id, streaks, high_fives, leaderboards, updated_at, updated_by)
  values (p_club_id, p_streaks, p_high_fives, p_leaderboards, now(), v_user)
  on conflict (club_id) do update
    set streaks = excluded.streaks, high_fives = excluded.high_fives,
        leaderboards = excluded.leaderboards, updated_at = now(), updated_by = v_user;
end;
$$;

revoke execute on function public.set_club_extras(uuid, boolean, boolean, boolean) from public, anon;
grant execute on function public.set_club_extras(uuid, boolean, boolean, boolean) to authenticated;

-- Is 'high_fives' or 'leaderboards' on in this club?
create or replace function public.club_extra_on(p_club_id uuid, p_extra text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select case p_extra when 'high_fives' then e.high_fives
                                       when 'leaderboards' then e.leaderboards end
                     from public.club_extras e where e.club_id = p_club_id), true)
$$;

revoke execute on function public.club_extra_on(uuid, text) from public, anon, authenticated;

-- ----- 2. High fives --------------------------------------------------
-- Same as before, but not in a club that turned them off. Taking one back
-- always works.

create or replace function public.give_high_five(p_result_id uuid, p_kind text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_result public.swim_results;
  v_me public.swimmers;
  v_new boolean;
begin
  perform public.require_signed_in();
  if p_kind is not null and p_kind not in ('clap', 'fire') then
    raise exception 'Pick a clap or a fire.';
  end if;
  select * into v_result from public.swim_results where id = p_result_id;
  select * into v_me from public.swimmers
   where club_id = v_result.club_id and user_id = auth.uid() and status = 'active' limit 1;
  if v_me.id is null then
    raise exception 'Only swimmers in this club can give high fives.' using errcode = '42501';
  end if;
  if p_kind is null then
    delete from public.high_fives where result_id = p_result_id and from_swimmer_id = v_me.id;
    return;
  end if;
  if not public.club_extra_on(v_result.club_id, 'high_fives') then
    raise exception 'Your club has high fives turned off.' using errcode = '42501';
  end if;
  if v_result.swimmer_id = v_me.id then
    raise exception 'High fives are for your teammates.';
  end if;
  if not exists (select 1 from public.club_new_bests(v_result.club_id) b where b.result_id = p_result_id) then
    raise exception 'That time isn''t on the list of new best times anymore.';
  end if;
  insert into public.high_fives (result_id, from_swimmer_id, kind) values (p_result_id, v_me.id, p_kind)
  on conflict (result_id, from_swimmer_id) do update set kind = excluded.kind
  returning (xmax = 0) into v_new;
  if v_new then
    perform public.notify_high_five(v_result, v_me);
  end if;
end;
$$;

revoke execute on function public.give_high_five(uuid, text) from public, anon;
grant execute on function public.give_high_five(uuid, text) to authenticated;

-- ----- 3. Leaderboards ------------------------------------------------
-- Same as before, but only for coaches in a club that turned them off.

create or replace function public.season_attendance_leaderboard(p_club_id uuid, p_year integer)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               on_time numeric, counted numeric, percent numeric)
language plpgsql volatile security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its leaderboards.' using errcode = '42501';
  end if;
  if not (public.club_extra_on(p_club_id, 'leaderboards') or public.is_coach(p_club_id)
          or public.is_superadmin() or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Your coaches keep the leaderboards to themselves for now.' using errcode = '42501';
  end if;
  return query
  select x.* from jsonb_to_recordset(public.saved_club_list(
      p_club_id, 'attendance', p_year, public.leaderboard_shows_names(p_club_id)))
    as x(place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
         on_time numeric, counted numeric, percent numeric);
end;
$$;

create or replace function public.season_improvement_leaderboard(p_club_id uuid, p_year integer)
returns table (place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
               points numeric, meets integer, improved_swims integer)
language plpgsql volatile security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its leaderboards.' using errcode = '42501';
  end if;
  if not (public.club_extra_on(p_club_id, 'leaderboards') or public.is_coach(p_club_id)
          or public.is_superadmin() or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Your coaches keep the leaderboards to themselves for now.' using errcode = '42501';
  end if;
  return query
  select x.* from jsonb_to_recordset(public.saved_club_list(
      p_club_id, 'improvement', p_year, public.leaderboard_shows_names(p_club_id)))
    as x(place integer, swimmer_id uuid, swimmer_name text, group_name text, gender text,
         points numeric, meets integer, improved_swims integer);
end;
$$;

revoke execute on function public.season_attendance_leaderboard(uuid, integer) from public, anon;
revoke execute on function public.season_improvement_leaderboard(uuid, integer) from public, anon;
grant execute on function public.season_attendance_leaderboard(uuid, integer) to authenticated;
grant execute on function public.season_improvement_leaderboard(uuid, integer) to authenticated;

commit;

notify pgrst, 'reload schema';

-- ===== Check: this should say the update worked =====
select case
  when to_regprocedure('public.set_club_extras(uuid, boolean, boolean, boolean)') is not null
    then 'Clubs can now turn their fun extras on or off'
  else 'Something is missing. Please run the file again.'
end as result;
