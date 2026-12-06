-- =====================================================================
-- SwimHQ update: monthly dues reminders
-- =====================================================================
-- Plain-English summary:
--   * The head coach sets ONE monthly fee for the whole club and the day
--     it is due (for example P3,000 due on the 5th). Same for everyone.
--   * A new "Secretary" switch for assistant coaches. The head coach and
--     secretaries see the Dues list and tick who has paid this month.
--     (School admins of the club can too, like everything else.)
--   * Parents get a reminder a few days before the due day, and one more
--     a few days after it if it's still not ticked as paid. Paid children
--     don't get reminders. Parents see the amount.
--   * The head coach chooses whether swimmers also get the "unpaid"
--     reminders. Swimmers NEVER see the amount: they can't read the fee
--     from the database at all, and their reminder has no amount in it.
--   * Each parent's child card shows "Paid for December" or
--     "P3,000 due Fri 5 Dec".
--   * Dues start with the month the fee is first saved (or the next
--     month if that month's due day has already passed), so nobody gets
--     an "overdue" reminder the moment dues are turned on.
--   * Reminders go out once a day at 9 AM Manila time (Supabase's
--     built-in scheduler, pg_cron), through the usual bell + phone push.
--   * No payments inside the app. Ticking "paid" is done by hand.
--
--   Everything is checked on the server. Safe to run more than once.
--   Run this once in the Supabase SQL Editor.
-- =====================================================================

-- ---------- 1. The Secretary switch -----------------------------------

alter table public.club_members add column if not exists is_secretary boolean not null default false;

-- Head coach, a club's school admin, or an assistant coach with the
-- Secretary switch on.
create or replace function public.can_manage_dues(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_head_coach(p_club_id)
      or exists (
        select 1 from public.club_members m
         where m.club_id = p_club_id and m.user_id = auth.uid()
           and m.role = 'assistant_coach' and m.is_secretary
           and public.membership_is_current(m.club_id, m.user_id, m.role))
$$;

-- Only the head coach turns the switch on or off.
create or replace function public.set_coach_secretary(p_member_id uuid, p_is_secretary boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_member public.club_members;
begin
  perform public.require_signed_in();
  select * into v_member from public.club_members where id = p_member_id;
  if v_member.id is null or not public.is_head_coach(v_member.club_id) then
    raise exception 'Only the head coach can change coach permissions.' using errcode = '42501';
  end if;
  if v_member.role <> 'assistant_coach' then
    raise exception 'Only assistant coaches can be made secretary.';
  end if;
  update public.club_members set is_secretary = coalesce(p_is_secretary, false)
   where id = p_member_id;
  perform public.write_audit(v_member.club_id, 'coach_secretary_changed',
    jsonb_build_object('coach', v_member.user_id, 'is_secretary', coalesce(p_is_secretary, false)));
end;
$$;

-- ---------- 2. Tables -------------------------------------------------

-- One row per club. Nobody reads it straight from the app: only through
-- the functions below, so swimmers can never see the amount.
create table if not exists public.dues_settings (
  club_id           uuid primary key references public.clubs (id) on delete cascade,
  monthly_fee       numeric(10, 2) not null check (monthly_fee > 0 and monthly_fee < 1000000),
  -- 1 to 31. In short months a day past the end means the last day.
  due_day           integer not null check (due_day between 1 and 31),
  remind_days_before integer not null default 3 check (remind_days_before between 0 and 14),
  remind_days_after integer not null default 3 check (remind_days_after between 1 and 14),
  remind_swimmers   boolean not null default false,
  enabled           boolean not null default true,
  -- First month dues count (always the 1st of a month).
  start_month       date not null,
  updated_at        timestamptz not null default now(),
  updated_by        uuid references auth.users (id) on delete set null
);

-- One row per swimmer per month they have paid.
create table if not exists public.dues_payments (
  swimmer_id  uuid not null,
  club_id     uuid not null,
  month       date not null check (extract(day from month) = 1),
  marked_by   uuid references auth.users (id) on delete set null,
  marked_at   timestamptz not null default now(),
  primary key (swimmer_id, month),
  foreign key (swimmer_id, club_id) references public.swimmers (id, club_id) on delete cascade
);
create index if not exists dues_payments_club_idx on public.dues_payments (club_id, month);

-- Which reminders already went out, so each goes once.
create table if not exists public.dues_reminder_runs (
  club_id  uuid not null references public.clubs (id) on delete cascade,
  month    date not null,
  kind     text not null check (kind in ('before', 'after')),
  sent_at  timestamptz not null default now(),
  primary key (club_id, month, kind)
);

alter table public.dues_settings      enable row level security;
alter table public.dues_payments      enable row level security;
alter table public.dues_reminder_runs enable row level security;
-- No policies on purpose: the app can't read or change these tables
-- directly, only through the functions below.
revoke all on public.dues_settings, public.dues_payments, public.dues_reminder_runs
  from public, anon, authenticated;

-- ---------- 3. A new kind of notification ------------------------------

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  'dues'));

-- ---------- 4. Small helpers ------------------------------------------

-- The due date in a given month (the 31st in November = 30 Nov).
create or replace function public.dues_due_date(p_month date, p_due_day integer)
returns date language sql immutable as $$
  select (date_trunc('month', p_month)::date
          + (least(p_due_day,
                   extract(day from (date_trunc('month', p_month) + interval '1 month - 1 day'))::integer)
             - 1))
$$;

-- "P3,000" or "P3,000.50" (with the peso sign).
create or replace function public.dues_money(p_amount numeric)
returns text language sql immutable as $$
  select '₱' || case when p_amount = trunc(p_amount)
                     then trim(to_char(p_amount, 'FM999,999,990'))
                     else trim(to_char(p_amount, 'FM999,999,990.00')) end
$$;

-- ---------- 5. Settings (head coach) -----------------------------------

-- What the Dues screen needs. Only for those who can manage dues.
create or replace function public.dues_settings_get(p_club_id uuid)
returns table (monthly_fee numeric, due_day integer, remind_days_before integer,
               remind_days_after integer, remind_swimmers boolean, enabled boolean,
               start_month date, can_edit boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can see dues.' using errcode = '42501';
  end if;
  return query
    select d.monthly_fee, d.due_day, d.remind_days_before, d.remind_days_after,
           d.remind_swimmers, d.enabled, d.start_month, public.is_head_coach(p_club_id)
      from public.dues_settings d where d.club_id = p_club_id;
end;
$$;

create or replace function public.save_dues_settings(
  p_club_id uuid, p_monthly_fee numeric, p_due_day integer,
  p_remind_days_before integer, p_remind_days_after integer,
  p_remind_swimmers boolean, p_enabled boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_today date;
  v_month date;
begin
  perform public.require_signed_in();
  if not public.is_head_coach(p_club_id) then
    raise exception 'Only the head coach can set the monthly fee.' using errcode = '42501';
  end if;
  if p_monthly_fee is null or p_monthly_fee <= 0 or p_monthly_fee >= 1000000 then
    raise exception 'Type a fee above zero.';
  end if;
  if p_due_day is null or p_due_day not between 1 and 31 then
    raise exception 'The due day must be from 1 to 31.';
  end if;
  v_today := public.club_today(p_club_id);
  v_month := date_trunc('month', v_today)::date;
  -- First time: start this month, unless this month's due day has passed.
  if v_today > public.dues_due_date(v_month, p_due_day) then
    v_month := (v_month + interval '1 month')::date;
  end if;
  insert into public.dues_settings as d
    (club_id, monthly_fee, due_day, remind_days_before, remind_days_after,
     remind_swimmers, enabled, start_month, updated_by)
  values (p_club_id, round(p_monthly_fee, 2), p_due_day,
          coalesce(p_remind_days_before, 3), coalesce(p_remind_days_after, 3),
          coalesce(p_remind_swimmers, false), coalesce(p_enabled, true), v_month, auth.uid())
  on conflict (club_id) do update
     set monthly_fee = excluded.monthly_fee, due_day = excluded.due_day,
         remind_days_before = excluded.remind_days_before,
         remind_days_after = excluded.remind_days_after,
         remind_swimmers = excluded.remind_swimmers, enabled = excluded.enabled,
         updated_at = now(), updated_by = auth.uid();
  perform public.write_audit(p_club_id, 'dues_settings_changed',
    jsonb_build_object('monthly_fee', round(p_monthly_fee, 2), 'due_day', p_due_day,
                       'remind_swimmers', coalesce(p_remind_swimmers, false),
                       'enabled', coalesce(p_enabled, true)));
end;
$$;

-- ---------- 6. The Dues list (head coach + secretaries) -----------------

-- Every active swimmer, with whether they've paid for the month.
-- Safe to run again: later dues updates changed what this returns.
drop function if exists public.dues_list(uuid, date);
create or replace function public.dues_list(p_club_id uuid, p_month date)
returns table (swimmer_id uuid, first_name text, last_name text, group_name text,
               paid boolean, marked_at timestamptz, marked_by_name text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_month date := date_trunc('month', p_month)::date;
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can see dues.' using errcode = '42501';
  end if;
  return query
    select s.id, s.first_name, s.last_name, g.name,
           p.swimmer_id is not null, p.marked_at, nullif(pr.full_name, '')
      from public.swimmers s
      left join public.groups g on g.id = s.current_group_id
      left join public.dues_payments p on p.swimmer_id = s.id and p.month = v_month
      left join public.profiles pr on pr.id = p.marked_by
     where s.club_id = p_club_id
       and (s.status = 'active' or p.swimmer_id is not null)
     order by lower(s.last_name), lower(s.first_name);
end;
$$;

create or replace function public.set_dues_paid(p_swimmer_id uuid, p_month date, p_paid boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_club uuid;
  v_month date := date_trunc('month', p_month)::date;
begin
  perform public.require_signed_in();
  select club_id into v_club from public.swimmers where id = p_swimmer_id;
  if v_club is null or not public.can_manage_dues(v_club) then
    raise exception 'Only the head coach or a secretary can mark dues paid.' using errcode = '42501';
  end if;
  if v_month is null or v_month > (date_trunc('month', public.club_today(v_club)) + interval '12 months')::date then
    raise exception 'Pick a month no more than a year ahead.';
  end if;
  if coalesce(p_paid, false) then
    insert into public.dues_payments (swimmer_id, club_id, month, marked_by)
    values (p_swimmer_id, v_club, v_month, auth.uid())
    on conflict (swimmer_id, month) do nothing;
  else
    delete from public.dues_payments where swimmer_id = p_swimmer_id and month = v_month;
  end if;
  perform public.write_audit(v_club, case when coalesce(p_paid, false) then 'dues_marked_paid'
                                          else 'dues_marked_unpaid' end,
    jsonb_build_object('swimmer', p_swimmer_id, 'month', v_month));
end;
$$;

-- ---------- 7. A parent's view of one child -----------------------------

-- One row for a parent of an active swimmer in a club with dues turned
-- on. Nothing for anyone else (swimmers included), so the amount only
-- ever reaches parents.
-- Safe to run again: later dues updates changed what this returns.
drop function if exists public.child_dues_status(uuid);
create or replace function public.child_dues_status(p_swimmer_id uuid)
returns table (month date, due_date date, monthly_fee numeric, paid boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v_club uuid;
  v_month date;
begin
  perform public.require_signed_in();
  if not public.is_parent_of(p_swimmer_id) then
    return;
  end if;
  select s.club_id into v_club from public.swimmers s
   where s.id = p_swimmer_id and s.status = 'active';
  if v_club is null then
    return;
  end if;
  v_month := date_trunc('month', public.club_today(v_club))::date;
  return query
    select v_month, public.dues_due_date(v_month, d.due_day), d.monthly_fee,
           exists (select 1 from public.dues_payments p
                    where p.swimmer_id = p_swimmer_id and p.month = v_month)
      from public.dues_settings d
     where d.club_id = v_club and d.enabled and d.start_month <= v_month;
end;
$$;

-- ---------- 8. Daily reminders -----------------------------------------

-- Sends the "due soon" and "still unpaid" reminders for every club that
-- has reached that day. Run once a day by the scheduler; running it
-- again the same day sends nothing new.
-- p_today is only for the automatic tests; leave it out.
create or replace function public.send_dues_reminders(p_today date default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  c record;
  v_today date;
  v_month date;
  v_due date;
  v_kind text;
  v_month_name text;
  v_due_text text;
  v_sent integer := 0;
  v_n integer;
begin
  for c in
    select d.*, cl.name as club_name
      from public.dues_settings d
      join public.clubs cl on cl.id = d.club_id
     where d.enabled and cl.status = 'approved'
  loop
    v_today := coalesce(p_today, public.club_today(c.club_id));
    v_month := date_trunc('month', v_today)::date;
    if v_month < c.start_month then
      continue;
    end if;
    v_due := public.dues_due_date(v_month, c.due_day);
    v_kind := case
      when v_today >= v_due + c.remind_days_after then 'after'
      when v_today >= v_due - c.remind_days_before and v_today <= v_due then 'before'
    end;
    if v_kind is null then
      continue;
    end if;
    -- Once per club, per month, per kind.
    insert into public.dues_reminder_runs (club_id, month, kind)
    values (c.club_id, v_month, v_kind)
    on conflict do nothing;
    if not found then
      continue;
    end if;
    v_month_name := trim(to_char(v_month, 'Month'));
    v_due_text := public.notif_day(v_due::text);

    -- Parents: one reminder per parent, listing their unpaid children.
    insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
    select pl.parent_user_id, c.club_id, 'dues',
           case when count(*) = 1 then min(s.id::text)::uuid end,
           case v_kind when 'before' then v_month_name || ' dues due ' || v_due_text
                       else v_month_name || ' dues not paid yet' end,
           public.dues_money(c.monthly_fee * count(*))
             || ' for ' || string_agg(s.first_name, ' and ' order by s.first_name)
             || case when count(*) > 1 then ' (' || public.dues_money(c.monthly_fee) || ' each)' else '' end
             || case v_kind when 'before' then ', due ' || v_due_text || '. '
                            else ', was due ' || v_due_text || '. ' end
             || 'Please pay ' || c.club_name || '. If you already paid, you can ignore this.',
           jsonb_build_object('month', v_month, 'due_date', v_due),
           'dues-' || v_month || '-' || v_kind
      from public.parent_links pl
      join public.swimmers s on s.id = pl.swimmer_id
     where pl.club_id = c.club_id and s.status = 'active'
       and not exists (select 1 from public.dues_payments p
                        where p.swimmer_id = s.id and p.month = v_month)
     group by pl.parent_user_id;
    get diagnostics v_n = row_count;
    v_sent := v_sent + v_n;

    -- Swimmers (only if the head coach turned it on): never the amount.
    if c.remind_swimmers then
      insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
      select s.user_id, c.club_id, 'dues', s.id,
             'Club dues reminder',
             'Your ' || v_month_name || ' club dues '
               || case v_kind when 'before' then 'are due ' || v_due_text
                              else 'have not been paid yet' end
               || '. Please remind your parents.',
             jsonb_build_object('month', v_month),
             'dues-' || v_month || '-' || v_kind
        from public.swimmers s
       where s.club_id = c.club_id and s.status = 'active' and s.user_id is not null
         and not exists (select 1 from public.dues_payments p
                          where p.swimmer_id = s.id and p.month = v_month);
      get diagnostics v_n = row_count;
      v_sent := v_sent + v_n;
    end if;
  end loop;
  return v_sent;
end;
$$;

-- ---------- 9. Who may call what ----------------------------------------

revoke execute on function public.send_dues_reminders(date) from public, anon, authenticated;
revoke execute on function public.dues_due_date(date, integer) from public, anon;
revoke execute on function public.dues_money(numeric) from public, anon, authenticated;
revoke execute on function public.can_manage_dues(uuid) from public, anon;
revoke execute on function public.set_coach_secretary(uuid, boolean) from public, anon;
revoke execute on function public.dues_settings_get(uuid) from public, anon;
revoke execute on function public.save_dues_settings(uuid, numeric, integer, integer, integer, boolean, boolean) from public, anon;
revoke execute on function public.dues_list(uuid, date) from public, anon;
revoke execute on function public.set_dues_paid(uuid, date, boolean) from public, anon;
revoke execute on function public.child_dues_status(uuid) from public, anon;
grant execute on function public.can_manage_dues(uuid) to authenticated;
grant execute on function public.set_coach_secretary(uuid, boolean) to authenticated;
grant execute on function public.dues_settings_get(uuid) to authenticated;
grant execute on function public.save_dues_settings(uuid, numeric, integer, integer, integer, boolean, boolean) to authenticated;
grant execute on function public.dues_list(uuid, date) to authenticated;
grant execute on function public.set_dues_paid(uuid, date, boolean) to authenticated;
grant execute on function public.child_dues_status(uuid) to authenticated;

-- ---------- 10. Every day at 9 AM Manila (1 AM UTC) ----------------------

do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  perform cron.schedule('dues-reminders', '0 1 * * *', 'select public.send_dues_reminders()');
end
$migration$;
