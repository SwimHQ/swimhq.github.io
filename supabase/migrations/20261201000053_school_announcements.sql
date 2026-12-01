-- =====================================================================
-- SwimHQ update: school announcements
-- =====================================================================
-- Plain-English summary:
--   * A school admin writes one announcement and it goes to everyone in
--     the school's clubs (or only the clubs they pick): coaches, swimmers
--     and parents. It shows in the bell and as a phone notification.
--   * The school keeps a list of what it sent.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create table if not exists public.school_announcements (
  id         uuid primary key default gen_random_uuid(),
  school_id  uuid not null references public.schools (id) on delete cascade,
  title      text not null check (length(trim(title)) between 1 and 120),
  body       text not null default '' check (length(body) <= 2000),
  club_ids   uuid[] not null default '{}',  -- empty = every club
  sent_to    integer not null default 0,    -- how many people got it
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists school_announcements_school_idx
  on public.school_announcements (school_id, created_at desc);

alter table public.school_announcements enable row level security;

drop policy if exists "Admins see their school's announcements" on public.school_announcements;
create policy "Admins see their school's announcements" on public.school_announcements
  for select to authenticated using (public.is_school_admin(school_id) or public.is_superadmin());

revoke all on public.school_announcements from anon;
revoke insert, update, delete on public.school_announcements from authenticated;
grant select on public.school_announcements to authenticated;

-- Announcements are a new kind of notification.
alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement'));

create or replace function public.post_school_announcement(
  p_school_id uuid,
  p_title     text,
  p_body      text default '',
  p_club_ids  uuid[] default '{}'
)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_title text := trim(coalesce(p_title, ''));
  v_body  text := trim(coalesce(p_body, ''));
  v_clubs uuid[];
  v_id    uuid;
  v_count integer;
begin
  perform public.require_signed_in();
  if not public.is_school_admin(p_school_id) then
    raise exception 'Only an admin of this school can send announcements.' using errcode = '42501';
  end if;
  if v_title = '' then
    raise exception 'Type a title.';
  end if;
  if length(v_title) > 120 or length(v_body) > 2000 then
    raise exception 'The announcement is too long.';
  end if;
  select array_agg(id) into v_clubs from public.clubs
   where school_id = p_school_id
     and (coalesce(cardinality(p_club_ids), 0) = 0 or id = any (p_club_ids));
  if v_clubs is null then
    raise exception 'Pick at least one club of this school.';
  end if;

  insert into public.school_announcements (school_id, title, body, club_ids, created_by)
  values (p_school_id, v_title, v_body, coalesce(p_club_ids, '{}'), auth.uid())
  returning id into v_id;

  -- One notification per person, even if they are in two clubs.
  insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
  select distinct on (m.user_id) m.user_id, m.club_id, 'announcement', v_title, v_body,
         jsonb_build_object('announcement_id', v_id, 'school_id', p_school_id),
         'announcement:' || v_id
    from public.club_members m
   where m.club_id = any (v_clubs)
     and m.user_id <> auth.uid()
     and public.membership_is_current(m.club_id, m.user_id, m.role)
   order by m.user_id, m.club_id;
  get diagnostics v_count = row_count;

  update public.school_announcements set sent_to = v_count where id = v_id;
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (p_school_id, auth.uid(), 'announcement_sent',
          jsonb_build_object('announcement_id', v_id, 'title', v_title, 'sent_to', v_count));
  return v_count;
end;
$$;

revoke execute on function public.post_school_announcement(uuid, text, text, uuid[]) from public, anon;
grant execute on function public.post_school_announcement(uuid, text, text, uuid[]) to authenticated;
