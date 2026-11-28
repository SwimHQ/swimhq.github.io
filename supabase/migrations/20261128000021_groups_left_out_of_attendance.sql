-- =====================================================================
-- SwimHQ update: groups left out of the attendance rankings
-- =====================================================================
-- Plain-English summary:
--   * Each group gets a new tick box, "Leave out of attendance rankings".
--     Coaches who can edit groups can tick it in the group's Edit form.
--   * Swimmers in a ticked group (for example Alumni / Masters) still get
--     attendance taken as usual, but they are not listed in the Highest
--     and Lowest attendance lists and don't count in the whole-club %.
--     Their group still shows its own % under "By group".
--   * Groups already named "Alumni" or "Masters" are ticked when this runs.
--   * The coach attendance summary also says which groups are ticked.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

alter table public.groups
  add column if not exists left_out_of_attendance boolean not null default false;

grant update (left_out_of_attendance) on public.groups to authenticated;

update public.groups
   set left_out_of_attendance = true
 where (name ilike '%alumni%' or name ilike '%masters%')
   and not left_out_of_attendance;

-- The summary gains one column at the end, so it is replaced.
drop function if exists public.club_attendance_summary(uuid, date, date);

create function public.club_attendance_summary(p_club_id uuid, p_from date, p_to date)
returns table (
  swimmer_id        uuid,
  first_name        text,
  last_name         text,
  swimmer_status    text,
  current_group_id  uuid,
  current_group_name text,
  current_group_level integer,
  current_group_colour text,
  group_id          uuid,   -- the group the sessions belonged to
  group_name        text,
  group_level       integer,
  group_colour      text,
  present           integer,
  late              integer,
  early_up          integer,
  dnf               integer,
  absent            integer,
  excused           integer,
  group_left_out    boolean,  -- the session's group is left out
  current_group_left_out boolean  -- the swimmer's group is left out
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select sw.id, sw.first_name, sw.last_name, sw.status::text, sw.current_group_id,
         cg.name, cg.level, cg.colour,
         g.id, g.name, g.level, g.colour,
         (count(*) filter (where a.status = 'present'))::integer,
         (count(*) filter (where a.status = 'late'))::integer,
         (count(*) filter (where a.status = 'early_up'))::integer,
         (count(*) filter (where a.status = 'dnf'))::integer,
         (count(*) filter (where a.status = 'absent'))::integer,
         (count(*) filter (where a.status = 'excused'))::integer,
         g.left_out_of_attendance,
         coalesce(cg.left_out_of_attendance, false)
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  join public.swimmers sw on sw.id = a.swimmer_id
  left join public.groups cg on cg.id = sw.current_group_id
  where a.club_id = p_club_id
    and s.session_date between p_from and p_to
  group by sw.id, g.id, cg.id
  order by g.level desc, g.name, sw.last_name, sw.first_name;
end;
$$;

grant execute on function public.club_attendance_summary(uuid, date, date) to authenticated;
