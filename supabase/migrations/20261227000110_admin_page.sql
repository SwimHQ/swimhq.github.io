-- =====================================================================
-- SwimHQ update: the app owner's admin page
-- =====================================================================
-- Plain-English summary:
--   * A list of everyone with a SwimHQ login: name, email, the day they
--     signed up, the last time they signed in, and their clubs.
--   * A list of the important changes: who did what, and when.
--   * The groundwork for plans and refunds. It is SWITCHED OFF: nothing is
--     shown to anyone, every club stays on the free plan, and the two
--     functions that change a plan or ask for a refund refuse to run.
--   * Only the app owner (superadmin) can use any of this. The database
--     checks it each time, not just the app.
--
-- Turning plans and refunds on later: a payment company has to be
-- connected first, because a refund here is only a request that the
-- payment company still has to pay out. After that, run this one line:
--     update public.app_switches set is_on = true where name = 'plans';
--
-- Safe to run more than once (it never turns the switch back off).
-- =====================================================================

create or replace function public.require_superadmin()
returns void language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_signed_in();
  if not public.is_superadmin() then
    raise exception 'Only the app owner can do this.' using errcode = '42501';
  end if;
end;
$$;

-- ---------- 1. Everyone with a login ----------------------------------

create or replace function public.admin_people()
returns table (
  user_id uuid, full_name text, email text,
  signed_up_at timestamptz, last_sign_in_at timestamptz,
  is_owner boolean, clubs jsonb, schools jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_superadmin();
  return query
  select u.id, coalesce(trim(p.full_name), ''), u.email::text,
         u.created_at, u.last_sign_in_at,
         exists (select 1 from public.superadmins a where a.user_id = u.id),
         coalesce((select jsonb_agg(jsonb_build_object(
                            'id', c.id, 'name', c.name, 'status', c.status, 'role', m.role)
                          order by c.name, m.role)
                     from public.club_members m join public.clubs c on c.id = m.club_id
                    where m.user_id = u.id), '[]'::jsonb),
         coalesce((select jsonb_agg(s.name order by s.name)
                     from public.school_admins a join public.schools s on s.id = a.school_id
                    where a.user_id = u.id), '[]'::jsonb)
    from auth.users u
    left join public.profiles p on p.id = u.id
   order by lower(coalesce(nullif(trim(p.full_name), ''), u.email::text)), u.id;
end;
$$;

-- Called after the app sent someone a password email, so the log shows it.
create or replace function public.admin_log_password_reset(p_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_superadmin();
  if not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'That account doesn''t exist any more.';
  end if;
  perform public.write_audit(null, 'password_reset_sent',
                             jsonb_build_object('user_id', p_user_id));
end;
$$;

-- ---------- 2. The log of changes -------------------------------------
-- Club changes and school changes together, newest first, one page at a
-- time. p_until is the moment the page was opened, so new changes don't
-- push rows onto the next page. "about" is who or what was changed.

create or replace function public.admin_changes(
  p_until timestamptz, p_mine boolean default false,
  p_offset integer default 0, p_limit integer default 50)
returns table (
  entry text, happened_at timestamptz, by_me boolean, actor text,
  place text, action text, about text, details jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_superadmin();
  return query
  with page as (
    select * from (
      select 'club-' || l.id as entry, l.created_at, l.actor_id, l.action, l.details,
             l.club_id, null::uuid as school_id
        from public.audit_log l
      union all
      select 'school-' || l.id, l.created_at, l.actor_id, l.action, l.details,
             null::uuid, l.school_id
        from public.school_audit_log l
    ) e
     where e.created_at <= p_until
       and (not coalesce(p_mine, false) or e.actor_id = auth.uid())
     order by e.created_at desc, e.entry desc
     offset greatest(coalesce(p_offset, 0), 0)
     limit least(greatest(coalesce(p_limit, 50), 1), 200)
  ), ids as (
    -- The log keeps ids as text; anything that isn't an id is skipped.
    select page.*,
           case when x.swimmer ~ '^[0-9a-f-]{36}$' then x.swimmer::uuid end as swimmer_id,
           case when x.person  ~ '^[0-9a-f-]{36}$' then x.person::uuid  end as person_id
      from page,
           lateral (select page.details ->> 'swimmer_id' as swimmer,
                           coalesce(page.details ->> 'coach', page.details ->> 'user_id',
                                    page.details ->> 'to') as person) x
  )
  select i.entry, i.created_at, coalesce(i.actor_id = auth.uid(), false),
         coalesce(nullif(trim(a.full_name), ''), a.email),
         coalesce(c.name, s.name), i.action,
         coalesce(i.details ->> 'name', i.details ->> 'swimmer',
                  nullif(concat_ws(' ', w.first_name, w.last_name), ''),
                  nullif(trim(o.full_name), ''), o.email,
                  i.details ->> 'title', i.details ->> 'meet'),
         i.details
    from ids i
    left join public.profiles a on a.id = i.actor_id
    left join public.clubs c on c.id = i.club_id
    left join public.schools s on s.id = i.school_id
    left join public.swimmers w on w.id = i.swimmer_id
    left join public.profiles o on o.id = i.person_id
   order by i.created_at desc, i.entry desc;
end;
$$;

-- ---------- 3. Plans and refunds, switched off ------------------------

create table if not exists public.app_switches (
  name   text primary key,
  is_on  boolean not null default false
);
insert into public.app_switches (name) values ('plans') on conflict (name) do nothing;

-- One row per payment a club made. Only the payment company's connection
-- will add rows; the app never can. Rows stay when a club is deleted.
create table if not exists public.club_payments (
  id            uuid primary key default gen_random_uuid(),
  club_id       uuid references public.clubs (id) on delete set null,
  club_name     text not null,
  amount_cents  bigint not null check (amount_cents > 0),
  currency      text not null default 'PHP' check (currency ~ '^[A-Z]{3}$'),
  -- The payment company's own number for this payment.
  provider_ref  text not null unique,
  paid_at       timestamptz not null default now()
);
create index if not exists club_payments_club_idx on public.club_payments (club_id);

-- "requested" until the payment company says it was paid back or refused.
create table if not exists public.club_refunds (
  id            uuid primary key default gen_random_uuid(),
  payment_id    uuid not null references public.club_payments (id) on delete restrict,
  amount_cents  bigint not null check (amount_cents > 0),
  reason        text not null check (length(trim(reason)) between 1 and 500),
  status        text not null default 'requested' check (status in ('requested', 'refunded', 'failed')),
  requested_by  uuid references auth.users (id) on delete set null,
  requested_at  timestamptz not null default now()
);
create index if not exists club_refunds_payment_idx on public.club_refunds (payment_id);
create index if not exists club_refunds_requested_by_idx on public.club_refunds (requested_by);

alter table public.app_switches  enable row level security;
alter table public.club_payments enable row level security;
alter table public.club_refunds  enable row level security;
revoke all on public.app_switches, public.club_payments, public.club_refunds from anon, authenticated;

create or replace function public.plans_on()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select is_on from public.app_switches where name = 'plans'), false)
$$;

create or replace function public.require_plans_on()
returns void language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_superadmin();
  if not public.plans_on() then
    raise exception 'Plans and refunds are switched off.';
  end if;
end;
$$;

-- What the admin page shows about plans. While the switch is off it says
-- only that, and the page shows nothing.
create or replace function public.admin_plans()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_superadmin();
  if not public.plans_on() then
    return jsonb_build_object('on', false);
  end if;
  return jsonb_build_object(
    'on', true,
    'clubs', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'plan', plan)
                                        order by name, id) from public.clubs), '[]'::jsonb),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id, 'club', p.club_name, 'amount_cents', p.amount_cents,
               'currency', p.currency, 'paid_at', p.paid_at,
               'refund_cents', (select coalesce(sum(r.amount_cents), 0) from public.club_refunds r
                                 where r.payment_id = p.id and r.status <> 'failed'))
             order by p.paid_at desc, p.id)
        from (select * from public.club_payments order by paid_at desc, id limit 200) p), '[]'::jsonb));
