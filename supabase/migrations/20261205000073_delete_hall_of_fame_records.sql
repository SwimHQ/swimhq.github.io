-- =====================================================================
-- SwimHQ update: the head coach can delete a Hall of Fame record
-- =====================================================================
-- Plain-English summary:
--   * In Hall of Fame the head coach (and the school's admins, who have
--     head coach rights) can now delete a wrong record:
--       - a relay: the whole relay swim is removed,
--       - an individual time: that swim is removed. It also goes from
--         the swimmer's best times and Team Rankings, because it is the
--         same time.
--   * Assistant coaches, swimmers and parents can't delete.
--   * Each delete is written to the club's log with the old details,
--     and deleted individual times are kept in the time history, so a
--     mistake can be looked up later.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- Deletes one relay swim (its four swimmers go with it).
create or replace function public.delete_relay_result(p_relay_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_relay public.relay_results;
  v_legs  jsonb;
begin
  perform public.require_signed_in();
  select * into v_relay from public.relay_results where id = p_relay_id;
  if v_relay.id is null then
    raise exception 'That relay was already deleted. Reload and try again.';
  end if;
  if not public.is_head_coach(v_relay.club_id) then
    raise exception 'Only the head coach can delete a record.' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(l.printed_name order by l.leg), '[]'::jsonb) into v_legs
    from public.relay_legs l where l.relay_id = p_relay_id;
  delete from public.relay_results where id = p_relay_id;
  perform public.write_audit(v_relay.club_id, 'relay_deleted', jsonb_build_object(
    'relay_id', p_relay_id, 'meet', v_relay.meet_name, 'date', v_relay.swim_date,
    'course', v_relay.course, 'stroke', v_relay.stroke, 'distance', v_relay.distance,
    'gender', v_relay.gender, 'time_cs', v_relay.time_cs, 'swimmers', v_legs));
end;
$$;

revoke execute on function public.delete_relay_result(uuid) from public, anon;
grant execute on function public.delete_relay_result(uuid) to authenticated;

-- Deletes the swim behind one individual Hall of Fame line. Hall of Fame
-- lists a swimmer's time, event, course and date, so those find it.
-- Returns how many swims were removed (normally 1).
create or replace function public.delete_record_swim(
  p_swimmer_id uuid,
  p_course     text,
  p_stroke     text,
  p_distance   integer,
  p_time_cs    integer,
  p_swim_date  date
)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_count   integer;
begin
  perform public.require_signed_in();
  select * into v_swimmer from public.swimmers where id = p_swimmer_id;
  if v_swimmer.id is null then
    raise exception 'Swimmer not found. Reload and try again.';
  end if;
  if not public.is_head_coach(v_swimmer.club_id) then
    raise exception 'Only the head coach can delete a record.' using errcode = '42501';
  end if;
  with gone as (
    delete from public.swim_results r
     where r.club_id = v_swimmer.club_id
       and r.swimmer_id = p_swimmer_id
       and r.course::text = p_course
       and r.stroke::text = p_stroke
       and r.distance = p_distance
       and r.time_cs = p_time_cs
       and r.swim_date = p_swim_date
       and r.source <> 'transfer'
    returning r.meet_name
  )
  select count(*) into v_count from gone;
  if v_count = 0 then
    raise exception 'That time was already deleted. Reload and try again.';
  end if;
  perform public.write_audit(v_swimmer.club_id, 'record_swim_deleted', jsonb_build_object(
    'swimmer', trim(v_swimmer.first_name) || ' ' || trim(v_swimmer.last_name),
    'swimmer_id', p_swimmer_id, 'course', p_course, 'stroke', p_stroke,
    'distance', p_distance, 'time_cs', p_time_cs, 'date', p_swim_date, 'swims', v_count));
  return v_count;
end;
$$;

revoke execute on function public.delete_record_swim(uuid, text, text, integer, integer, date) from public, anon;
grant execute on function public.delete_record_swim(uuid, text, text, integer, integer, date) to authenticated;
