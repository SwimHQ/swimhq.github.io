-- =====================================================================
-- SwimHQ update: each club sets its own attendance rules
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can set:
--       1. What Late, Early-Up and Did not finish count for: nothing, a
--          quarter, half, three quarters or a full session.
--       2. Which of those three marks the coaches can pick.
--       3. The reasons for Excused: rename them, turn them off, or add up
--          to 3 of their own.
--       4. For how many days assistant coaches can still change
--          attendance. After that it is head coach only.
--   * Until they do, the club keeps the rules it has now: half, all marks,
--     Medical / School / Family and 7 days. Nothing changes by running this.
--   * No attendance mark is changed by this, or by changing a rule.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe. It
-- is all or nothing: if any line fails, nothing changes.
-- Run tell_parents_cant_make_it.sql before this one.
-- (If you ever run inactive_swimmers.sql, attendance_upload_old_days.sql,
-- meet_swimmers.sql, cant_make_it.sql or tell_parents_cant_make_it.sql
-- again, run this one after it.)
-- =====================================================================

begin;

do $$
begin
  if to_regprocedure('public.tell_parents_absence(uuid, uuid[], text, text)') is null then
    raise exception 'Run the file ending in tell_parents_cant_make_it.sql first, then this one.';
  end if;
end $$;

-- Room for 3 reasons of a club's own. Their names are in the rules below.
alter type public.excuse_reason add value if not exists 'own_1';
alter type public.excuse_reason add value if not exists 'own_2';
alter type public.excuse_reason add value if not exists 'own_3';

-- ----- 1. The rules ---------------------------------------------------

-- No row = the rules every club started with.
create table if not exists public.club_attendance_rules (
  club_id        uuid primary key references public.clubs (id) on delete cascade,
  late_worth     numeric not null default 0.5 check (late_worth in (0, 0.25, 0.5, 0.75, 1)),
  early_up_worth numeric not null default 0.5 check (early_up_worth in (0, 0.25, 0.5, 0.75, 1)),
  dnf_worth      numeric not null default 0.5 check (dnf_worth in (0, 0.25, 0.5, 0.75, 1)),
  -- Marks coaches can't pick any more. Old ones stay.
  marks_off      text[] not null default '{}'
                 check (marks_off <@ array['late', 'early_up', 'dnf']),
  -- [{"key": "medical", "label": "Medical", "on": true}, ...]
  reasons        jsonb not null,
  edit_days      integer not null default 7 check (edit_days between 1 and 366),
  updated_at     timestamptz not null default now(),
  updated_by     uuid references auth.users (id) on delete set null
);

alter table public.club_attendance_rules enable row level security;

drop policy if exists "Club members read the attendance rules" on public.club_attendance_rules;
create policy "Club members read the attendance rules" on public.club_attendance_rules
  for select to authenticated using (
    public.is_club_member(club_id) or public.is_superadmin()
    or public.is_school_viewer_of_club(club_id)
  );

-- Reading goes through the rule above; changes only through
-- set_attendance_rules() below.
revoke all on public.club_attendance_rules from public, anon, authenticated;
grant select on public.club_attendance_rules to authenticated;

