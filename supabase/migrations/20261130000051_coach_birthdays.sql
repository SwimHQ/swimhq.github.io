-- SwimHQ update: coaches can add their birthday.
--
-- Adds an optional birthday to each person's profile. Coaches fill it in
-- under "My details", and it shows in the Upcoming birthdays card on the
-- Team Calendar tab next to the swimmers' birthdays. Birthdays can't be
-- hidden. Who can see a profile doesn't change: coaches already see the
-- profiles of everyone in their club.
--
-- Safe to run more than once.

alter table public.profiles add column if not exists birth_date date;

-- No birthdays in the future.
alter table public.profiles drop constraint if exists profiles_birth_date_past;
alter table public.profiles add constraint profiles_birth_date_past
  check (birth_date is null or birth_date <= current_date);

-- People can now change their own birthday too (still only their own row,
-- by the "Edit own profile" rule).
grant update (full_name, phone, birth_date) on public.profiles to authenticated;
