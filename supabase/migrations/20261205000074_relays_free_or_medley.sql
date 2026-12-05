-- =====================================================================
-- SwimHQ update: relays are only Freestyle or Medley
-- =====================================================================
-- Plain-English summary:
--   * There is no such thing as a Backstroke, Breaststroke or Butterfly
--     relay. Some results PDFs name a medley relay that way, so a few
--     relays were saved as "back" or "breast".
--   * This turns every one of those into a Medley relay, so they show
--     with the other medley relays in Hall of Fame and Team Rankings.
--   * From now on, any relay saved as Back, Breast or Fly (from a PDF or
--     the Fix this relay box) is saved as Medley instead.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create or replace function public.relay_stroke_free_or_medley()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.stroke in ('back', 'breast', 'fly') then
    new.stroke := 'medley';
  end if;
  return new;
end;
$$;

drop trigger if exists relay_results_free_or_medley on public.relay_results;
create trigger relay_results_free_or_medley
  before insert or update of stroke on public.relay_results
  for each row execute function public.relay_stroke_free_or_medley();

update public.relay_results set stroke = 'medley' where stroke in ('back', 'breast', 'fly');
