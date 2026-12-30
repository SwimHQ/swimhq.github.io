-- =====================================================================
-- SwimHQ update: each club sets its attendance goal and evening reminder
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can set:
--       1. The attendance goal, now 70%. Below it is shown in red.
--       2. The hour coaches are reminded of sessions with no attendance
--          yet, now 7 PM, or no reminder at all.
--   * Until they do, the club keeps 70% and 7 PM. Nothing changes by
--     running this.
--
-- Run attendance_rules.sql before this one. Run this once in the Supabase
-- SQL Editor. Running it again is safe. It is all or nothing: if any line
-- fails, nothing changes.
-- (If you ever run attendance_reminders.sql or attendance_rules.sql again,
-- run this one after it.)
-- =====================================================================

begin;

do $$
begin
  if to_regclass('public.club_attendance_rules') is null then
    raise exception 'Run the file ending in attendance_rules.sql first, then this one.';
  end if;
end $$;

-- ----- 1. Two more rules ----------------------------------------------

alter table public.club_attendance_rules
  add column if not exists goal integer not null default 70
    check (goal between 1 and 100),
  -- The hour of the day, by the club's clock. Null = no reminder.
  add column if not exists reminder_hour integer default 19
    check (reminder_hour between 0 and 23);

-- Saves the club's own rules or (with null) goes back to the usual ones.
-- Same as before, plus the two new ones.
drop function if exists public.set_attendance_rules(uuid, jsonb);
create or replace function public.set_attendance_rules(
  p_club_id uuid, p_rules jsonb, p_goal integer, p_reminder_hour integer)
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
    (club_id, late_worth, early_up_worth, dnf_worth, marks_off, reasons, edit_days,
     goal, reminder_hour, updated_at, updated_by)
  values
    (p_club_id, (p_rules->>'late_worth')::numeric, (p_rules->>'early_up_worth')::numeric,
     (p_rules->>'dnf_worth')::numeric,
     array(select jsonb_array_elements_text(p_rules->'marks_off')),
     p_rules->'reasons', (p_rules->>'edit_days')::integer,
     p_goal, p_reminder_hour, now(), v_user)
  on conflict (club_id) do update
    set late_worth = excluded.late_worth, early_up_worth = excluded.early_up_worth,
        dnf_worth = excluded.dnf_worth, marks_off = excluded.marks_off,
        reasons = excluded.reasons, edit_days = excluded.edit_days,
        goal = excluded.goal, reminder_hour = excluded.reminder_hour,
        updated_at = now(), updated_by = v_user;
end;
$$;

revoke execute on function public.set_attendance_rules(uuid, jsonb, integer, integer) from public, anon;
grant execute on function public.set_attendance_rules(uuid, jsonb, integer, integer) to authenticated;

-- ----- 2. The reminder goes out at the club's hour --------------------
-- Same as before, with the club's hour instead of 7 PM. The schedule
-- already looks every hour.

create or replace function public.send_attendance_reminders(p_now timestamptz default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  c record;
  v_local timestamp;
  v_day date;
  v_sent integer := 0;
  v_n integer;
begin
  for c in
    select cl.id, coalesce(cl.timezone, 'Asia/Manila') as tz,
           -- No row = the usual 7 PM. An empty hour = switched off.
           case when r.club_id is null then 19 else r.reminder_hour end as hour
      from public.clubs cl
      left join public.club_attendance_rules r on r.club_id = cl.id
     where cl.status = 'approved'
  loop
    v_local := coalesce(p_now, now()) at time zone c.tz;
    if c.hour is null or extract(hour from v_local) <> c.hour then
      continue;
    end if;
    v_day := v_local::date;

    -- Once per club per day.
    insert into public.attendance_reminder_runs (club_id, day)
    values (c.id, v_day)
    on conflict do nothing;
    if not found then
      continue;
    end if;

    with untaken as (
      select * from public.untaken_sessions_on(c.id, v_day, v_local::time)
    ),
    -- Who hears about each session: the group's coaches in charge who are
    -- still coaches here, or the head coach if the group has none.
    in_charge as (
      select u.session_id, gc.user_id
        from untaken u
        join public.group_coaches gc on gc.group_id = u.group_id
        join public.club_members cm on cm.club_id = c.id and cm.user_id = gc.user_id
                                   and cm.role in ('head_coach', 'assistant_coach')
    ),
    who as (
      select * from in_charge
      union
      select u.session_id, cm.user_id
        from untaken u
        join public.club_members cm on cm.club_id = c.id and cm.role = 'head_coach'
       where not exists (select 1 from in_charge i where i.session_id = u.session_id)
    )
    insert into public.notifications (user_id, club_id, kind, title, body, data, group_key)
    select w.user_id, c.id, 'attendance_reminder',
           case when count(*) = 1 then 'Attendance not taken yet'
                else count(*) || ' sessions with no attendance yet' end,
           'Today: '
             || string_agg(u.group_name || ' ' || trim(to_char(u.start_time, 'FMHH12:MI AM')),
                           ', ' order by u.start_time, u.group_name)
             || '. Please take attendance before you forget.',
           jsonb_build_object('day', v_day,
             'items', jsonb_agg(jsonb_build_object('session_id', u.session_id,
                                                   'group', u.group_name,
                                                   'start', u.start_time)
                                order by u.start_time, u.group_name)),
           'attendance-reminder-' || v_day
      from who w
      join untaken u on u.session_id = w.session_id
     group by w.user_id;
    get diagnostics v_n = row_count;

    update public.attendance_reminder_runs set sent = v_n
     where club_id = c.id and day = v_day;
    v_sent := v_sent + v_n;
  end loop;
  return v_sent;
end;
$$;

revoke execute on function public.send_attendance_reminders(timestamptz) from public, anon, authenticated;

commit;

notify pgrst, 'reload schema';

-- ===== Check: this should say the update worked =====
select case
  when to_regprocedure('public.set_attendance_rules(uuid, jsonb, integer, integer)') is not null
    then 'Clubs can now set their own attendance goal and reminder time'
  else 'Something is missing. Please run the file again.'
end as result;
