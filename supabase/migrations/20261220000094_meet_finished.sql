-- Mark a meet as finished (2026-12-20).
--
-- Coach tools > Ongoing meet lists meets with an uploaded meet program.
-- A coach can mark a meet as finished to take it off that list (and
-- reopen it later). It changes nothing else: the meet stays on the
-- calendar and in the Google Sheet.
--
-- Safe to run more than once.

alter table public.events add column if not exists meet_finished_at timestamptz;

create or replace function public.set_meet_finished(p_event_id uuid, p_finished boolean)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.events where id = p_event_id and kind = 'meet';
  if v_club is null then
    raise exception 'That meet no longer exists.';
  end if;
  if not public.is_coach(v_club) then
    raise exception 'Only the club''s coaches can do that.' using errcode = '42501';
  end if;
  update public.events
     set meet_finished_at = case when coalesce(p_finished, false) then now() end
   where id = p_event_id;
end $$;

revoke execute on function public.set_meet_finished(uuid, boolean) from public, anon;
grant execute on function public.set_meet_finished(uuid, boolean) to authenticated;
