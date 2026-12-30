-- =====================================================================
-- SwimHQ update: each club chooses its own dues reminders
-- =====================================================================
-- Plain-English summary:
--   * A club can have as many reminders as it wants (up to 10), or none:
--     from 14 days before the due day to 28 days after it.
--   * The head coach and secretaries choose them in Monthly dues, under
--     "Fee and reminders".
--   * Until a club changes them it keeps the two it has now: one before
--     the due day and one after.
--   * As before, only families who haven't paid are reminded, and each
--     reminder goes out once.
--   * Also fixed: a reminder that falls in another month than the due day
--     (3 days before the 1st, 3 days after the 31st) now goes out on its
--     own day. Before, it came late or not at all.
--
-- Run dues_inactive.sql before this one, and don't run that one again
-- after it. Run this once in the Supabase SQL Editor. Running it again is
-- safe. It is all or nothing: if any line fails, nothing changes.
-- =====================================================================

begin;

-- Days from the due day: -3 = 3 days before, 0 = on the day, 3 = 3 days
-- after. Empty = no reminders. Null = the club never chose, so it has the
-- two in remind_days_before and remind_days_after.
alter table public.dues_settings add column if not exists remind_days integer[];

-- Which reminders already went out, so each goes once. This replaces
-- dues_reminder_runs, which only knew "before" and "after".
create table if not exists public.dues_reminders_sent (
  club_id  uuid not null references public.clubs (id) on delete cascade,
  month    date not null,
  day      integer not null,
  sent_at  timestamptz not null default now(),
  primary key (club_id, month, day)
);
alter table public.dues_reminders_sent enable row level security;
revoke all on public.dues_reminders_sent from public, anon, authenticated;

-- What was already sent stays sent.
insert into public.dues_reminders_sent (club_id, month, day, sent_at)
select r.club_id, r.month,
       case r.kind when 'before' then -d.remind_days_before else d.remind_days_after end, r.sent_at
  from public.dues_reminder_runs r
  join public.dues_settings d on d.club_id = r.club_id and d.remind_days is null
on conflict do nothing;

-- The club's reminder days, for the Monthly dues screen.
create or replace function public.dues_remind_days(p_club_id uuid)
returns integer[] language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.can_manage_dues(p_club_id) then
    raise exception 'Only the head coach or a secretary can see dues.' using errcode = '42501';
  end if;
  return coalesce(
    (select coalesce(d.remind_days, array[-d.remind_days_before, d.remind_days_after])
       from public.dues_settings d where d.club_id = p_club_id),
    '{-3,3}');
end;
$$;

-- Saves the club fee, the due day and the reminders together.
create or replace function public.save_dues(
  p_club_id uuid, p_monthly_fee numeric, p_due_day integer,
  p_remind_days integer[], p_remind_swimmers boolean, p_enabled boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_days integer[];
begin
  select coalesce(array_agg(distinct d order by d), '{}') into v_days
    from unnest(p_remind_days) d;
  if p_remind_days is null or array_position(p_remind_days, null) is not null
     or -14 > any (v_days) or 28 < any (v_days) then
    raise exception 'Reminders can be from 14 days before the due day to 28 days after it.';
  end if;
  if cardinality(v_days) > 10 then
    raise exception 'You can have up to 10 reminders.';
  end if;
  -- Checks who may save, the fee and the due day.
  perform public.save_dues_settings(p_club_id, p_monthly_fee, p_due_day, null, null,
                                    p_remind_swimmers, p_enabled);
  update public.dues_settings set remind_days = v_days where club_id = p_club_id;
end;
$$;

-- The same as in dues_inactive.sql, but for any number of reminders.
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
    select d.*, cl.name as club_name
      from public.dues_settings d
      join public.clubs cl on cl.id = d.club_id
     where d.enabled and cl.status = 'approved'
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
             public.dues_money(sum(o.fee))
               || ' for '
               || case when count(*) = 1 or count(distinct o.fee) = 1
                       then string_agg(o.first_name, ' and ' order by o.first_name)
                         || case when count(*) > 1 then ' (' || public.dues_money(min(o.fee)) || ' each)' else '' end
                       else string_agg(o.first_name || ' (' || public.dues_money(o.fee) || ')', ' and ' order by o.first_name)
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

revoke execute on function public.dues_remind_days(uuid) from public, anon;
grant execute on function public.dues_remind_days(uuid) to authenticated;
revoke execute on function public.save_dues(uuid, numeric, integer, integer[], boolean, boolean) from public, anon;
grant execute on function public.save_dues(uuid, numeric, integer, integer[], boolean, boolean) to authenticated;
revoke execute on function public.send_dues_reminders(date) from public, anon, authenticated;

commit;

-- Lets the app see the changes right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
select case when has_function_privilege('authenticated', 'public.save_dues(uuid, numeric, integer, integer[], boolean, boolean)', 'execute')
             and not has_function_privilege('authenticated', 'public.send_dues_reminders(date)', 'execute')
             and not has_table_privilege('authenticated', 'public.dues_reminders_sent', 'select')
            then 'Clubs can now choose their own dues reminders'
            else 'Something is missing - send a screenshot to Claude' end as result;
