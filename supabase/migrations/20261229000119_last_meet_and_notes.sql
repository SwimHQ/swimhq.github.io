-- =====================================================================
-- SwimHQ update: the last meet's report and attendance notes for parents
-- =====================================================================
-- Plain-English summary:
--   Coaches get a "Share with parents" button on the Meet report. Once a
--   coach taps it, parents see a "Last meet" card under "Next meet", and
--   can open the whole team's report for that meet: the same report
--   coaches make. Until then parents see nothing of it, and 7 days
--   later it goes away by itself (Miguel, 2026-12-29).
--
--   Parents still can't open other children's times anywhere else. The
--   two functions for it only ever answer for ONE meet, the newest one a coach
--   shared, and only for people in that club. The report holds what is
--   printed in it (name, boy or girl, event, seed and finals time, place,
--   DQ): no birthdays, no contact details.
--
--   Parents also see the note a coach writes with their child's attendance
--   mark ("Late: 5pm arrive"). Until now the app told coaches "Only
--   coaches see notes", so notes written BEFORE this update stay private.
--   A note is shared when it is written or changed from now on. Swimmers'
--   own logins still don't get notes. Put the new app online before
--   running this: it tells coaches that parents can read the note.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- The meet reports a coach shared with parents. No row = not shared.
create table if not exists public.shared_meet_reports (
  club_id    uuid not null references public.clubs (id) on delete cascade,
  meet_name  text not null,
  first_day  date not null,
  last_day   date not null,
  shared_by  uuid references auth.users (id) on delete set null,
  shared_at  timestamptz not null default now(),
  primary key (club_id, meet_name, first_day, last_day)
);
alter table public.shared_meet_reports enable row level security;
drop policy if exists "Coaches see shared meet reports" on public.shared_meet_reports;
create policy "Coaches see shared meet reports" on public.shared_meet_reports
  for select to authenticated using (
    club_id in (select public.my_coach_club_ids())
    or (select public.is_superadmin())
  );
revoke all on public.shared_meet_reports from public, anon, authenticated;
grant select on public.shared_meet_reports to authenticated;

-- The "Share with parents" button. Parents then see the report for 7
-- days (Miguel, 2026-12-29). Tapping it again in that time changes
-- nothing; after it, the 7 days start again.
drop function if exists public.share_meet_report(uuid, text, date, date, boolean);
create or replace function public.share_meet_report(
  p_club_id uuid, p_meet_name text, p_first_day date, p_last_day date)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_signed_in();
  if not coalesce(public.is_coach(p_club_id), false) then
    raise exception 'Only the club''s coaches can do that.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.result_imports i
                  where i.club_id = p_club_id and i.meet_name = p_meet_name
                    and i.swim_date = p_first_day
                    and coalesce(i.end_date, i.swim_date) = p_last_day) then
    raise exception 'That meet has no uploaded results any more.';
  end if;
  insert into public.shared_meet_reports as m (club_id, meet_name, first_day, last_day, shared_by)
  values (p_club_id, p_meet_name, p_first_day, p_last_day, auth.uid())
  on conflict (club_id, meet_name, first_day, last_day) do update
    set shared_at = now(), shared_by = excluded.shared_by
    where m.shared_at <= now() - interval '7 days';
end;
$$;
revoke all on function public.share_meet_report(uuid, text, date, date) from public, anon;
grant execute on function public.share_meet_report(uuid, text, date, date) to authenticated;

-- The newest meet whose report a coach shared in the last 7 days, while its times are still
-- there (undoing the upload takes the report away). The app can't call
-- this one.
create or replace function public.last_shared_meet(p_club_id uuid)
returns table (meet_name text, first_day date, last_day date)
language sql stable security definer set search_path = '' as $$
  select m.meet_name, m.first_day, m.last_day
    from public.shared_meet_reports m
   where m.club_id = p_club_id
     and m.shared_at > now() - interval '7 days'
     and exists (
       select 1 from public.swim_results r
        where r.club_id = m.club_id and r.meet_name = m.meet_name
          and r.swim_date between m.first_day and m.last_day)
   order by m.last_day desc, m.shared_at desc
   limit 1
$$;
revoke all on function public.last_shared_meet(uuid) from public, anon, authenticated;

-- For the card: the meet's name and days. No row when there is none.
create or replace function public.club_last_meet(p_club_id uuid)
returns table (meet_name text, first_day date, last_day date)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_signed_in();
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see that.' using errcode = '42501';
  end if;
  return query select * from public.last_shared_meet(p_club_id);
end;
$$;
revoke all on function public.club_last_meet(uuid) from public, anon;
grant execute on function public.club_last_meet(uuid) to authenticated;

