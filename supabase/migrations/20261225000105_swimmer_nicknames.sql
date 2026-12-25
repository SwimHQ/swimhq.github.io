-- =====================================================================
-- SwimHQ update: swimmer nicknames
-- =====================================================================
-- Plain-English summary:
--   * Every swimmer can have a nickname (30 letters at most).
--   * Only the club's coaches can set, change or remove it.
--   * Whoever can already see the swimmer sees the nickname too: coaches,
--     teammates, the swimmer and their parents.
--   * The nickname moves along when a school admin moves the swimmer to
--     another club.
-- The real name doesn't change, so results and attendance uploads still
-- match swimmers by their real name.
--
-- Safe to run more than once.
-- =====================================================================

alter table public.swimmers add column if not exists nickname text;

alter table public.swimmers drop constraint if exists swimmers_nickname_ok;
alter table public.swimmers add constraint swimmers_nickname_ok
  check (length(trim(nickname)) between 1 and 30);

-- The "Coaches edit swimmers" rule already limits edits to the club's
-- coaches; this lets them change this column as well.
grant update (nickname) on public.swimmers to authenticated;

-- Same as before, plus the nickname.
create or replace function public.move_swimmer_to_club(
  p_swimmer_id  uuid,
  p_to_club_id  uuid,
  p_to_group_id uuid,
  p_move_date   date default null
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_old     public.swimmers;
  v_from    public.clubs;
  v_to      public.clubs;
  v_group   public.groups;
  v_date    date;
  v_new     uuid;
  v_times   integer;
begin
  perform public.require_signed_in();
  select * into v_old from public.swimmers where id = p_swimmer_id for update;
  select * into v_to from public.clubs where id = p_to_club_id;
  if v_old.id is null or v_to.id is null then
    raise exception 'Swimmer or club not found.';
  end if;
  select * into v_from from public.clubs where id = v_old.club_id;
  if v_from.school_id is null or v_from.school_id is distinct from v_to.school_id
     or not public.is_school_admin(v_from.school_id) then
    raise exception 'Only an admin of the school can move swimmers between its clubs.' using errcode = '42501';
  end if;
  if v_from.id = v_to.id then
    raise exception 'The swimmer is already in this club.';
  end if;
  if v_old.status <> 'active' then
    raise exception 'This swimmer has left the club.';
  end if;
  select * into v_group from public.groups where id = p_to_group_id;
  if v_group.id is null or v_group.club_id <> v_to.id or v_group.archived_at is not null then
    raise exception 'Pick a group in %.', v_to.name;
  end if;
  if v_old.user_id is not null and exists (
    select 1 from public.swimmers
     where club_id = v_to.id and user_id = v_old.user_id and status = 'active') then
    raise exception '% is already a swimmer in %.', v_old.first_name, v_to.name;
  end if;
  v_date := coalesce(p_move_date, public.club_today(v_to.id));

  -- A login can have one swimmer record per club: free an old, left one.
  if v_old.user_id is not null then
    update public.swimmers set user_id = null
     where club_id = v_to.id and user_id = v_old.user_id and status = 'left';
  end if;

  insert into public.swimmers
    (club_id, user_id, first_name, last_name, nickname, birth_date, gender,
     current_group_id, joined_on, moved_from_id)
  values
    (v_to.id, v_old.user_id, v_old.first_name, v_old.last_name, v_old.nickname, v_old.birth_date,
     v_old.gender, v_group.id, v_date, v_old.id)
  returning id into v_new;

  -- Their times come with them (marked, so Hall of Fame leaves them out).
  insert into public.swim_results
    (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name,
     swim_date, end_date, seed_cs, source, entered_by)
  select v_to.id, v_new, course, stroke, distance, time_cs, meet_name,
         swim_date, end_date, seed_cs, 'transfer', auth.uid()
    from public.swim_results
   where swimmer_id = v_old.id;
  get diagnostics v_times = row_count;

  -- Their login and parents come too.
  if v_old.user_id is not null then
    insert into public.club_members (club_id, user_id, role)
    values (v_to.id, v_old.user_id, 'swimmer')
    on conflict (club_id, user_id, role) do nothing;
  end if;
  insert into public.parent_links (club_id, swimmer_id, parent_user_id)
  select v_to.id, v_new, l.parent_user_id
    from public.parent_links l where l.swimmer_id = v_old.id
  on conflict (swimmer_id, parent_user_id) do nothing;
  insert into public.club_members (club_id, user_id, role)
  select distinct v_to.id, l.parent_user_id, 'parent'::public.club_role
    from public.parent_links l where l.swimmer_id = v_new
  on conflict (club_id, user_id, role) do nothing;

  -- The old club keeps its history; the swimmer shows as left there.
  perform public.mark_swimmer_left(v_old.id, v_date);

  perform public.write_audit(v_from.id, 'swimmer_moved_out',
    jsonb_build_object('swimmer_id', v_old.id, 'to_club', v_to.id, 'new_swimmer_id', v_new));
  perform public.write_audit(v_to.id, 'swimmer_moved_in',
    jsonb_build_object('swimmer_id', v_new, 'from_club', v_from.id, 'times_copied', v_times));
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (v_from.school_id, auth.uid(), 'swimmer_moved',
          jsonb_build_object('name', v_old.first_name || ' ' || v_old.last_name,
                             'from_club', v_from.name, 'to_club', v_to.name));
  return v_new;
end;
$$;

revoke execute on function public.move_swimmer_to_club(uuid, uuid, uuid, date) from public, anon;
grant execute on function public.move_swimmer_to_club(uuid, uuid, uuid, date) to authenticated;

-- Lets the app see the new column right away.
notify pgrst, 'reload schema';

-- ---------- Check ----------------------------------------------------
-- Shows "Swimmer nicknames are ready" when everything above is in place.
select case when has_column_privilege('authenticated', 'public.swimmers', 'nickname', 'UPDATE')
             and exists (select 1 from pg_proc where proname = 'move_swimmer_to_club'
                          and prosrc like '%v_old.nickname%')
            then 'Swimmer nicknames are ready' else 'Something is missing - send a screenshot to Claude' end as result;
