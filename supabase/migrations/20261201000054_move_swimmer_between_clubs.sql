-- =====================================================================
-- SwimHQ update: move a swimmer to another club of the same school
-- =====================================================================
-- Plain-English summary:
--   * A school admin can move a swimmer from one club of the school to
--     another, into a group there.
--   * The swimmer keeps their login and their parents. Their best times
--     come with them, so their own best-times list stays complete.
--   * Their old club keeps its history (attendance, times, Hall of Fame);
--     they show there as having left on the move date.
--   * Times copied over are marked as "transfer": the new club's Hall of
--     Fame only counts times swum for the new club.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

alter table public.swim_results drop constraint if exists swim_results_source_check;
alter table public.swim_results add constraint swim_results_source_check
  check (source in ('manual', 'import', 'transfer'));

alter table public.swimmers add column if not exists moved_from_id uuid
  references public.swimmers (id) on delete set null;

-- The club Hall of Fame leaves out times copied in from another club.
create or replace function public.team_records(p_club_id uuid)
 RETURNS TABLE(course text, stroke text, distance integer, gender text, age integer, place integer, swimmer_id uuid, swimmer_name text, time_cs integer, meet_name text, swim_date date, end_date date)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with swims as (
    select r.course::text as course, r.stroke::text as stroke, r.distance,
           s.gender::text as gender, r.swimmer_id,
           trim(s.first_name) || ' ' || trim(s.last_name) as swimmer_name,
           (extract(year from r.swim_date) - extract(year from s.birth_date))::integer as age,
           r.time_cs, r.meet_name, r.swim_date, r.end_date
      from public.swim_results r
      join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
     where r.club_id = p_club_id
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best_ever as (
    select distinct on (course, stroke, distance, swimmer_id)
           course, stroke, distance, gender, null::integer as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, time_cs, swim_date
  ),
  -- Each swimmer's best in each event at each age.
  best_at_age as (
    select distinct on (course, stroke, distance, swimmer_id, age)
           course, stroke, distance, gender, age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, age, time_cs, swim_date
  ),
  ranked as (
    select b.*,
           dense_rank() over (partition by course, stroke, distance, gender, age
                              order by time_cs)::integer as place
      from (select * from best_ever union all select * from best_at_age) b
  )
  select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name,
         time_cs, meet_name, swim_date, end_date
    from ranked
   where place <= 3
   order by course, stroke, distance, gender, age nulls first, place, swim_date, swimmer_name;
end;
$$;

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
    (club_id, user_id, first_name, last_name, birth_date, gender,
     current_group_id, joined_on, moved_from_id)
  values
    (v_to.id, v_old.user_id, v_old.first_name, v_old.last_name, v_old.birth_date,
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
