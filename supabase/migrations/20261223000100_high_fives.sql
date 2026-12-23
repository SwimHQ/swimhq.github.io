-- =====================================================================
-- SwimHQ update: high fives
-- =====================================================================
-- Plain-English summary:
--   * Swimmers see their teammates' new best times from the last 30 days
--     and can give each one a clap or a fire. Tapping again takes it back.
--   * The teammate gets an alert. More high fives join the same alert
--     until it is read, so a good meet doesn't mean 50 alerts.
--   * A swimmer without their own login: the parents get the alert. It
--     doesn't name the teammates, because parents don't see other
--     families' swimmers.
--   * A "new best time" beats the swimmer's best from before that meet. A
--     first swim in an event isn't on the list.
--   * Only swimmers give high fives. Coaches can see them. Parents of
--     other swimmers can't.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

create table if not exists public.high_fives (
  result_id        uuid not null references public.swim_results (id) on delete cascade,
  from_swimmer_id  uuid not null references public.swimmers (id) on delete cascade,
  kind             text not null check (kind in ('clap', 'fire')),
  created_at       timestamptz not null default now(),
  primary key (result_id, from_swimmer_id)
);
create index if not exists high_fives_from_idx on public.high_fives (from_swimmer_id);

-- Read and changed only through the functions below.
alter table public.high_fives enable row level security;
revoke all on public.high_fives from anon, authenticated;

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('results', 'event', 'session_cancelled', 'session_added',
                  'session_restored', 'announcement', 'link_request', 'link_answer',
                  'dues', 'attendance_reminder', 'schedule_changed', 'high_five'));

-- ---------- The list --------------------------------------------------

