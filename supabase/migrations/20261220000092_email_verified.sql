-- Sign in before confirming your email (2026-12-20).
--
-- Parents can now sign in straight after signing up, before they tap the
-- link in the confirmation email. Until they do, the app only lets them
-- claim their child (invite link/code, "Find my child's club", club join
-- link) and shows each child's summary card. Coaches and swimmers who
-- have not confirmed see a "Confirm your email" screen.
--
-- For this, Supabase's own "Confirm email" switch is turned OFF (sign-in
-- is then allowed), and SwimHQ keeps its own record instead:
-- profiles.email_verified_at.
--
--   * Everyone who already confirmed is marked confirmed (once, the
--     first time this file runs).
--   * my_email_verified() tells the app whether you are confirmed. It
--     marks you confirmed when your current sign-in came from a link in
--     an email (confirm link, sign-in link or password reset link), which
--     proves the inbox is yours.
--   * The column can't be changed from the app directly (profiles only
--     allows full_name, phone and birth_date to be edited).
--
-- RUN THIS BEFORE turning "Confirm email" off in Supabase.
-- Safe to run more than once.

do $$
begin
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'profiles'
       and column_name = 'email_verified_at'
  ) then
    alter table public.profiles add column email_verified_at timestamptz;
    -- First run only: everyone who confirmed so far counts as confirmed.
    update public.profiles p
       set email_verified_at = u.email_confirmed_at
      from auth.users u
     where u.id = p.id and u.email_confirmed_at is not null;
  end if;
end $$;

create or replace function public.my_email_verified()
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_amr jsonb := auth.jwt() -> 'amr';
  v_at timestamptz;
begin
  if v_me is null then return false; end if;
  select email_verified_at into v_at from public.profiles where id = v_me;
  if v_at is not null then return true; end if;

  if (
    -- This sign-in came from a link sent to the email address.
    jsonb_typeof(v_amr) = 'array' and exists (
      select 1 from jsonb_array_elements(v_amr) a
       where a ->> 'method' in
         ('otp', 'magiclink', 'email/signup', 'recovery', 'invite', 'email_change')
    )
  ) or exists (
    -- Confirmed through Supabase's own link while "Confirm email" was
    -- still on. (With it off, Supabase marks new accounts confirmed the
    -- moment they are made, so that alone doesn't count.)
    select 1 from auth.users u
     where u.id = v_me
       and u.email_confirmed_at > u.created_at + interval '5 seconds'
  ) then
    update public.profiles set email_verified_at = now() where id = v_me;
    return true;
  end if;
  return false;
end;
$$;

revoke all on function public.my_email_verified() from public, anon;
grant execute on function public.my_email_verified() to authenticated;
