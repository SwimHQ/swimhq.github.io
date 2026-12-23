-- =====================================================================
-- SwimHQ update: new best times stay up for 7 days
-- =====================================================================
-- Plain-English summary:
--   * A new best time stays on the New best times card for 7 days (it was
--     30), counted from when the result was added to SwimHQ. So results
--     uploaded a while after the meet still get their 7 days.
--   * Swims more than 30 days old never show, so uploading an old meet
--     doesn't fill the card.
--
-- Run this once in the Supabase SQL Editor, after high_fives.sql. Running
-- it again is safe.
-- =====================================================================

-- The club's new best times added in the last 7 days, newest swim first:
-- each active swimmer's best in an event, if it beat their best from before.
create or replace function public.club_new_bests(p_club_id uuid)
returns table (
  result_id   uuid,
  swimmer_id  uuid,
  first_name  text,
  last_name   text,
  course      text,
  stroke      text,
  distance    integer,
  time_cs     integer,
  dropped_cs  integer,
  meet_name   text,
  swim_date   date,
  claps       integer,
  fires       integer,
  my_kind     text,     -- what I gave: 'clap', 'fire' or empty
  is_me       boolean
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_today date := public.club_today(p_club_id);
begin
  perform public.require_signed_in();
  if not (p_club_id in (select public.my_team_club_ids()) or public.is_superadmin()) then
    raise exception 'Only the club''s swimmers and coaches can see this.' using errcode = '42501';
  end if;

  return query
  with best as (
    select distinct on (r.swimmer_id, r.course, r.stroke, r.distance) r.*
      from public.swim_results r
     where r.club_id = p_club_id
       and exists (select 1 from public.swimmers s where s.id = r.swimmer_id and s.status = 'active')
     order by r.swimmer_id, r.course, r.stroke, r.distance, r.time_cs, r.swim_date, r.id
  ), fresh as (
    select b.*, before.time_cs as before_cs
      from best b
      cross join lateral (
        select min(o.time_cs) as time_cs from public.swim_results o
         where o.swimmer_id = b.swimmer_id and o.course = b.course and o.stroke = b.stroke
           and o.distance = b.distance and o.swim_date < b.swim_date
      ) before
     where b.created_at > now() - interval '7 days'
       and b.swim_date between v_today - 30 and v_today
       and before.time_cs > b.time_cs
  )
  select f.id, s.id, s.first_name, s.last_name, f.course::text, f.stroke::text, f.distance,
         f.time_cs, f.before_cs - f.time_cs, f.meet_name, f.swim_date,
         (select count(*) from public.high_fives h where h.result_id = f.id and h.kind = 'clap')::integer,
         (select count(*) from public.high_fives h where h.result_id = f.id and h.kind = 'fire')::integer,
         (select h.kind from public.high_fives h
            join public.swimmers g on g.id = h.from_swimmer_id and g.user_id = auth.uid()
           where h.result_id = f.id limit 1),
         s.user_id is not distinct from auth.uid()
    from fresh f
    join public.swimmers s on s.id = f.swimmer_id
   order by f.swim_date desc, (f.before_cs - f.time_cs)::numeric / f.before_cs desc, s.last_name, f.id
   limit 300;
end;
$$;
