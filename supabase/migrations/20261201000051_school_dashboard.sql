-- =====================================================================
-- SwimHQ update: school dashboard numbers
-- =====================================================================
-- Plain-English summary:
--   * Gives school admins one set of numbers per club, for any date
--     range: swimmers, groups, coaches, sessions held, attendance %, and
--     personal bests (how many swims beat the swimmer's old best, and the
--     average drop).
--   * Only the school's admins (and the app owner) can see them.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create or replace function public.school_club_stats(p_school_id uuid, p_from date, p_to date)
returns table (
  club_id        uuid,
  club_name      text,
  club_status    text,
  swimmers       integer,  -- active swimmers today
  groups         integer,  -- groups not archived
  coaches        integer,  -- head + assistant coaches
  sessions       integer,  -- sessions held in the range (not cancelled)
  marks          integer,  -- attendance marks that count (not Excused)
  attendance_pct numeric,  -- Present/Competition = 1, Late/Early-Up/DNF = 1/2
  pb_swims       integer,  -- swims in the range faster than the old best
  pb_swimmers    integer,  -- swimmers with at least one of those
  avg_drop_pct   numeric   -- average % faster on those swims
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only the school''s admins can see this.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  with clubs as (
    select c.id, c.name, c.status::text as status
      from public.clubs c where c.school_id = p_school_id
  ),
  marks as (
    select a.club_id,
           count(*) filter (where a.status <> 'excused') as counted,
           sum(case when a.status::text in ('present', 'competition') then 1.0
                    when a.status::text in ('late', 'early_up', 'dnf') then 0.5
                    else 0 end) filter (where a.status <> 'excused') as score
      from public.attendance a
      join public.sessions s on s.id = a.session_id
      join public.groups g on g.id = s.group_id
     where a.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and not g.left_out_of_attendance
       and (a.status <> 'absent' or public.expected_at_session(s.id, a.swimmer_id))
     group by a.club_id
  ),
  held as (
    select s.club_id, count(*) as n
      from public.sessions s
     where s.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and s.status <> 'cancelled'
     group by s.club_id
  ),
  swims as (
    select r.club_id, r.swimmer_id, r.time_cs,
           (select min(o.time_cs) from public.swim_results o
             where o.swimmer_id = r.swimmer_id and o.course = r.course
               and o.stroke = r.stroke and o.distance = r.distance
               and o.swim_date < r.swim_date) as old_best
      from public.swim_results r
     where r.club_id in (select id from clubs)
       and r.swim_date between p_from and p_to
       and r.source <> 'transfer'  -- times copied over when a swimmer moved clubs
  ),
  pbs as (
    select club_id,
           count(*) as n,
           count(distinct swimmer_id) as people,
           avg((old_best - time_cs) * 100.0 / old_best) as drop
      from swims
     where old_best is not null and time_cs < old_best
     group by club_id
  )
  select c.id, c.name, c.status,
         (select count(*) from public.swimmers sw where sw.club_id = c.id and sw.status = 'active')::integer,
         (select count(*) from public.groups g where g.club_id = c.id and g.archived_at is null)::integer,
         (select count(*) from public.club_members m where m.club_id = c.id
            and m.role in ('head_coach', 'assistant_coach'))::integer,
         coalesce(h.n, 0)::integer,
         coalesce(m.counted, 0)::integer,
         case when coalesce(m.counted, 0) > 0 then round(m.score * 100.0 / m.counted, 1) end,
         coalesce(p.n, 0)::integer,
         coalesce(p.people, 0)::integer,
         round(p.drop, 2)
    from clubs c
    left join marks m on m.club_id = c.id
    left join held h on h.club_id = c.id
    left join pbs p on p.club_id = c.id
   order by c.name;
end;
$$;

revoke execute on function public.school_club_stats(uuid, date, date) from public, anon;
grant execute on function public.school_club_stats(uuid, date, date) to authenticated;