end;
$$;

create or replace function public.admin_set_club_plan(p_club_id uuid, p_plan public.club_plan)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_old public.club_plan;
begin
  perform public.require_plans_on();
  select plan into v_old from public.clubs where id = p_club_id for update;
  if v_old is null then
    raise exception 'Club not found.';
  end if;
  if p_plan is null or v_old = p_plan then return; end if;
  update public.clubs set plan = p_plan where id = p_club_id;
  perform public.write_audit(p_club_id, 'club_plan_changed',
                             jsonb_build_object('old_plan', v_old, 'new_plan', p_plan));
end;
$$;

-- Asks for some or all of a payment back. It can never add up to more than
-- was paid. No money moves here; the payment company does that part.
create or replace function public.admin_request_refund(
  p_payment_id uuid, p_amount_cents bigint, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_payment public.club_payments;
  v_already bigint;
  v_id uuid;
begin
  perform public.require_plans_on();
  -- Locked, so two refunds at the same moment can't both fit.
  select * into v_payment from public.club_payments where id = p_payment_id for update;
  if v_payment.id is null then
    raise exception 'Payment not found.';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'Type how much to give back.';
  end if;
  if length(trim(coalesce(p_reason, ''))) = 0 then
    raise exception 'Type a reason for the refund.';
  end if;
  select coalesce(sum(amount_cents), 0) into v_already
    from public.club_refunds where payment_id = p_payment_id and status <> 'failed';
  if v_already + p_amount_cents > v_payment.amount_cents then
    raise exception 'That is more than what is left of this payment.';
  end if;
  insert into public.club_refunds (payment_id, amount_cents, reason, requested_by)
  values (p_payment_id, p_amount_cents, trim(p_reason), auth.uid())
  returning id into v_id;
  perform public.write_audit(v_payment.club_id, 'refund_requested', jsonb_build_object(
    'name', v_payment.club_name, 'refund_id', v_id,
    'amount_cents', p_amount_cents, 'currency', v_payment.currency));
  return v_id;
end;
$$;

-- ---------- Who can run what ------------------------------------------
-- Signed-in people may call the admin functions, but each one stops
-- anyone who isn't the app owner.

revoke execute on function public.require_superadmin() from public, anon, authenticated;
revoke execute on function public.plans_on() from public, anon, authenticated;
revoke execute on function public.require_plans_on() from public, anon, authenticated;
revoke execute on function public.admin_people() from public, anon;
revoke execute on function public.admin_log_password_reset(uuid) from public, anon;
revoke execute on function public.admin_changes(timestamptz, boolean, integer, integer) from public, anon;
revoke execute on function public.admin_plans() from public, anon;
revoke execute on function public.admin_set_club_plan(uuid, public.club_plan) from public, anon;
revoke execute on function public.admin_request_refund(uuid, bigint, text) from public, anon;
grant execute on function public.admin_people() to authenticated;
grant execute on function public.admin_log_password_reset(uuid) to authenticated;
grant execute on function public.admin_changes(timestamptz, boolean, integer, integer) to authenticated;
grant execute on function public.admin_plans() to authenticated;
grant execute on function public.admin_set_club_plan(uuid, public.club_plan) to authenticated;
grant execute on function public.admin_request_refund(uuid, bigint, text) to authenticated;

-- Lets the app see the new functions right away.
notify pgrst, 'reload schema';

-- ---------- Check -----------------------------------------------------
-- Shows "The admin page is ready" when everything above is in place.
select case when has_function_privilege('authenticated', 'public.admin_people()', 'execute')
             and has_function_privilege('authenticated', 'public.admin_changes(timestamptz, boolean, integer, integer)', 'execute')
             and not has_function_privilege('anon', 'public.admin_people()', 'execute')
             and not has_table_privilege('authenticated', 'public.club_payments', 'select')
             and exists (select 1 from public.app_switches where name = 'plans')
            then 'The admin page is ready' else 'Something is missing - send a screenshot to Claude' end as result;
