-- =====================================================================
-- SwimHQ update: "Check times"
-- =====================================================================
-- Plain-English summary:
--   * Coaches get a "Check times" list (side menu) of saved meet times
--     that look wrong: faster than the world record, two uploads of the
--     same meet that disagree, much faster than every later swim, or much
--     slower than the swimmer's best.
--   * When a listed time is actually right, a coach taps "This time is
--     right" and it isn't listed again. This update adds the place where
--     that is remembered (swim_results.checked_ok) and the action for it.
--   * Changing the time later lists it again if it still looks wrong.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

alter table public.swim_results
  add column if not exists checked_ok boolean not null default false;

-- A coach of the club says the time is right (p_ok true) or takes that
-- back (p_ok false).
create or replace function public.mark_time_checked(
  p_result_id uuid,
  p_ok        boolean default true
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swim_results where id = p_result_id;
  if v_club is null then
    raise exception 'That time no longer exists.' using errcode = 'P0002';
  end if;
  if not public.is_coach(v_club) then
    raise exception 'Only coaches of this club can check times.' using errcode = '42501';
  end if;
  update public.swim_results set checked_ok = coalesce(p_ok, true)
   where id = p_result_id;
end;
$$;

revoke execute on function public.mark_time_checked(uuid, boolean) from public, anon;
grant execute on function public.mark_time_checked(uuid, boolean) to authenticated;

-- A time that is changed by hand is checked again.
create or replace function public.swim_results_recheck()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.time_cs is distinct from old.time_cs
     or new.stroke is distinct from old.stroke
     or new.distance is distinct from old.distance
     or new.course is distinct from old.course then
    new.checked_ok := false;
  end if;
  return new;
end;
$$;

drop trigger if exists swim_results_recheck on public.swim_results;
create trigger swim_results_recheck
  before update on public.swim_results
  for each row execute function public.swim_results_recheck();
