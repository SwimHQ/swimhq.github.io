-- =====================================================================
-- SwimHQ update: each club sets its time zone and currency
-- =====================================================================
-- Plain-English summary:
--   * The head coach (or the club's school admins) can set:
--       1. The time zone. It decides when a new day starts and when
--          alerts go out. Every club has Manila time until they change it.
--       2. The currency of the monthly dues. Every club has Philippine
--          pesos until they change it. Amounts are not converted.
--   * Dues reminders go out at 9 AM by the club's own clock. In Manila
--     that is the same time as now.
--   * A fee can be higher than before (up to 99,999,999), because fees in
--     some currencies, like the Vietnamese dong, are big numbers.
--   * A time zone that doesn't exist can no longer be saved. One wrong
--     time zone could have stopped the alerts of every club.
--
-- Run dues_reminder_days.sql before this one. Run this once in the
-- Supabase SQL Editor. Running it again is safe. It is all or nothing: if
-- any line fails, nothing changes.
-- (If you ever run a file with "dues" in its name again, run this one
-- after it.)
-- =====================================================================

begin;

do $$
begin
  if to_regclass('public.dues_reminders_sent') is null then
    raise exception 'Run the file ending in dues_reminder_days.sql first, then this one.';
  end if;
end $$;

-- ----- 1. The two settings --------------------------------------------

alter table public.clubs add column if not exists currency text not null default 'PHP';
alter table public.clubs drop constraint if exists clubs_currency_check;
alter table public.clubs add constraint clubs_currency_check
  check (currency in ('PHP', 'SGD', 'MYR', 'IDR', 'THB', 'VND', 'HKD', 'TWD', 'CNY', 'JPY', 'KRW', 'INR', 'AED', 'AUD', 'NZD', 'USD', 'CAD', 'GBP', 'EUR'));

-- What is written in front of an amount. The app has the same list in
-- lib/club_basics.dart.
create or replace function public.currency_symbol(p_currency text)
returns text language sql immutable set search_path = public as $$
  select case p_currency
    when 'PHP' then '₱'
    when 'SGD' then 'S$'
    when 'MYR' then 'RM'
    when 'IDR' then 'Rp'
    when 'THB' then '฿'
    when 'VND' then '₫'
    when 'HKD' then 'HK$'
    when 'TWD' then 'NT$'
    when 'CNY' then 'CN¥'
    when 'JPY' then '¥'
    when 'KRW' then '₩'
    when 'INR' then '₹'
    when 'AED' then 'AED '
    when 'AUD' then 'A$'
    when 'NZD' then 'NZ$'
    when 'USD' then '$'
    when 'CAD' then 'CA$'
    when 'GBP' then '£'
    when 'EUR' then '€'
    else '₱'
  end
$$;

-- Any new or changed time zone has to exist.
create or replace function public.check_club_timezone()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.timezone is not null
     and not exists (select 1 from pg_timezone_names z where z.name = new.timezone) then
    raise exception 'That time zone doesn''t exist.';
  end if;
  return new;
end;
$$;

drop trigger if exists club_timezone_exists on public.clubs;
create trigger club_timezone_exists before insert or update of timezone on public.clubs
  for each row execute function public.check_club_timezone();

create or replace function public.set_club_basics(p_club_id uuid, p_timezone text, p_currency text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.has_club_role(p_club_id, array['head_coach']::public.club_role[]) then
    raise exception 'Only the head coach can change the time zone and currency.' using errcode = '42501';
  end if;
  if p_timezone is null or p_currency is null then
    raise exception 'Pick a time zone and a currency.';
  end if;
  update public.clubs set timezone = p_timezone, currency = p_currency where id = p_club_id;
end;
$$;

revoke execute on function public.currency_symbol(text) from public, anon, authenticated;
revoke execute on function public.check_club_timezone() from public, anon, authenticated;
revoke execute on function public.set_club_basics(uuid, text, text) from public, anon;
grant execute on function public.set_club_basics(uuid, text, text) to authenticated;

-- ----- 2. Bigger fees -------------------------------------------------

do $$
declare
  r record;
begin
  -- The limit in the tables...
  for r in
    select conrelid::regclass as tbl, conname, pg_get_constraintdef(oid) as def
      from pg_constraint
     where contype = 'c' and conrelid in ('public.dues_settings'::regclass,
             'public.dues_fee_types'::regclass, 'public.dues_swimmer_fees'::regclass)
       and pg_get_constraintdef(oid) ~ '\m1000000\M'
  loop
    execute format('alter table %s drop constraint %I', r.tbl, r.conname);
    execute format('alter table %s add constraint %I %s', r.tbl, r.conname,
                   regexp_replace(r.def, '\m1000000\M', '100000000', 'g'));
  end loop;
  -- ...and in the functions that save a fee. Nothing else in them changes.
  for r in
    select pg_get_functiondef(p.oid) as def
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
       and p.proname like '%dues%' and p.prosrc ~ '>= 1000000\M'
  loop
    execute regexp_replace(r.def, '>= 1000000\M', '>= 100000000', 'g');
  end loop;
end $$;

-- ----- 3. Dues reminders ----------------------------------------------

-- "₱3,000", or "S$45.50".
create or replace function public.dues_money(p_amount numeric, p_currency text)
returns text language sql immutable set search_path = public as $$
  select public.currency_symbol(p_currency)
         || trim(to_char(p_amount, case when p_amount = trunc(p_amount)
                                        then 'FM999,999,999,990' else 'FM999,999,999,990.00' end))
$$;

revoke execute on function public.dues_money(numeric, text) from public, anon, authenticated;

-- Same as before, in the club's currency and at 9 AM by its clock.
create or replace function public.send_dues_reminders(p_today date default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  c record;
  v_today date;
  v_month date;
  v_due date;
  v_days integer[];
  v_day integer;
  v_kind text;
  v_month_name text;
  v_due_text text;
  v_sent integer := 0;
  v_n integer;
begin
  for c in
    select d.*, cl.name as club_name, cl.currency
      from public.dues_settings d
      join public.clubs cl on cl.id = d.club_id
     where d.enabled and cl.status = 'approved'
       -- 9 AM by the club's clock (the tests give a day instead).
       and (p_today is not null
            or extract(hour from now() at time zone coalesce(cl.timezone, 'Asia/Manila')) = 9)
  loop
    v_today := coalesce(p_today, public.club_today(c.club_id));
    v_days := coalesce(c.remind_days, array[-c.remind_days_before, c.remind_days_after]);
    -- A reminder can fall in the month before or after its due day, so look
    -- at the months around today too.
    for v_month in
      select (date_trunc('month', v_today) + make_interval(months => n))::date
        from generate_series(-2, 1) n
    loop
      if v_month < c.start_month then
        continue;
      end if;
      v_due := public.dues_due_date(v_month, c.due_day);
      -- The newest reminder whose day has come. One that was missed (the
      -- server was down, or it was only just added) still goes out up to 3
      -- days late, but a "due soon" one never after the due day.
      select max(d) into v_day from unnest(v_days) d
       where v_today between v_due + d and v_due + d + 3
         and (d > 0 or v_today <= v_due);
      if v_day is null
         or exists (select 1 from public.dues_reminders_sent r
                     where r.club_id = c.club_id and r.month = v_month and r.day >= v_day) then
        continue;
      end if;
      insert into public.dues_reminders_sent (club_id, month, day)
      values (c.club_id, v_month, v_day)
      on conflict do nothing;
      if not found then
        continue;
      end if;
      v_kind := case when v_day > 0 then 'after' else 'before' end;
      v_month_name := trim(to_char(v_month, 'Month'));
      v_due_text := public.notif_day(v_due::text);

      -- Who owes this month, and how much.
      create temp table if not exists dues_owing (swimmer_id uuid, first_name text, user_id uuid, fee numeric) on commit drop;
      truncate dues_owing;
      insert into dues_owing
      select s.id, s.first_name, s.user_id, coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), c.monthly_fee)
        from public.swimmers s
        left join public.dues_swimmer_fees sf on sf.swimmer_id = s.id
        left join public.dues_fee_types ft on ft.id = sf.fee_type_id
       where s.club_id = c.club_id and s.status = 'active'
         -- Nobody owes for a month that ended before they joined.
         and (v_month >= date_trunc('month', v_today)::date
              or s.joined_on < (v_month + interval '1 month')::date)
         and coalesce(sf.custom_fee, public.dues_type_fee(ft.monthly_fee, ft.charge_months, v_month), c.monthly_fee) > 0
         and not exists (select 1 from public.dues_inactive_in(s.id, v_month))
         and not exists (select 1 from public.dues_holds h where h.swimmer_id = s.id and v_month between h.from_month and h.until_month)
         and not exists (select 1 from public.dues_payments p
                          where p.swimmer_id = s.id and p.month = v_month);

      -- Parents: one reminder per parent, listing their unpaid children.
      insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
      select pl.parent_user_id, c.club_id, 'dues',
             case when count(*) = 1 then min(o.swimmer_id::text)::uuid end,
             case v_kind when 'before' then v_month_name || ' dues due ' || v_due_text
                         else v_month_name || ' dues not paid yet' end,
             public.dues_money(sum(o.fee), c.currency)
               || ' for '
               || case when count(*) = 1 or count(distinct o.fee) = 1
                       then string_agg(o.first_name, ' and ' order by o.first_name)
                         || case when count(*) > 1 then ' (' || public.dues_money(min(o.fee), c.currency) || ' each)' else '' end
                       else string_agg(o.first_name || ' (' || public.dues_money(o.fee, c.currency) || ')', ' and ' order by o.first_name)
                  end
               || case v_kind when 'before' then ', due ' || v_due_text || '. '
                              else ', was due ' || v_due_text || '. ' end
               || 'Please pay ' || c.club_name || '. If you already paid, you can ignore this.',
             jsonb_build_object('month', v_month, 'due_date', v_due),
             'dues-' || v_month || '-' || v_kind || '-' || abs(v_day)
        from public.parent_links pl
        join dues_owing o on o.swimmer_id = pl.swimmer_id
       where pl.club_id = c.club_id
       group by pl.parent_user_id;
      get diagnostics v_n = row_count;
      v_sent := v_sent + v_n;

      -- Swimmers (only if the head coach turned it on): never the amount.
      if c.remind_swimmers then
        insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
        select o.user_id, c.club_id, 'dues', o.swimmer_id,
               'Club dues reminder',
               'Your ' || v_month_name || ' club dues '
                 || case v_kind when 'before' then 'are due ' || v_due_text
                                else 'have not been paid yet' end
                 || '. Please remind your parents.',
               jsonb_build_object('month', v_month),
               'dues-' || v_month || '-' || v_kind || '-' || abs(v_day)
          from dues_owing o
         where o.user_id is not null;
        get diagnostics v_n = row_count;
        v_sent := v_sent + v_n;
      end if;
      truncate dues_owing;
    end loop;
  end loop;
  return v_sent;
end;
$$;

revoke execute on function public.send_dues_reminders(date) from public, anon, authenticated;

do $migration$
begin
  -- The automatic tests use a plain database without the scheduler.
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    raise notice 'pg_cron is not available here; skipping the schedule.';
    return;
  end if;
  create extension if not exists pg_cron;
  -- It looks every hour now, for the clubs where it is 9 AM.
  perform cron.schedule('dues-reminders', '0 * * * *', 'select public.send_dues_reminders()');
end
$migration$;

commit;

notify pgrst, 'reload schema';

-- ===== Check: this should say the update worked =====
select case
  when to_regprocedure('public.set_club_basics(uuid, text, text)') is not null
    then 'Clubs can now set their own time zone and currency'
  else 'Something is missing. Please run the file again.'
end as result;