-- Saves the club's own rules or (with null) goes back to the usual ones.
create or replace function public.set_attendance_rules(p_club_id uuid, p_rules jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_reason jsonb;
  v_keys text[] := '{}';
  v_on integer := 0;
begin
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change the attendance rules.' using errcode = '42501';
  end if;
  if p_rules is null or jsonb_typeof(p_rules) = 'null' then
    delete from public.club_attendance_rules where club_id = p_club_id;
    return;
  end if;

  if jsonb_typeof(p_rules->'reasons') is distinct from 'array'
     or jsonb_typeof(p_rules->'marks_off') is distinct from 'array' then
    raise exception 'Some of the rules are missing.';
  end if;
  for v_reason in select * from jsonb_array_elements(p_rules->'reasons') loop
    if v_reason->>'key' is null
       or v_reason->>'key' not in ('medical', 'school', 'family', 'own_1', 'own_2', 'own_3')
       or v_reason->>'key' = any (v_keys)
       or jsonb_typeof(v_reason->'on') is distinct from 'boolean' then
      raise exception 'Something is wrong with the reasons.';
    end if;
    if jsonb_typeof(v_reason->'label') is distinct from 'string'
       or length(trim(v_reason->>'label')) not between 1 and 24 then
      raise exception 'Every reason needs a name of up to 24 letters.';
    end if;
    v_keys := v_keys || (v_reason->>'key');
    v_on := v_on + (v_reason->>'on')::boolean::integer;
  end loop;
  if v_on = 0 then
    raise exception 'Keep at least one reason for Excused.';
  end if;

  insert into public.club_attendance_rules
    (club_id, late_worth, early_up_worth, dnf_worth, marks_off, reasons, edit_days, updated_at, updated_by)
  values
    (p_club_id, (p_rules->>'late_worth')::numeric, (p_rules->>'early_up_worth')::numeric,
     (p_rules->>'dnf_worth')::numeric,
     array(select jsonb_array_elements_text(p_rules->'marks_off')),
     p_rules->'reasons', (p_rules->>'edit_days')::integer, now(), v_user)
  on conflict (club_id) do update
    set late_worth = excluded.late_worth, early_up_worth = excluded.early_up_worth,
        dnf_worth = excluded.dnf_worth, marks_off = excluded.marks_off,
        reasons = excluded.reasons, edit_days = excluded.edit_days,
        updated_at = now(), updated_by = v_user;
end;
$$;

-- For how many days assistant coaches can change a session's attendance.
create or replace function public.attendance_edit_days(p_club_id uuid)
returns integer language sql stable security definer set search_path = public as $$
  select coalesce((select edit_days from public.club_attendance_rules where club_id = p_club_id), 7)
$$;

revoke all on function public.set_attendance_rules(uuid, jsonb) from public, anon;
grant execute on function public.set_attendance_rules(uuid, jsonb) to authenticated;
revoke all on function public.attendance_edit_days(uuid) from public, anon, authenticated;

-- ----- 2. Until when attendance can be changed ------------------------
-- The same as before, with the club's number of days instead of 7.

create or replace function public.require_attendance_taker(p_session_id uuid)
returns public.sessions language plpgsql stable security definer set search_path = public as $$
declare
  v_session public.sessions;
  v_today date;
begin
  perform public.require_signed_in();
  select * into v_session from public.sessions where id = p_session_id;
  if v_session.id is null then
    raise exception 'That session no longer exists.';
  end if;
  if not public.is_coach(v_session.club_id) then
    raise exception 'Only coaches can take attendance.' using errcode = '42501';
  end if;
  if v_session.status = 'cancelled' then
    raise exception 'This session was cancelled, so it can''t take attendance.';
  end if;
  v_today := public.club_today(v_session.club_id);
  if v_session.session_date > v_today then
    raise exception 'This session hasn''t happened yet. Take attendance on the day.';
  end if;
  if v_session.session_date < v_today - public.attendance_edit_days(v_session.club_id) and not public.is_head_coach(v_session.club_id) then
    raise exception 'This session was more than % days ago. Only the head coach can change it now.',
        public.attendance_edit_days(v_session.club_id)
      using errcode = '42501';
  end if;
  return v_session;
end;
$$;

create or replace function public.save_meet_swimmers(p_event_id uuid, p_swimmer_ids uuid[])
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_event public.events;
  v_ids uuid[];
  v_old uuid[];
  v_today date;
  v_from date;
  v_count integer := 0;
begin
  perform public.require_signed_in();
  select * into v_event from public.events where id = p_event_id;
  if v_event.id is null then
    raise exception 'That event no longer exists.';
  end if;
  if not public.is_coach(v_event.club_id) then
    raise exception 'Only coaches can pick who is going.' using errcode = '42501';
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids
    from unnest(coalesce(p_swimmer_ids, '{}')) x where x is not null;
  if v_event.kind <> 'meet' and cardinality(v_ids) > 0 then
    raise exception 'Only meets have swimmers going.';
  end if;
  if exists (
    select 1 from unnest(v_ids) x
    where not exists (select 1 from public.swimmers
                      where id = x and club_id = v_event.club_id and status <> 'left')
  ) then
    raise exception 'Pick swimmers from this club.';
  end if;

  v_today := public.club_today(v_event.club_id);
  -- The club's edit rule: older marks are left alone unless it's the head coach.
  v_from := case when public.is_head_coach(v_event.club_id) then '-infinity'::date else v_today - public.attendance_edit_days(v_event.club_id) end;

  select coalesce(array_agg(swimmer_id), '{}') into v_old
    from public.event_swimmers where event_id = v_event.id;

  -- Take back the meet's marks for swimmers taken off the list, and for
  -- days no longer part of the meet.
  perform public.take_back_meet_marks(array(
    select a.id from public.attendance a
    join public.sessions s on s.id = a.session_id
    where a.event_id = v_event.id
      and s.session_date >= v_from
      and (not (a.swimmer_id = any (v_ids))
           or s.session_date not between v_event.start_date and v_event.end_date)));

  delete from public.event_swimmers where event_id = v_event.id and not (swimmer_id = any (v_ids));
  insert into public.event_swimmers (event_id, club_id, swimmer_id, added_by)
  select v_event.id, v_event.club_id, x, auth.uid() from unnest(v_ids) x
  on conflict do nothing;

  -- Just added: fill "not taken" and replace Absent. Already on the list:
  -- only fill "not taken" (e.g. new days), so a coach's Absent stays.
  v_count := public.apply_meet_marks(v_event.id,
               array(select x from unnest(v_ids) x where not (x = any (v_old))), v_from, v_today, true)
           + public.apply_meet_marks(v_event.id,
               array(select x from unnest(v_ids) x where x = any (v_old)), v_from, v_today, false);
  return v_count;
end;
$$;

create or replace function public.import_attendance_sheet(
  p_club_id uuid,
  p_marks jsonb,
  p_replace boolean default false,
  p_aliases jsonb default '[]'
)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_today date;
  v_head boolean;
  v_mark jsonb;
  v_swimmer uuid;
  v_day date;
  v_status public.attendance_status;
  v_group uuid;
  v_session uuid;
  v_rows integer;
  v_saved integer := 0;
  v_kept integer := 0;
  v_added integer := 0;
  v_no_group integer := 0;
  v_too_old integer := 0;
  v_not_yet integer := 0;
  v_fill_only boolean;
  v_edit_days integer := public.attendance_edit_days(p_club_id);
begin
  perform public.require_signed_in();
  if not public.is_coach(p_club_id) then
    raise exception 'Only coaches can upload attendance.' using errcode = '42501';
  end if;
  if p_marks is null or jsonb_typeof(p_marks) <> 'array' or jsonb_array_length(p_marks) = 0 then
    raise exception 'Nothing to save.';
  end if;
  if jsonb_array_length(p_marks) > 20000 then
    raise exception 'That sheet is too big. Upload one month at a time.';
  end if;
  v_today := public.club_today(p_club_id);
  v_head := public.is_head_coach(p_club_id);

  for v_mark in select * from jsonb_array_elements(p_marks) loop
    v_swimmer := (v_mark ->> 'swimmer_id')::uuid;
    v_day := (v_mark ->> 'day')::date;
    v_status := (v_mark ->> 'status')::public.attendance_status;
    if v_status = 'excused' then
      raise exception 'Excused marks need a reason, so they can''t come from a sheet.';
    end if;
    select coalesce(public.swimmer_group_on(s.id, v_day), s.current_group_id)
      into v_group
      from public.swimmers s
     where s.id = v_swimmer and s.club_id = p_club_id;
    if not found then
      raise exception 'A swimmer on this sheet isn''t in this club.';
    end if;

    -- Today and later: take attendance on the day instead.
    if v_day >= v_today then
      v_not_yet := v_not_yet + 1;
      continue;
    end if;
    -- Longer ago than coaches may edit: other coaches only fill days with no mark yet
    -- (changing an old mark stays head coach only).
    v_fill_only := v_day < v_today - v_edit_days and not v_head;
    if v_group is null then
      v_no_group := v_no_group + 1;
      continue;
    end if;

    -- That day's session the swimmer was expected at (the first one).
    select s.id into v_session
      from public.sessions s
     where s.group_id = v_group and s.session_date = v_day and s.status = 'scheduled'
     order by public.expected_at_session(s.id, v_swimmer) desc, s.start_time
     limit 1;
    if v_session is null then
      insert into public.sessions
        (club_id, group_id, session_date, start_time, end_time, label, created_by)
      select p_club_id, v_group, v_day,
             coalesce(w.start_time, '06:00'), coalesce(w.end_time, '08:00'),
             'From attendance sheet', auth.uid()
        from (select 1) one
        left join lateral (
          select ws.start_time, ws.end_time from public.weekly_sessions ws
           where ws.group_id = v_group
           order by (ws.weekday = extract(isodow from v_day)) desc, ws.start_time
           limit 1) w on true
      returning id into v_session;
      v_added := v_added + 1;
    end if;

    if p_replace and not v_fill_only then
      insert into public.attendance
        (club_id, session_id, swimmer_id, status, marked_by, marked_at)
      values (p_club_id, v_session, v_swimmer, v_status, auth.uid(), now())
      on conflict (session_id, swimmer_id) do update
        set status = excluded.status,
            excuse_reason = null,
            marked_by = excluded.marked_by,
            marked_at = excluded.marked_at
        where attendance.status is distinct from excluded.status;
      get diagnostics v_rows = row_count;
      -- A mark that was already the same counts as saved too.
      v_saved := v_saved + 1;
    else
      insert into public.attendance
        (club_id, session_id, swimmer_id, status, marked_by, marked_at)
      values (p_club_id, v_session, v_swimmer, v_status, auth.uid(), now())
      on conflict (session_id, swimmer_id) do nothing;
      get diagnostics v_rows = row_count;
      if v_rows = 1 then
        v_saved := v_saved + 1;
      elsif v_fill_only and p_replace then
        -- Wanted to replace an old mark: head coach only.
        v_too_old := v_too_old + 1;
      else
        v_kept := v_kept + 1;
      end if;
    end if;
  end loop;

  -- Names the coach linked by hand are remembered for next time (shared
  -- with the results upload).
  insert into public.swimmer_name_aliases (club_id, name_key, swimmer_id, created_by)
  select distinct on (a->>'name_key') p_club_id, a->>'name_key', s.id, auth.uid()
    from jsonb_array_elements(coalesce(p_aliases, '[]')) a
    join public.swimmers s on s.id = (a->>'swimmer_id')::uuid and s.club_id = p_club_id
   where length(coalesce(a->>'name_key', '')) > 0
  on conflict (club_id, name_key) do update set swimmer_id = excluded.swimmer_id;

  return jsonb_build_object(
    'saved', v_saved,
    'kept', v_kept,
    'sessions_added', v_added,
    'no_group', v_no_group,
    'too_old', v_too_old,
    'not_yet', v_not_yet);
end;
$$;

-- ----- 3. "Can't make it" accepts the club's own reasons ---------------

create or replace function public.report_absence(
  p_swimmer_id uuid, p_session_ids uuid[], p_reason text, p_note text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_session public.sessions;
  v_id uuid;
  v_count integer := 0;
  v_note text := nullif(trim(p_note), '');
  v_new uuid[] := '{}';
begin
  if length(v_note) > 200 then
    raise exception 'Please keep the message to 200 letters.';
  end if;
  if p_reason is null or p_reason not in (
    select unnest(enum_range(null::public.excuse_reason))::text) then
    raise exception 'Pick a reason.';
  end if;
  if coalesce(cardinality(p_session_ids), 0) = 0 then
    raise exception 'Pick at least one training session.';
  end if;
  if cardinality(p_session_ids) > 60 then
    raise exception 'Pick up to 60 sessions at a time.';
  end if;
  for v_id in select distinct x from unnest(p_session_ids) x loop
    v_session := public.require_open_absence(p_swimmer_id, v_id);
    if v_session.status = 'cancelled' then
      raise exception 'The % session was cancelled, so there is nothing to miss.',
        to_char(v_session.session_date, 'Dy DD Mon');
    end if;
    if not ((public.swimmer_group_on(p_swimmer_id, v_session.session_date) is not distinct from v_session.group_id
             and public.expected_at_session(v_id, p_swimmer_id))
            or public.ticked_at_session(v_id, p_swimmer_id)) then
      raise exception 'The % session isn''t one of this swimmer''s sessions.',
        to_char(v_session.session_date, 'Dy DD Mon');
    end if;
    -- Saying exactly the same thing again is no news for the parents.
    if not exists (select 1 from public.absence_notices
                    where session_id = v_id and swimmer_id = p_swimmer_id
                      and reason::text = p_reason and note is not distinct from v_note) then
      v_new := v_new || v_id;
    end if;
    insert into public.absence_notices (session_id, swimmer_id, club_id, reason, note, created_by)
    values (v_id, p_swimmer_id, v_session.club_id, p_reason::public.excuse_reason, v_note, auth.uid())
    on conflict (session_id, swimmer_id) do update
      set reason = excluded.reason, note = excluded.note, created_by = excluded.created_by, created_at = now();
    v_count := v_count + 1;
  end loop;
  perform public.tell_parents_absence(p_swimmer_id, v_new, p_reason, v_note);
  return v_count;
end;
$$;

-- The alert to the parents uses the club's name for the reason.
create or replace function public.tell_parents_absence(
  p_swimmer_id uuid, p_session_ids uuid[], p_reason text, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_swimmer public.swimmers;
  v_days text;
  v_total integer;
begin
  select * into v_swimmer from public.swimmers where id = p_swimmer_id;
  if v_swimmer.user_id is distinct from auth.uid() or auth.uid() is null
     or coalesce(cardinality(p_session_ids), 0) = 0 then
    return;
  end if;
  -- "Thu 31 Dec, 5:30 PM; Fri 1 Jan, 5:30 PM and 2 more"
  select string_agg(to_char(session_date, 'Dy FMDD Mon') || ', ' || to_char(start_time, 'FMHH12:MI AM'),
                    '; ' order by session_date, start_time) filter (where n <= 3), count(*)
    into v_days, v_total
    from (select session_date, start_time, row_number() over (order by session_date, start_time, id) as n
            from public.sessions where id = any (p_session_ids)) s;
  if v_total > 3 then
    v_days := v_days || ' and ' || (v_total - 3) || ' more';
  end if;
  insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
  select distinct l.parent_user_id, v_swimmer.club_id, 'absence', p_swimmer_id,
         v_swimmer.first_name || case when p_reason is null then ' can make training after all'
                                      else ' can''t make training' end,
         v_days || '.' || case when p_reason is null then '' else ' Reason: ' || coalesce(
             (select r->>'label' from public.club_attendance_rules c, jsonb_array_elements(c.reasons) r
               where c.club_id = v_swimmer.club_id and r->>'key' = p_reason), initcap(p_reason))
           || case when p_note is null then '.' else ' - ' || p_note end end,
         '{}'::jsonb, 'absence:' || p_swimmer_id || ':' || gen_random_uuid()
    from public.parent_links l
   where l.swimmer_id = p_swimmer_id and l.parent_user_id <> auth.uid();
end;
$$;

-- ----- 4. What Late, Early-Up and Did not finish count for -------------
-- The same sums as before, with the club's numbers instead of half.

create or replace function public.school_club_stats(p_school_id uuid, p_from date, p_to date)
returns table (
  club_id        uuid,
  club_name      text,
  club_status    text,
  swimmers       integer,  -- active swimmers today
  groups         integer,  -- groups not archived
  coaches        integer,  -- head + assistant coaches
  sessions       integer,  -- sessions held in the range (not cancelled)
  marks          integer,  -- attendance marks that count (not Excused)
  attendance_pct numeric,  -- Present/Competition = 1, Late/Early-Up/DNF as the club counts them (usually half); extra sessions half
  pb_swims       integer,  -- swims in the range faster than the old best
  pb_swimmers    integer,  -- swimmers with at least one of those
  avg_drop_pct   numeric   -- average % faster on those swims
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only the school''s admins can see this.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  with clubs as (
    select c.id, c.name, c.status::text as status
      from public.clubs c where c.id in (select public.school_club_ids(p_school_id))
  ),
  marks as (
    select a.club_id,
           count(*) filter (where a.status <> 'excused') as counted,
           -- An extra session they came to adds half to both sides.
           sum(case when x.is_extra then 0.5 else 1 end) filter (where a.status <> 'excused') as out_of,
           sum(case when x.is_extra then 0.5
                    when a.status::text in ('present', 'competition') then 1.0
                    when a.status = 'late' then coalesce(ar.late_worth, 0.5)
                    when a.status = 'early_up' then coalesce(ar.early_up_worth, 0.5)
                    when a.status = 'dnf' then coalesce(ar.dnf_worth, 0.5)
                    else 0 end) filter (where a.status <> 'excused') as score
      from public.attendance a
      join public.sessions s on s.id = a.session_id
      join public.groups g on g.id = s.group_id
      left join public.weekly_sessions w on w.id = s.weekly_session_id
      left join public.club_attendance_rules ar on ar.club_id = a.club_id
      cross join lateral (select public.is_extra_day(s.session_date, w.selected_from, w.selected_until) as is_extra) x
     where a.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and not g.left_out_of_attendance
       and (a.status <> 'absent' or not x.is_extra)
       -- Days when they were inactive don't count.
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = a.swimmer_id and public.in_break(b, s.session_date))
     group by a.club_id
  ),
  held as (
    select s.club_id, count(*) as n
      from public.sessions s
     where s.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and s.status <> 'cancelled'
     group by s.club_id
  ),
  swims as (
    select r.club_id, r.swimmer_id, r.time_cs,
           (select min(o.time_cs) from public.swim_results o
             where o.swimmer_id = r.swimmer_id and o.course = r.course
               and o.stroke = r.stroke and o.distance = r.distance
               and o.swim_date < r.swim_date) as old_best
      from public.swim_results r
     where r.club_id in (select id from clubs)
       and r.swim_date between p_from and p_to
       and r.source <> 'transfer'  -- times copied over when a swimmer moved clubs
  ),
  pbs as (
    select club_id,
           count(*) as n,
           count(distinct swimmer_id) as people,
           avg((old_best - time_cs) * 100.0 / old_best) as drop
      from swims
     where old_best is not null and time_cs < old_best
     group by club_id
  )
  select c.id, c.name, c.status,
         (select count(*) from public.swimmers sw where sw.club_id = c.id and sw.status = 'active')::integer,
         (select count(*) from public.groups g where g.club_id = c.id and g.archived_at is null)::integer,
         (select count(*) from public.club_members m where m.club_id = c.id
            and m.role in ('head_coach', 'assistant_coach'))::integer,
         coalesce(h.n, 0)::integer,
         coalesce(m.counted, 0)::integer,
         case when coalesce(m.counted, 0) > 0 then round(m.score * 100.0 / m.out_of, 1) end,
         coalesce(p.n, 0)::integer,
         coalesce(p.people, 0)::integer,
         round(p.drop, 2)
    from clubs c
    left join marks m on m.club_id = c.id
    left join held h on h.club_id = c.id
    left join pbs p on p.club_id = c.id
   order by c.name;
end;
$$;

create or replace function public.work_out_playday(p_club_id uuid, p_team_id uuid default null)
returns table (
  team_id      uuid,
  group_ids    uuid[],
  group_names  text[],
  goal         integer,
  always_fun   boolean,
  percent      integer,  -- rounded down, so 59.9 never looks like 60. Null: nothing marked yet
  is_final     boolean,  -- the week's score won't grow any more
  is_playday   boolean,  -- the goal is reached (or always fun)
  saturday     date,
  saturday_group_ids uuid[]  -- the groups with training that Saturday
)
language sql stable security definer set search_path = public as $$
  with days as (
    select d.today, date_trunc('week', d.today)::date as monday
      from (select public.club_today(p_club_id) as today) d
  ), teams as (
    select t.id, t.goal, t.always_fun,
           array_agg(g.id order by g.level desc, g.name) as group_ids,
           array_agg(g.name order by g.level desc, g.name) as group_names
      from public.playday_teams t
      join public.playday_team_groups tg on tg.team_id = t.id
      join public.groups g on g.id = tg.group_id and g.archived_at is null
     where t.club_id = p_club_id and (p_team_id is null or t.id = p_team_id)
     group by t.id
  )
  select t.id, t.group_ids, t.group_names, t.goal, t.always_fun,
         case when m.counted > 0 then floor(m.points * 100 / m.counted)::integer end,
         d.today >= d.monday + 5 or (m.counted > 0 and not w.waiting),
         t.always_fun or (m.counted > 0 and m.points * 100 >= t.goal * m.counted),
         d.monday + 5,
         array(select distinct s.group_id from public.sessions s
                where s.group_id = any (t.group_ids) and s.session_date = d.monday + 5
                  and s.status <> 'cancelled')
    from teams t
    cross join days d
    cross join lateral (
      select coalesce(sum(case when x.is_extra then 0.5 else 1 end), 0) as counted,
             coalesce(sum(case when x.is_extra then 0.5
                               when a.status::text in ('present', 'competition') then 1
                               when a.status = 'late' then coalesce(ar.late_worth, 0.5)
                               when a.status = 'early_up' then coalesce(ar.early_up_worth, 0.5)
                               when a.status = 'dnf' then coalesce(ar.dnf_worth, 0.5)
                               else 0 end), 0) as points
        from public.sessions s
        join public.attendance a on a.session_id = s.id
        left join public.weekly_sessions ws on ws.id = s.weekly_session_id
        left join public.club_attendance_rules ar on ar.club_id = p_club_id
        cross join lateral (
          select public.is_extra_day(s.session_date, ws.selected_from, ws.selected_until) as is_extra) x
       where s.group_id = any (t.group_ids)
         and s.session_date between d.monday and least(d.monday + 4, d.today)
         and a.status <> 'excused'
         and (a.status <> 'absent' or not x.is_extra)
         and not exists (select 1 from public.training_elsewhere e where e.swimmer_id = a.swimmer_id)
       -- Days when they were inactive don't count.
       and not exists (select 1 from public.swimmer_breaks b
                        where b.swimmer_id = a.swimmer_id and public.in_break(b, s.session_date))
    ) m
    cross join lateral (
      -- Is attendance still to be taken this week? (Competition marks are
      -- put in ahead of time for meets, so they don't mean it was taken.)
      select exists (
        select 1 from public.sessions s
         where s.group_id = any (t.group_ids)
           and s.session_date between d.monday and d.monday + 4
           and s.status <> 'cancelled'
           and not exists (select 1 from public.attendance a
                            where a.session_id = s.id and a.status::text <> 'competition')
      ) as waiting
    ) w
$$;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.set_attendance_rules(uuid, jsonb)', 'execute')
             and not has_function_privilege('anon', 'public.set_attendance_rules(uuid, jsonb)', 'execute')
             and not has_table_privilege('authenticated', 'public.club_attendance_rules', 'insert')
             and pg_get_functiondef('public.require_attendance_taker(uuid)'::regprocedure) like '%attendance_edit_days%'
             and pg_get_functiondef('public.work_out_playday(uuid, uuid)'::regprocedure) like '%late_worth%'
             and 'own_3' = any (enum_range(null::public.excuse_reason)::text[])
            then 'Clubs can now set their own attendance rules'
            else 'Something is missing - send a screenshot to Claude' end as result;
