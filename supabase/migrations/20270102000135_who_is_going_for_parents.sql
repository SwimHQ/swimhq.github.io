-- =====================================================================
-- SwimHQ update: families can tell if their swimmer is going to a meet
-- =====================================================================
-- Plain-English summary:
--   * Parents have a "Join this meet" button on the Next meet card. It goes
--     away for a swimmer the coach ticked under "Swimmers going".
--   * Until now only coaches could read those ticks. With this, a parent
--     can read them for their own children, and a swimmer for themselves.
--     Nobody can see who else is going.
--   * Nothing that is already saved changes.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- The meets (not over yet) a swimmer is ticked for.
create or replace function public.swimmer_going_to(p_swimmer_id uuid)
returns table (event_id uuid)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_self_or_parent_of(p_swimmer_id)
          or public.is_superadmin()
          or exists (select 1 from public.swimmers s
                      where s.id = p_swimmer_id and public.is_coach(s.club_id))) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  return query
  select es.event_id
    from public.event_swimmers es
    join public.events e on e.id = es.event_id
   where es.swimmer_id = p_swimmer_id
     and e.end_date >= public.club_today(e.club_id);
end;
$$;

revoke execute on function public.swimmer_going_to(uuid) from public, anon;
grant execute on function public.swimmer_going_to(uuid) to authenticated;

-- Tells the app's connection about the new function now.
notify pgrst, 'reload schema';
