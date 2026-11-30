-- =====================================================================
-- SwimHQ update: schools (organizations above clubs)
-- =====================================================================
-- Plain-English summary:
--   * A "school" (for example Bert Lozada Swim School) can run several
--     clubs. Clubs without a school keep working exactly as before.
--   * A school signs up and waits for the app owner's approval, like a
--     club. Once approved, the clubs it adds go live straight away.
--   * School admins can do everything a head coach can do, in every club
--     of their school (attendance, times, groups, moves, events, invites,
--     handing over the head coach role). They never see other schools.
--   * A school can have more than one admin. Admins invite each other
--     with an 8-letter code.
--   * An existing club joins a school only when its head coach types the
--     school's join code. It can leave the school again.
--   * A coach can be a coach in only ONE club of a school. Swimmers can
--     be in two clubs of the same school.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- ---------- 1. Tables -------------------------------------------------

create table if not exists public.schools (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(trim(name)) > 0),
  country     text not null default 'PH',
  status      public.club_status not null default 'pending',
  created_by  uuid references auth.users (id) on delete set null,
  created_at  timestamptz not null default now(),
  approved_at timestamptz,
  approved_by uuid references auth.users (id) on delete set null
);
create unique index if not exists schools_unique_name_per_country
  on public.schools (lower(regexp_replace(trim(name), '\s+', ' ', 'g')), country);

create table if not exists public.school_admins (
  school_id  uuid not null references public.schools (id) on delete cascade,
  user_id    uuid not null references auth.users (id) on delete cascade,
  added_by   uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (school_id, user_id)
);
create index if not exists school_admins_user_idx on public.school_admins (user_id);

-- Codes a school admin hands out: "admin" makes the person who types it
-- another admin; "club_join" lets a head coach bring their club in.
do $$ begin
  create type public.school_code_kind as enum ('admin', 'club_join');
exception when duplicate_object then null; end $$;

