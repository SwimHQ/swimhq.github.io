-- =====================================================================
-- SwimHQ update: school short name
-- =====================================================================
-- Plain-English summary:
--   * Each school can set a short name of up to 4 letters or numbers
--     (for example BLSS). The Hall of Fame switch shows it instead of
--     "Whole school".
--   * Only the school's admins can change it.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

alter table public.schools add column if not exists short_name text;

alter table public.schools drop constraint if exists schools_short_name_check;
alter table public.schools add constraint schools_short_name_check
  check (short_name is null or short_name ~ '^[A-Za-z0-9]{1,4}$');

-- Admins could already rename their school and set its colour.
grant update (name, brand_colour, short_name) on public.schools to authenticated;
