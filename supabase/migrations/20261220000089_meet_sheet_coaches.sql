-- Coaches for the meets Google Sheet (2026-12-20).
--
-- The Apps Script in tools/meet_sheet/ shares each yearly meets file
-- with the club's coaches as editors, using the email addresses they
-- registered in SwimHQ: the head coach and every assistant coach
-- (secretaries included). Like meet_sheet_rows, only the project's
-- service key can call this, not the app's users.
--
-- Safe to run more than once.

create or replace function public.meet_sheet_coaches(p_club_id uuid)
returns table (email text, role text)
language sql stable security definer set search_path = public as $$
  select distinct on (lower(u.email)) lower(u.email), m.role::text
    from public.club_members m
    join auth.users u on u.id = m.user_id
   where m.club_id = p_club_id
     and m.role in ('head_coach', 'assistant_coach')
     and coalesce(u.email, '') like '%@%'
   order by lower(u.email), m.role
$$;

revoke execute on function public.meet_sheet_coaches(uuid) from public, anon, authenticated;
grant execute on function public.meet_sheet_coaches(uuid) to service_role;
