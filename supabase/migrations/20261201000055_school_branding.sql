-- =====================================================================
-- SwimHQ update: school colour
-- =====================================================================
-- Plain-English summary:
--   * Each school can pick its own colour. The school's pages use it, and
--     its clubs show it next to "Part of <school>".
--   * Only the school's admins can change it.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

alter table public.schools add column if not exists brand_colour text;

alter table public.schools drop constraint if exists schools_brand_colour_check;
alter table public.schools add constraint schools_brand_colour_check
  check (brand_colour is null or brand_colour ~ '^#[0-9A-Fa-f]{6}$');

-- Admins could already rename their school; now they can set its colour too.
grant update (name, brand_colour) on public.schools to authenticated;