-- For the report: every swim and DQ of that meet. "earlier" holds the
-- best time from before the meet for swims without a seed time, the same
-- way the coaches' report fills them in. Null when there is no meet.
create or replace function public.club_last_meet_report(p_club_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_meet record;
begin
  perform public.require_signed_in();
  if not (public.is_club_member(p_club_id) or public.is_superadmin()) then
    raise exception 'Only members of this club can see that.' using errcode = '42501';
  end if;
  select * into v_meet from public.last_shared_meet(p_club_id);
  if not found then
    return null;
  end if;
  return (
    with swims as (
      select r.swimmer_id, s.first_name, s.last_name, s.gender, r.course, r.stroke,
             r.distance, r.time_cs, r.seed_cs, r.place, r.division, r.event_group
        from public.swim_results r
        join public.swimmers s on s.id = r.swimmer_id
       where r.club_id = p_club_id and r.meet_name = v_meet.meet_name
         and r.swim_date between v_meet.first_day and v_meet.last_day
    ),
    dqs as (
      select d.swimmer_id, s.first_name, s.last_name, s.gender, d.course, d.stroke,
             d.distance, d.seed_cs, d.event_group
        from public.dq_swims d
        join public.swimmers s on s.id = d.swimmer_id
       where d.club_id = p_club_id and d.meet_name = v_meet.meet_name
         and d.swim_date between v_meet.first_day and v_meet.last_day
    ),
    earlier as (
      select r.swimmer_id, r.course, r.stroke, r.distance, min(r.time_cs) as time_cs
        from public.swim_results r
        join (select distinct w.swimmer_id, w.course, w.stroke, w.distance
                from swims w where w.seed_cs is null) n
          on n.swimmer_id = r.swimmer_id and n.course = r.course
         and n.stroke = r.stroke and n.distance = r.distance
       where r.swim_date < v_meet.first_day
       group by r.swimmer_id, r.course, r.stroke, r.distance
    )
    select jsonb_build_object(
      'meet_name', v_meet.meet_name,
      'first_day', v_meet.first_day,
      'last_day', v_meet.last_day,
      'swims', coalesce((select jsonb_agg(to_jsonb(w)) from swims w), '[]'),
      'dqs', coalesce((select jsonb_agg(to_jsonb(d)) from dqs d), '[]'),
      'earlier', coalesce((select jsonb_agg(to_jsonb(e)) from earlier e), '[]'))
  );
end;
$$;
revoke all on function public.club_last_meet_report(uuid) from public, anon;
grant execute on function public.club_last_meet_report(uuid) to authenticated;

-- ----- Attendance notes for parents ----------------------------------

-- False for every note that is there now.
alter table public.attendance
  add column if not exists note_for_parents boolean not null default false;

-- A new or changed note is for parents; saving a mark again with the same
-- old note keeps that note private.
create or replace function public.share_new_attendance_note()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.note_for_parents := new.note is not null;
  elsif new.note is distinct from old.note then
    new.note_for_parents := new.note is not null;
  else
    new.note_for_parents := old.note_for_parents;
  end if;
  return new;
end;
$$;
revoke all on function public.share_new_attendance_note() from public, anon, authenticated;

drop trigger if exists attendance_share_note on public.attendance;
create trigger attendance_share_note
  before insert or update on public.attendance
  for each row execute function public.share_new_attendance_note();

-- The same as before, with those notes for the swimmer's parents.
create or replace function public.swimmer_attendance(p_swimmer_id uuid, p_from date, p_to date)
returns table (
  session_id     uuid,
  session_date   date,
  start_time     time,
  end_time       time,
  label          text,
  group_name     text,
  status         text,
  excuse_reason  text,
  note           text,
  is_extra       boolean -- an extra (optional) session: counts as half
)
language plpgsql stable security definer set search_path = public
  set plan_cache_mode = force_custom_plan as $$
#variable_conflict use_column
declare
  v_club uuid;
  v_coach boolean;
  v_viewer boolean;  -- an admin of an organization that can only view
  v_family boolean;
  v_parent boolean;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id;
  v_viewer := public.is_school_viewer_of_club(v_club);
  if v_club is null or not (public.can_see_swimmer(p_swimmer_id) or public.is_superadmin() or v_viewer) then
    raise exception 'You can''t see this swimmer.' using errcode = '42501';
  end if;
  -- Teammates can see each other's records, but not each other's attendance.
  v_coach := public.is_coach(v_club) or public.is_superadmin();
  v_family := public.is_self_or_parent_of(p_swimmer_id);
  v_parent := exists (select 1 from public.parent_links l
                       where l.swimmer_id = p_swimmer_id and l.parent_user_id = auth.uid());
  if not (v_coach or v_family or v_viewer) then
    raise exception 'You can only see your own attendance.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select s.id, s.session_date, s.start_time, s.end_time, s.label, g.name,
         a.status::text, case when v_coach or v_family then a.excuse_reason::text end,
         case when v_coach or (v_parent and a.note_for_parents) then a.note end,
         public.is_extra_day(s.session_date, w.selected_from, w.selected_until)
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  left join public.weekly_sessions w on w.id = s.weekly_session_id
  where a.swimmer_id = p_swimmer_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or not public.is_extra_day(s.session_date, w.selected_from, w.selected_until))
  order by s.session_date desc, s.start_time desc;
end;
$$;
revoke execute on function public.swimmer_attendance(uuid, date, date) from public, anon;
grant execute on function public.swimmer_attendance(uuid, date, date) to authenticated;

commit;
