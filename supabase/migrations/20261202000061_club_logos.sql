-- =====================================================================
-- SwimHQ update: club and school logos
-- =====================================================================
-- Plain-English summary:
--   * Each club can have a logo (a JPG or PNG picture). The app shrinks
--     it to a small size before saving, so it loads fast.
--   * Everyone in the club (coaches, swimmers, parents) sees it in the
--     top right corner of the app. School admins and the app owner see
--     it too.
--   * Only the club's head coach (or the club's school admins) can add,
--     change or remove it.
--   * Schools can have a logo too. Only the school's admins can change
--     it; its admins and the people in its clubs can see it.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create table if not exists public.club_logos (
  club_id    uuid primary key references public.clubs (id) on delete cascade,
  -- The picture itself, as a "data:image/png;base64,..." text. Small
  -- (about 256 pixels wide), so it fits easily in a row.
  image      text not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null
);

alter table public.club_logos drop constraint if exists club_logos_image_check;
alter table public.club_logos add constraint club_logos_image_check
  check (image ~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/=]+$'
         and length(image) <= 400000);

alter table public.club_logos enable row level security;

drop policy if exists "Club members see the club logo" on public.club_logos;
create policy "Club members see the club logo" on public.club_logos
  for select to authenticated using (
    public.is_club_member(club_id)
    or public.is_superadmin()
    -- A swimmer who left still sees their old club's name, so the logo too.
    or exists (select 1 from public.swimmers s
               where s.club_id = club_logos.club_id and s.user_id = auth.uid())
  );

-- Reading goes through the rule above; changes only through
-- set_club_logo() below.
revoke all on public.club_logos from anon, authenticated;
grant select on public.club_logos to authenticated;

-- Adds, replaces or (with null) removes the club's logo.
create or replace function public.set_club_logo(p_club_id uuid, p_image text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change the club logo.' using errcode = '42501';
  end if;
  if p_image is null or p_image = '' then
    delete from public.club_logos where club_id = p_club_id;
    return;
  end if;
  insert into public.club_logos (club_id, image, updated_at, updated_by)
  values (p_club_id, p_image, now(), v_user)
  on conflict (club_id) do update
    set image = excluded.image, updated_at = now(), updated_by = v_user;
end;
$$;

revoke all on function public.set_club_logo(uuid, text) from public, anon;
grant execute on function public.set_club_logo(uuid, text) to authenticated;

-- ---------- school logos ---------------------------------------------

create table if not exists public.school_logos (
  school_id  uuid primary key references public.schools (id) on delete cascade,
  image      text not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null
);

alter table public.school_logos drop constraint if exists school_logos_image_check;
alter table public.school_logos add constraint school_logos_image_check
  check (image ~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/=]+$'
         and length(image) <= 400000);

alter table public.school_logos enable row level security;

drop policy if exists "School people see the school logo" on public.school_logos;
create policy "School people see the school logo" on public.school_logos
  for select to authenticated using (
    public.is_school_admin(school_id)
    or public.is_superadmin()
    or exists (select 1 from public.clubs c
               where c.school_id = school_logos.school_id
                 and public.is_club_member(c.id))
  );

revoke all on public.school_logos from anon, authenticated;
grant select on public.school_logos to authenticated;

create or replace function public.set_school_logo(p_school_id uuid, p_image text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
begin
  if not public.is_school_admin(p_school_id) then
    raise exception 'Only the school''s admins can change the school logo.' using errcode = '42501';
  end if;
  if p_image is null or p_image = '' then
    delete from public.school_logos where school_id = p_school_id;
    return;
  end if;
  insert into public.school_logos (school_id, image, updated_at, updated_by)
  values (p_school_id, p_image, now(), v_user)
  on conflict (school_id) do update
    set image = excluded.image, updated_at = now(), updated_by = v_user;
end;
$$;

revoke all on function public.set_school_logo(uuid, text) from public, anon;
grant execute on function public.set_school_logo(uuid, text) to authenticated;