create table if not exists public.school_codes (
  id         uuid primary key default gen_random_uuid(),
  school_id  uuid not null references public.schools (id) on delete cascade,
  kind       public.school_code_kind not null,
  code       text not null unique,
  expires_at timestamptz not null default now() + interval '7 days',
  used_at    timestamptz,
  used_by    uuid references auth.users (id) on delete set null,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.clubs add column if not exists school_id uuid
  references public.schools (id) on delete set null;
create index if not exists clubs_school_idx on public.clubs (school_id);

-- A small log of school-level changes (club changes still go to audit_log).
create table if not exists public.school_audit_log (
  id         bigint generated always as identity primary key,
  school_id  uuid not null references public.schools (id) on delete cascade,
  actor_id   uuid references auth.users (id) on delete set null,
  action     text not null,
  details    jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- ---------- 2. Who is a school admin ----------------------------------

create or replace function public.is_school_admin(p_school_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.school_admins a
    join public.schools s on s.id = a.school_id
    where a.school_id = p_school_id and a.user_id = auth.uid()
      and s.status <> 'suspended')
$$;

-- True when the signed-in person is an admin of the school this club
-- belongs to. Suspended schools give no rights.
create or replace function public.is_school_admin_of_club(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.clubs c
    join public.schools s on s.id = c.school_id
    join public.school_admins a on a.school_id = s.id
    where c.id = p_club_id and a.user_id = auth.uid()
      and s.status <> 'suspended')
$$;

-- ---------- 3. School admins get head coach rights in their clubs -----
-- Every rule that asks "is this person the head coach / a coach / a
-- member of this club?" now also says yes for the club's school admins.

create or replace function public.has_club_role(p_club_id uuid, p_roles public.club_role[])
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.club_members m
    where m.club_id = p_club_id and m.user_id = auth.uid() and m.role = any (p_roles)
      and public.membership_is_current(m.club_id, m.user_id, m.role)
  )
  or ('head_coach' = any (p_roles) and public.is_school_admin_of_club(p_club_id))
$$;

create or replace function public.is_club_member(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.club_members m
    where m.club_id = p_club_id and m.user_id = auth.uid()
      and public.membership_is_current(m.club_id, m.user_id, m.role)
  )
  or public.is_school_admin_of_club(p_club_id)
$$;

create or replace function public.can_manage_groups(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.club_members
    where club_id = p_club_id and user_id = auth.uid()
      and (role = 'head_coach' or (role = 'assistant_coach' and can_create_groups))
  )
  or public.is_school_admin_of_club(p_club_id)
$$;

create or replace function public.can_move_swimmers(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.club_members
    where club_id = p_club_id and user_id = auth.uid()
      and (role = 'head_coach' or (role = 'assistant_coach' and can_move_swimmers))
  )
  or public.is_school_admin_of_club(p_club_id)
$$;

-- ---------- 4. One club per coach inside a school ---------------------

create or replace function public.check_one_club_per_school()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_school uuid;
begin
  if new.role not in ('head_coach', 'assistant_coach') then
    return new;
  end if;
  select school_id into v_school from public.clubs where id = new.club_id;
  if v_school is not null and exists (
    select 1 from public.club_members m
    join public.clubs c on c.id = m.club_id
    where m.user_id = new.user_id and m.club_id <> new.club_id
      and m.role in ('head_coach', 'assistant_coach')
      and c.school_id = v_school
  ) then
    raise exception 'This coach already coaches another club in the same school. A coach can be in only one club of a school.';
  end if;
  return new;
end;
$$;

drop trigger if exists club_members_one_club_per_school on public.club_members;
create trigger club_members_one_club_per_school
  before insert or update of role, club_id on public.club_members
  for each row execute function public.check_one_club_per_school();

-- Coaches who would be in two clubs of this school if this club joined it.
create or replace function public.school_coach_clashes(p_school_id uuid, p_club_id uuid)
returns integer language sql stable security definer set search_path = public as $$
  select count(distinct m.user_id)::integer
    from public.club_members m
    join public.club_members o on o.user_id = m.user_id and o.club_id <> m.club_id
    join public.clubs oc on oc.id = o.club_id
   where m.club_id = p_club_id
     and m.role in ('head_coach', 'assistant_coach')
     and o.role in ('head_coach', 'assistant_coach')
     and oc.school_id = p_school_id
$$;

-- ---------- 5. Signing up, approving, adding clubs --------------------

create or replace function public.register_school(p_name text, p_country text default 'PH')
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_school uuid;
begin
  if v_name = '' then
    raise exception 'Please enter your school''s name.';
  end if;
  if exists (
    select 1 from public.school_admins a join public.schools s on s.id = a.school_id
    where a.user_id = v_user and s.status = 'pending'
  ) then
    raise exception 'You already have a school waiting for approval. Please wait until it is approved before registering another.';
  end if;
  begin
    insert into public.schools (name, country, created_by)
    values (v_name, coalesce(nullif(trim(p_country), ''), 'PH'), v_user)
    returning id into v_school;
  exception when unique_violation then
    raise exception 'A school called "%" is already registered.', v_name;
  end;
  insert into public.school_admins (school_id, user_id, added_by) values (v_school, v_user, v_user);
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (v_school, v_user, 'school_registered', jsonb_build_object('name', v_name));
  return v_school;
end;
$$;

-- The app owner approves a school. Its clubs that were waiting go live too.
create or replace function public.approve_school(p_school_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
begin
  perform public.require_signed_in();
  if not public.is_superadmin() then
    raise exception 'Only the app owner can approve schools.' using errcode = '42501';
  end if;
  update public.schools
     set status = 'approved', approved_at = now(), approved_by = auth.uid()
   where id = p_school_id;
  if not found then
    raise exception 'School not found.';
  end if;
  for v_club in
    update public.clubs set status = 'approved', approved_at = now(), approved_by = auth.uid()
     where school_id = p_school_id and status = 'pending'
    returning id
  loop
    perform public.write_audit(v_club, 'club_approved', jsonb_build_object('with_school', p_school_id));
  end loop;
  insert into public.school_audit_log (school_id, actor_id, action)
  values (p_school_id, auth.uid(), 'school_approved');
end;
$$;

-- A school admin adds a club. It starts with no head coach: the admin
-- invites a coach with the usual coach code, then hands them the head
-- coach role (transfer_head_coach).
create or replace function public.create_school_club(
  p_school_id  uuid,
  p_name       text,
  p_timezone   text default 'Asia/Manila',
  p_team_names text[] default '{}'
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_school public.schools;
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_club uuid;
begin
  select * into v_school from public.schools where id = p_school_id;
  if v_school.id is null or not public.is_school_admin(p_school_id) then
    raise exception 'Only an admin of this school can add clubs to it.' using errcode = '42501';
  end if;
  if v_name = '' then
    raise exception 'Please enter the club''s name.';
  end if;
  begin
    insert into public.clubs (name, country, timezone, created_by, team_names, school_id,
                              status, approved_at, approved_by)
    values (v_name, v_school.country, coalesce(p_timezone, 'Asia/Manila'), v_user,
            public.clean_team_names(p_team_names), p_school_id,
            case when v_school.status = 'approved' then 'approved' else 'pending' end::public.club_status,
            case when v_school.status = 'approved' then now() end,
            case when v_school.status = 'approved' then v_school.approved_by end)
    returning id into v_club;
  exception when unique_violation then
    raise exception 'A club called "%" is already registered.', v_name;
  end;
  perform public.write_audit(v_club, 'club_registered',
    jsonb_build_object('name', v_name, 'school_id', p_school_id));
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (p_school_id, v_user, 'club_added', jsonb_build_object('club_id', v_club, 'name', v_name));
  return v_club;
end;
$$;

-- Lets the head coach role go to a coach of a club that has no head
-- coach yet (a new school club), as well as the usual handover.
create or replace function public.transfer_head_coach(p_club_id uuid, p_new_head_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_old uuid;
begin
  perform public.require_signed_in();
  if not (public.is_head_coach(p_club_id) or public.is_superadmin()) then
    raise exception 'Only the head coach, a school admin or the app owner can do this.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.club_members
                 where club_id = p_club_id and user_id = p_new_head_user_id and role = 'assistant_coach') then
    raise exception 'The new head coach must already be a coach in this club.';
  end if;

  select user_id into v_old from public.club_members
   where club_id = p_club_id and role = 'head_coach' for update;

  update public.club_members set role = 'assistant_coach'
   where club_id = p_club_id and role = 'head_coach';
  update public.club_members
     set role = 'head_coach', can_create_groups = false, can_move_swimmers = false
   where club_id = p_club_id and user_id = p_new_head_user_id and role = 'assistant_coach';

  perform public.write_audit(p_club_id, 'head_coach_transferred',
    jsonb_build_object('from', v_old, 'to', p_new_head_user_id,
                       'by_superadmin', public.is_superadmin(),
                       'by_school_admin', public.is_school_admin_of_club(p_club_id)));
end;
$$;

-- ---------- 6. Codes: more admins, clubs joining ----------------------

create or replace function public.create_school_code(p_school_id uuid, p_kind public.school_code_kind)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_code text;
begin
  perform public.require_signed_in();
  if not public.is_school_admin(p_school_id) then
    raise exception 'Only an admin of this school can make codes for it.' using errcode = '42501';
  end if;
  if p_kind is null then
    raise exception 'Choose what the code is for.';
  end if;
  loop
    v_code := public.generate_code();
    exit when not exists (select 1 from public.school_codes where code = v_code)
          and not exists (select 1 from public.invite_codes where code = v_code);
  end loop;
  insert into public.school_codes (school_id, kind, code, created_by)
  values (p_school_id, p_kind, v_code, auth.uid());
  return v_code;
end;
$$;

-- Finds a usable code and locks it. Shared by the two "redeem" actions.
create or replace function public.take_school_code(p_code text, p_kind public.school_code_kind)
returns public.school_codes language plpgsql security definer set search_path = public as $$
declare
  v_clean text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  v_row public.school_codes;
begin
  if length(v_clean) <> 8 then
    raise exception 'That code doesn''t look right. Codes have 8 letters and numbers.';
  end if;
  v_clean := substr(v_clean, 1, 4) || '-' || substr(v_clean, 5, 4);
  select * into v_row from public.school_codes where code = v_clean and kind = p_kind for update;
  if v_row.id is null or v_row.used_at is not null or v_row.expires_at < now()
     or (select status from public.schools where id = v_row.school_id) = 'suspended' then
    raise exception 'This code is not valid or has expired. Ask the school for a new one.';
  end if;
  update public.school_codes set used_at = now(), used_by = auth.uid() where id = v_row.id;
  return v_row;
end;
$$;

create or replace function public.join_school_as_admin(p_code text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_row public.school_codes;
begin
  v_row := public.take_school_code(p_code, 'admin');
  insert into public.school_admins (school_id, user_id, added_by)
  values (v_row.school_id, v_user, v_row.created_by)
  on conflict do nothing;
  insert into public.school_audit_log (school_id, actor_id, action)
  values (v_row.school_id, v_user, 'admin_joined');
  return v_row.school_id;
end;
$$;

-- The head coach of a club that has no school brings it into a school.
create or replace function public.join_school_with_club(p_club_id uuid, p_code text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_club public.clubs;
  v_row public.school_codes;
  v_school public.schools;
  v_clash integer;
begin
  select * into v_club from public.clubs where id = p_club_id for update;
  if v_club.id is null or not exists (
    select 1 from public.club_members
    where club_id = p_club_id and user_id = v_user and role = 'head_coach') then
    raise exception 'Only the head coach of this club can bring it into a school.' using errcode = '42501';
  end if;
  if v_club.school_id is not null then
    raise exception 'This club is already part of a school. Leave that school first.';
  end if;
  v_row := public.take_school_code(p_code, 'club_join');
  select * into v_school from public.schools where id = v_row.school_id;
  v_clash := public.school_coach_clashes(v_school.id, p_club_id);
  if v_clash > 0 then
    raise exception '% of your coaches already coach another club in this school. A coach can be in only one club of a school.', v_clash;
  end if;
  update public.clubs
     set school_id = v_school.id,
         status = case when status = 'pending' and v_school.status = 'approved' then 'approved' else status end,
         approved_at = case when status = 'pending' and v_school.status = 'approved' then now() else approved_at end
   where id = p_club_id;
  perform public.write_audit(p_club_id, 'club_joined_school', jsonb_build_object('school_id', v_school.id));
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (v_school.id, v_user, 'club_joined', jsonb_build_object('club_id', p_club_id, 'name', v_club.name));
  return v_school.id;
end;
$$;

-- A club leaves its school (its head coach, a school admin, or the app
-- owner). A club needs its own head coach before it can leave.
create or replace function public.leave_school(p_club_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club public.clubs;
begin
  perform public.require_signed_in();
  select * into v_club from public.clubs where id = p_club_id for update;
  if v_club.id is null or v_club.school_id is null then
    raise exception 'This club is not part of a school.';
  end if;
  if not (public.is_head_coach(p_club_id) or public.is_superadmin()) then
    raise exception 'Only the head coach, a school admin or the app owner can do this.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.club_members where club_id = p_club_id and role = 'head_coach') then
    raise exception 'Give this club a head coach first, so someone can run it after it leaves the school.';
  end if;
  update public.clubs set school_id = null where id = p_club_id;
  perform public.write_audit(p_club_id, 'club_left_school', jsonb_build_object('school_id', v_club.school_id));
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (v_club.school_id, auth.uid(), 'club_left', jsonb_build_object('club_id', p_club_id, 'name', v_club.name));
end;
$$;

-- An admin removes another admin, or steps down. The last admin stays.
create or replace function public.remove_school_admin(p_school_id uuid, p_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only an admin of this school or the app owner can do this.' using errcode = '42501';
  end if;
  if (select count(*) from public.school_admins where school_id = p_school_id) <= 1 then
    raise exception 'A school needs at least one admin. Add another admin first.';
  end if;
  delete from public.school_admins where school_id = p_school_id and user_id = p_user_id;
  if not found then
    raise exception 'That person is not an admin of this school.';
  end if;
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (p_school_id, auth.uid(), 'admin_removed', jsonb_build_object('user_id', p_user_id));
end;
$$;

-- ---------- 7. Privacy rules ------------------------------------------

alter table public.schools enable row level security;
alter table public.school_admins enable row level security;
alter table public.school_codes enable row level security;
alter table public.school_audit_log enable row level security;

drop policy if exists "Admins and members see their school" on public.schools;
create policy "Admins and members see their school" on public.schools
  for select to authenticated using (
    public.is_school_admin(id) or public.is_superadmin()
    or exists (select 1 from public.clubs c where c.school_id = schools.id and public.is_club_member(c.id))
  );

drop policy if exists "Admins rename their school" on public.schools;
create policy "Admins rename their school" on public.schools
  for update to authenticated using (public.is_school_admin(id)) with check (public.is_school_admin(id));

drop policy if exists "Admins see their school's admins" on public.school_admins;
create policy "Admins see their school's admins" on public.school_admins
  for select to authenticated using (
    user_id = auth.uid() or public.is_school_admin(school_id) or public.is_superadmin()
  );

drop policy if exists "Admins see their school's codes" on public.school_codes;
create policy "Admins see their school's codes" on public.school_codes
  for select to authenticated using (public.is_school_admin(school_id));

drop policy if exists "Admins cancel unused codes" on public.school_codes;
create policy "Admins cancel unused codes" on public.school_codes
  for delete to authenticated using (public.is_school_admin(school_id) and used_at is null);

drop policy if exists "Admins see their school's log" on public.school_audit_log;
create policy "Admins see their school's log" on public.school_audit_log
  for select to authenticated using (public.is_school_admin(school_id) or public.is_superadmin());

-- School admins see the profiles (name, email, phone) of people in their
-- clubs, like a head coach; members of a school club see its admins.
drop policy if exists "School admins see people in their clubs" on public.profiles;
create policy "School admins see people in their clubs" on public.profiles
  for select to authenticated using (
    exists (select 1 from public.club_members m
            where m.user_id = profiles.id and public.is_school_admin_of_club(m.club_id))
    or exists (select 1 from public.school_admins a
               where a.user_id = profiles.id and public.is_school_admin(a.school_id))
  );

revoke all on public.schools, public.school_admins, public.school_codes, public.school_audit_log from anon;
revoke insert, update, delete on public.schools, public.school_admins, public.school_codes, public.school_audit_log from authenticated;
grant select on public.schools, public.school_admins, public.school_codes, public.school_audit_log to authenticated;
grant update (name) on public.schools to authenticated;
grant delete on public.school_codes to authenticated;

-- ---------- 8. Who can call what --------------------------------------

revoke execute on function
  public.is_school_admin(uuid),
  public.is_school_admin_of_club(uuid),
  public.check_one_club_per_school(),
  public.school_coach_clashes(uuid, uuid),
  public.register_school(text, text),
  public.approve_school(uuid),
  public.create_school_club(uuid, text, text, text[]),
  public.create_school_code(uuid, public.school_code_kind),
  public.take_school_code(text, public.school_code_kind),
  public.join_school_as_admin(text),
  public.join_school_with_club(uuid, text),
  public.leave_school(uuid),
  public.remove_school_admin(uuid, uuid)
from public, anon;

-- Internal helpers: only used inside other actions.
revoke execute on function
  public.check_one_club_per_school(),
  public.school_coach_clashes(uuid, uuid),
  public.take_school_code(text, public.school_code_kind)
from authenticated;

grant execute on function
  public.is_school_admin(uuid),
  public.is_school_admin_of_club(uuid),
  public.register_school(text, text),
  public.approve_school(uuid),
  public.create_school_club(uuid, text, text, text[]),
  public.create_school_code(uuid, public.school_code_kind),
  public.join_school_as_admin(text),
  public.join_school_with_club(uuid, text),
  public.leave_school(uuid),
  public.remove_school_admin(uuid, uuid),
  public.transfer_head_coach(uuid, uuid)
to authenticated;
