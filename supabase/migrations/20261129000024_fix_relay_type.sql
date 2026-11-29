-- =====================================================================
-- SwimHQ update: coaches can fix a relay's type
-- =====================================================================
-- Plain-English summary:
--   * Sometimes a meet's results PDF names a relay wrongly (for example
--     "Backstroke Relay" for what was really a Medley Relay). The app
--     copies the name it reads, so the relay ends up in the wrong place
--     in Team Records.
--   * Now a coach can tap a relay in Team Records and change its stroke
--     (Free, Medley, Back, Breast, Fly) and who swam it (Female, Male,
--     Mixed). Each change is written to the club's log.
--   * Team Records now also send each relay's id to the app, so the app
--     knows which relay was tapped.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create or replace function public.update_relay_type(p_relay_id uuid, p_stroke text, p_gender text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_relay public.relay_results;
begin
  perform public.require_signed_in();
  select * into v_relay from public.relay_results where id = p_relay_id;
  if v_relay.id is null then
    raise exception 'That relay was deleted. Reload and try again.';
  end if;
  if not public.is_coach(v_relay.club_id) then
    raise exception 'Only coaches can change a relay.' using errcode = '42501';
  end if;
  if p_stroke is null or p_stroke not in ('free', 'medley', 'back', 'breast', 'fly') then
    raise exception 'Pick Free, Medley, Back, Breast or Fly.';
  end if;
  if p_gender is null or p_gender not in ('female', 'male', 'mixed') then
    raise exception 'Pick Female, Male or Mixed.';
  end if;
  update public.relay_results set stroke = p_stroke, gender = p_gender where id = p_relay_id;
  perform public.write_audit(v_relay.club_id, 'relay_changed', jsonb_build_object(
    'relay_id', p_relay_id, 'meet', v_relay.meet_name,
    'old_stroke', v_relay.stroke, 'old_gender', v_relay.gender,
    'new_stroke', p_stroke, 'new_gender', p_gender));
end;
$$;

revoke execute on function public.update_relay_type(uuid, text, text) from public, anon;
grant execute on function public.update_relay_type(uuid, text, text) to authenticated;

-- Same as before, plus relay_id (the list of columns changed, so the old
-- version is removed first).
drop function if exists public.team_relay_records(uuid);
create function public.team_relay_records(p_club_id uuid)
returns table (
  relay_id      uuid,
  course        text,
  stroke        text,
  distance      integer,
  leg_distance  integer,
  gender        text,
  place         integer,
  relay_letter  text,
  time_cs       integer,
  meet_name     text,
  swim_date     date,
  end_date      date,
  swimmers      text[]
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with ranked as (
    select r.*,
           dense_rank() over (partition by r.course, r.stroke, r.distance, r.gender
                              order by r.time_cs)::integer as place
      from public.relay_results r
     where r.club_id = p_club_id
  )
  select r.id, r.course::text, r.stroke, r.distance, r.leg_distance, r.gender, r.place,
         r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
         coalesce((
           select array_agg(coalesce(trim(s.first_name) || ' ' || trim(s.last_name), l.printed_name)
                            order by l.leg)
             from public.relay_legs l
             left join public.swimmers s on s.id = l.swimmer_id
            where l.relay_id = r.id), '{}')
    from ranked r
   where r.place <= 3
   order by r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$$;

revoke execute on function public.team_relay_records(uuid) from public, anon;
grant execute on function public.team_relay_records(uuid) to authenticated;
