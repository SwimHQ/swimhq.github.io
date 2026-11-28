-- =====================================================================
-- SwimHQ update: a "Competition" attendance mark
-- =====================================================================
-- Plain-English summary:
--   * Adds a new attendance mark, Competition, for swimmers who are away
--     at a competition on a training day.
--   * It counts the same as Present (1) in every attendance %, the coach
--     attendance card and the rankings.
--   * Nothing already saved changes.
--
-- Run this once in the Supabase SQL Editor (after the Alumni / Masters
-- update). Running it again is safe.
-- =====================================================================

alter type public.attendance_status add value if not exists 'competition' after 'present';

-- Points for one mark: 1, 0.5 or 0. Empty for Excused (not counted).
-- (Compared as text so this works in the same run that adds Competition.)
create or replace function public.attendance_points(p_status public.attendance_status)
returns numeric language sql immutable as $$
  select case p_status::text
    when 'present' then 1
    when 'competition' then 1
    when 'late' then 0.5
    when 'early_up' then 0.5
    when 'dnf' then 0.5
    when 'absent' then 0
    else null
  end::numeric
$$;

-- The coach summary gains a Competition count at the end, so it is replaced.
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
  current_group_left_out boolean, -- the swimmer's group is left out
  competition       integer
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
         coalesce(cg.left_out_of_attendance, false),
         (count(*) filter (where a.status::text = 'competition'))::integer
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