-- The club's new best times from the last 30 days, newest first: each
-- active swimmer's best in an event, if it beat their best from before.
create or replace function public.club_new_bests(p_club_id uuid)
returns table (
  result_id   uuid,
  swimmer_id  uuid,
  first_name  text,
  last_name   text,
  course      text,
  stroke      text,
  distance    integer,
  time_cs     integer,
  dropped_cs  integer,
  meet_name   text,
  swim_date   date,
  claps       integer,
  fires       integer,
  my_kind     text,     -- what I gave: 'clap', 'fire' or empty
  is_me       boolean
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_today date := public.club_today(p_club_id);
begin
  perform public.require_signed_in();
  if not (p_club_id in (select public.my_team_club_ids()) or public.is_superadmin()) then
    raise exception 'Only the club''s swimmers and coaches can see this.' using errcode = '42501';
  end if;

  return query
  with best as (
    select distinct on (r.swimmer_id, r.course, r.stroke, r.distance) r.*
      from public.swim_results r
     where r.club_id = p_club_id
       and exists (select 1 from public.swimmers s where s.id = r.swimmer_id and s.status = 'active')
     order by r.swimmer_id, r.course, r.stroke, r.distance, r.time_cs, r.swim_date, r.id
  ), fresh as (
    select b.*, before.time_cs as before_cs
      from best b
      cross join lateral (
        select min(o.time_cs) as time_cs from public.swim_results o
         where o.swimmer_id = b.swimmer_id and o.course = b.course and o.stroke = b.stroke
           and o.distance = b.distance and o.swim_date < b.swim_date
      ) before
     where b.swim_date between v_today - 30 and v_today
       and before.time_cs > b.time_cs
  )
  select f.id, s.id, s.first_name, s.last_name, f.course::text, f.stroke::text, f.distance,
         f.time_cs, f.before_cs - f.time_cs, f.meet_name, f.swim_date,
         (select count(*) from public.high_fives h where h.result_id = f.id and h.kind = 'clap')::integer,
         (select count(*) from public.high_fives h where h.result_id = f.id and h.kind = 'fire')::integer,
         (select h.kind from public.high_fives h
            join public.swimmers g on g.id = h.from_swimmer_id and g.user_id = auth.uid()
           where h.result_id = f.id limit 1),
         s.user_id is not distinct from auth.uid()
    from fresh f
    join public.swimmers s on s.id = f.swimmer_id
   order by f.swim_date desc, (f.before_cs - f.time_cs)::numeric / f.before_cs desc, s.last_name, f.id
   limit 300;
end;
$$;

-- ---------- Giving one ------------------------------------------------

-- Tells the swimmer (or, without a login, their parents). Joins their
-- unread high five alert if there is one.
create or replace function public.notify_high_five(p_result public.swim_results, p_from public.swimmers)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_to public.swimmers;
  v_user uuid;
  v_row public.notifications;
  v_item jsonb;
  v_items jsonb;
  v_names text[];
  v_who text;
  v_events text;
  v_n integer;
  v_title text;
  v_body text;
begin
  select * into v_to from public.swimmers where id = p_result.swimmer_id;
  v_item := jsonb_build_object(
    'result', p_result.id, 'from', p_from.id, 'name', p_from.first_name,
    'event', p_result.distance || ' ' || case p_result.stroke::text
      when 'im' then 'IM' else initcap(p_result.stroke::text) end);

  for v_user in
    select v_to.user_id where v_to.user_id is not null
    union
    select l.parent_user_id from public.parent_links l
     where l.swimmer_id = v_to.id and v_to.user_id is null
  loop
    -- One at a time, so two high fives at once don't make two alerts.
    perform pg_advisory_xact_lock(hashtextextended('high_five:' || v_user || ':' || v_to.id, 0));
    -- Taking it back and giving it again isn't news.
    continue when exists (
      select 1 from public.notifications n
       where n.user_id = v_user and n.kind = 'high_five' and n.swimmer_id = v_to.id
         and n.data -> 'items' @> jsonb_build_array(
               jsonb_build_object('result', p_result.id, 'from', p_from.id)));

    v_row := null;
    select * into v_row from public.notifications n
     where n.user_id = v_user and n.kind = 'high_five' and n.swimmer_id = v_to.id and n.read_at is null
     order by n.id desc limit 1 for update;
    v_items := coalesce(v_row.data -> 'items', '[]'::jsonb) || jsonb_build_array(v_item);
    v_n := jsonb_array_length(v_items);

    select array_agg(x.name order by x.nr) into v_names
      from (select i ->> 'name' as name, min(nr) as nr
              from jsonb_array_elements(v_items) with ordinality e(i, nr)
             group by i ->> 'from', i ->> 'name') x;
    select string_agg(x.event, ', ' order by x.nr) into v_events
      from (select i ->> 'event' as event, min(nr) as nr
              from jsonb_array_elements(v_items) with ordinality e(i, nr)
             group by i ->> 'event') x;

    if v_to.user_id is null then
      v_title := v_to.first_name || case when v_n = 1 then ' got a high five!' else ' got ' || v_n || ' high fives!' end;
      v_body := 'From teammates, for ' || v_events;
    else
      v_title := case when v_n = 1 then 'You got a high five!' else 'You got ' || v_n || ' high fives!' end;
      v_who := case cardinality(v_names)
        when 1 then v_names[1]
        when 2 then v_names[1] || ' and ' || v_names[2]
        else v_names[1] || ', ' || v_names[2] || ' and ' || (cardinality(v_names) - 2) || ' more' end;
      v_body := 'From ' || v_who || ', for ' || v_events;
    end if;

    if v_row.id is not null then
      update public.notifications
         set data = jsonb_build_object('items', v_items), title = v_title, body = v_body, created_at = now()
       where id = v_row.id;
    else
      insert into public.notifications (user_id, club_id, kind, swimmer_id, title, body, data, group_key)
      values (v_user, p_result.club_id, 'high_five', v_to.id, v_title, v_body,
              jsonb_build_object('items', v_items), 'high_five:' || v_to.id || ':' || txid_current());
    end if;
  end loop;
end;
$$;

-- Gives a teammate's best time a 'clap' or 'fire' (changing it if there
-- was one), or takes mine back when p_kind is empty.
create or replace function public.give_high_five(p_result_id uuid, p_kind text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_result public.swim_results;
  v_me public.swimmers;
  v_new boolean;
begin
  perform public.require_signed_in();
  if p_kind is not null and p_kind not in ('clap', 'fire') then
    raise exception 'Pick a clap or a fire.';
  end if;
  select * into v_result from public.swim_results where id = p_result_id;
  select * into v_me from public.swimmers
   where club_id = v_result.club_id and user_id = auth.uid() and status = 'active' limit 1;
  if v_me.id is null then
    raise exception 'Only swimmers in this club can give high fives.' using errcode = '42501';
  end if;
  if p_kind is null then
    delete from public.high_fives where result_id = p_result_id and from_swimmer_id = v_me.id;
    return;
  end if;
  if v_result.swimmer_id = v_me.id then
    raise exception 'High fives are for your teammates.';
  end if;
  if not exists (select 1 from public.club_new_bests(v_result.club_id) b where b.result_id = p_result_id) then
    raise exception 'That time isn''t on the list of new best times anymore.';
  end if;
  insert into public.high_fives (result_id, from_swimmer_id, kind) values (p_result_id, v_me.id, p_kind)
  on conflict (result_id, from_swimmer_id) do update set kind = excluded.kind
  returning (xmax = 0) into v_new;
  if v_new then
    perform public.notify_high_five(v_result, v_me);
  end if;
end;
$$;

-- ---------- Who may call what -----------------------------------------

revoke execute on function public.notify_high_five(public.swim_results, public.swimmers) from public, anon, authenticated;
revoke execute on function public.club_new_bests(uuid) from public, anon;
revoke execute on function public.give_high_five(uuid, text) from public, anon;
grant execute on function public.club_new_bests(uuid) to authenticated;
grant execute on function public.give_high_five(uuid, text) to authenticated;
