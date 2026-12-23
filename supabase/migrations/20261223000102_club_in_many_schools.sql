-- =====================================================================
-- SwimHQ update: a club can be in several organizations
-- =====================================================================
-- Plain-English summary:
--   * A club can now be in more than one school / organization.
--   * One of them is its MAIN organization (clubs.school_id, as before).
--     Its admins keep head coach rights in the club. Nothing changes for
--     clubs that are in one school today.
--   * Any others are EXTRA organizations. Their admins can only look:
--     swimmers, times, Hall of Fame and attendance numbers. They can't
--     change anything, and they don't see dues, contact details,
--     coaches' notes or why someone was excused.
--   * The club counts in every organization's dashboard, Hall of Fame,
--     news and time standards.
--   * The club's own head coach joins with the organization's code, can
--     leave, and picks which organization is the main one.
--
-- Run this once in the Supabase SQL Editor. Running it again is safe.
-- =====================================================================

-- ---------- 1. The extra organizations of a club ----------------------

-- The id column is the primary key on purpose. With (club_id, school_id)
-- as the key, the API would see a second link between clubs and schools
-- and refuse the app's existing "clubs with their school" requests.
create table if not exists public.club_extra_schools (
  id        uuid primary key default gen_random_uuid(),
  club_id   uuid not null references public.clubs (id) on delete cascade,
  school_id uuid not null references public.schools (id) on delete cascade,
  added_by  uuid references auth.users (id) on delete set null,
  joined_at timestamptz not null default now(),
  constraint club_extra_schools_once unique (club_id, school_id)
);
create index if not exists club_extra_schools_school_idx
  on public.club_extra_schools (school_id);

alter table public.club_extra_schools enable row level security;
revoke all on public.club_extra_schools from anon, authenticated;

-- ---------- 2. Who is in what -----------------------------------------

-- Every club of a school: the ones it runs and the ones it can view.
create or replace function public.school_club_ids(p_school_id uuid)
returns setof uuid language sql stable security definer set search_path = '' rows 20 as $$
  select c.id from public.clubs c where c.school_id = p_school_id
  union
  select x.club_id from public.club_extra_schools x where x.school_id = p_school_id
$$;

-- Every school a club is in.
create or replace function public.club_school_ids(p_club_id uuid)
returns setof uuid language sql stable security definer set search_path = '' rows 3 as $$
  select c.school_id from public.clubs c where c.id = p_club_id and c.school_id is not null
  union
  select x.school_id from public.club_extra_schools x where x.club_id = p_club_id
$$;

-- True when the signed-in person is in a club of this school.
create or replace function public.is_in_school(p_school_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.school_club_ids(p_school_id) as x(club_id)
     where public.is_club_member(x.club_id))
$$;

-- Clubs the signed-in person can only look at: they are an admin of an
-- extra organization of the club. Suspended schools give no rights.
create or replace function public.my_view_only_club_ids()
returns setof uuid language sql stable security definer set search_path = '' rows 20 as $$
  select x.club_id
    from public.school_admins a
    join public.schools s on s.id = a.school_id and s.status <> 'suspended'
    join public.club_extra_schools x on x.school_id = a.school_id
   where a.user_id = auth.uid()
$$;

create or replace function public.is_school_viewer_of_club(p_club_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(p_club_id in (select public.my_view_only_club_ids()), false)
$$;

-- ---------- 3. Joining, leaving, picking the main one ------------------

-- The head coach types an organization's code. The first one becomes the
-- main organization, any later one is an extra (view only).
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
  v_row := public.take_school_code(p_code, 'club_join');
  select * into v_school from public.schools where id = v_row.school_id;
  if v_school.id in (select public.club_school_ids(p_club_id)) then
    raise exception 'This club is already part of %.', v_school.name;
  end if;

  if v_club.school_id is not null then
    insert into public.club_extra_schools (club_id, school_id, added_by)
    values (p_club_id, v_school.id, v_user);
  else
    v_clash := public.school_coach_clashes(v_school.id, p_club_id);
    if v_clash > 0 then
      raise exception '% of your coaches already coach another club in this school. A coach can be in only one club of a school.', v_clash;
    end if;
    update public.clubs
       set school_id = v_school.id,
           status = case when status = 'pending' and v_school.status = 'approved' then 'approved' else status end,
           approved_at = case when status = 'pending' and v_school.status = 'approved' then now() else approved_at end
     where id = p_club_id;
  end if;

  perform public.write_audit(p_club_id, 'club_joined_school',
    jsonb_build_object('school_id', v_school.id, 'view_only', v_club.school_id is not null));
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (v_school.id, v_user, 'club_joined',
          jsonb_build_object('club_id', p_club_id, 'name', v_club.name,
                             'view_only', v_club.school_id is not null));
  return v_school.id;
end;
$$;

-- Takes a club out of an extra organization. The head coach, the main
-- organization, that organization's own admins or the app owner can.
-- (Leaving the main one is still leave_school.)
create or replace function public.leave_extra_school(p_club_id uuid, p_school_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_name text;
begin
  perform public.require_signed_in();
  if not (public.is_head_coach(p_club_id) or public.is_school_admin(p_school_id)
          or public.is_superadmin()) then
    raise exception 'Only the head coach, an admin of the organization or the app owner can do this.' using errcode = '42501';
  end if;
  delete from public.club_extra_schools where club_id = p_club_id and school_id = p_school_id;
  if not found then
    raise exception 'This club is not in that organization.';
  end if;
  select name into v_name from public.clubs where id = p_club_id;
  perform public.write_audit(p_club_id, 'club_left_school',
    jsonb_build_object('school_id', p_school_id, 'view_only', true));
  insert into public.school_audit_log (school_id, actor_id, action, details)
  values (p_school_id, auth.uid(), 'club_left',
          jsonb_build_object('club_id', p_club_id, 'name', v_name, 'view_only', true));
end;
$$;

-- The club's own head coach picks which organization is the main one.
-- The old main one stays, as view only. Admins of an organization can't
-- do this, so nobody can hand themselves the club.
create or replace function public.set_main_school(p_club_id uuid, p_school_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := public.require_signed_in();
  v_club public.clubs;
  v_school public.schools;
  v_clash integer;
begin
  select * into v_club from public.clubs where id = p_club_id for update;
  if v_club.id is null or not exists (
    select 1 from public.club_members
    where club_id = p_club_id and user_id = v_user and role = 'head_coach') then
    raise exception 'Only the head coach of this club can pick its main organization.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.club_extra_schools
                 where club_id = p_club_id and school_id = p_school_id) then
    raise exception 'Join that organization first.';
  end if;
  select * into v_school from public.schools where id = p_school_id;
  if v_school.status = 'suspended' then
    raise exception 'That organization is suspended.';
  end if;
  v_clash := public.school_coach_clashes(p_school_id, p_club_id);
  if v_clash > 0 then
    raise exception '% of your coaches already coach another club in this school. A coach can be in only one club of a school.', v_clash;
  end if;

  delete from public.club_extra_schools where club_id = p_club_id and school_id = p_school_id;
  if v_club.school_id is not null then
    insert into public.club_extra_schools (club_id, school_id, added_by)
    values (p_club_id, v_club.school_id, v_user);
  end if;
  update public.clubs
     set school_id = p_school_id,
         status = case when status = 'pending' and v_school.status = 'approved' then 'approved' else status end,
         approved_at = case when status = 'pending' and v_school.status = 'approved' then now() else approved_at end
   where id = p_club_id;

  perform public.write_audit(p_club_id, 'main_school_changed',
    jsonb_build_object('from', v_club.school_id, 'to', p_school_id));
  insert into public.school_audit_log (school_id, actor_id, action, details)
  select s, v_user, 'main_school_changed',
         jsonb_build_object('club_id', p_club_id, 'name', v_club.name, 'is_main', s = p_school_id)
    from unnest(array[v_club.school_id, p_school_id]) s
   where s is not null;
end;
$$;

-- ---------- 4. Lists for the app --------------------------------------

-- The organizations of a club, main one first.
create or replace function public.list_club_schools(p_club_id uuid)
returns table (school_id uuid, name text, short_name text, is_main boolean)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'You can only see your own club''s organizations.' using errcode = '42501';
  end if;
  return query
    select s.id, s.name, s.short_name,
           s.id is not distinct from (select c.school_id from public.clubs c where c.id = p_club_id)
      from public.schools s
     where s.id in (select public.club_school_ids(p_club_id))
     order by 4 desc, lower(s.name);
end;
$$;

-- The clubs of an organization; view_only marks the ones it only looks at.
create or replace function public.list_school_clubs(p_school_id uuid)
returns table (id uuid, name text, status text, view_only boolean)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()) then
    raise exception 'Only the school''s admins can see this.' using errcode = '42501';
  end if;
  return query
    select c.id, c.name, c.status::text, c.school_id is distinct from p_school_id
      from public.clubs c
     where c.id in (select public.school_club_ids(p_school_id))
     order by lower(c.name);
end;
$$;

-- ---------- 5. School pages count every club in the organization -------
-- (Same as before, but clubs that are in it as an extra count too.)

CREATE OR REPLACE FUNCTION public.school_club_stats(p_school_id uuid, p_from date, p_to date)
 RETURNS TABLE(club_id uuid, club_name text, club_status text, swimmers integer, groups integer, coaches integer, sessions integer, marks integer, attendance_pct numeric, pb_swims integer, pb_swimmers integer, avg_drop_pct numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
           sum(case when a.status::text in ('present', 'competition') then 1.0
                    when a.status::text in ('late', 'early_up', 'dnf') then 0.5
                    else 0 end) filter (where a.status <> 'excused') as score
      from public.attendance a
      join public.sessions s on s.id = a.session_id
      join public.groups g on g.id = s.group_id
     where a.club_id in (select id from clubs)
       and s.session_date between p_from and p_to
       and not g.left_out_of_attendance
       and (a.status <> 'absent' or public.expected_at_session(s.id, a.swimmer_id))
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
         case when coalesce(m.counted, 0) > 0 then round(m.score * 100.0 / m.counted, 1) end,
         coalesce(p.n, 0)::integer,
         coalesce(p.people, 0)::integer,
         round(p.drop, 2)
    from clubs c
    left join marks m on m.club_id = c.id
    left join held h on h.club_id = c.id
    left join pbs p on p.club_id = c.id
   order by c.name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.school_team_records(p_school_id uuid)
 RETURNS TABLE(course text, stroke text, distance integer, gender text, age integer, place integer, swimmer_id uuid, swimmer_name text, time_cs integer, meet_name text, swim_date date, end_date date)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()
          or public.is_in_school(p_school_id)) then
    raise exception 'Only people in this school can see its Hall of Fame.' using errcode = '42501';
  end if;

  return query
  with swims as (
    select r.course::text as course, r.stroke::text as stroke, r.distance,
           s.gender::text as gender, r.swimmer_id,
           trim(s.first_name) || ' ' || trim(s.last_name) || ' (' || cl.name || ')' as swimmer_name,
           lower(trim(s.first_name)) || '|' || lower(trim(s.last_name)) || '|' || s.birth_date::text as person,
           (extract(year from r.swim_date) - extract(year from s.birth_date))::integer as age,
           r.time_cs, r.meet_name, r.swim_date, r.end_date
      from public.swim_results r
      join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
      join public.clubs cl on cl.id = r.club_id
     where cl.id in (select public.school_club_ids(p_school_id))
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best_ever as (
    select distinct on (course, stroke, distance, person)
           course, stroke, distance, gender, null::integer as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date, person
      from swims
     order by course, stroke, distance, person, time_cs, swim_date
  ),
  -- Each swimmer's best in each event at each age.
  best_at_age as (
    select distinct on (course, stroke, distance, person, age)
           course, stroke, distance, gender, age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date, person
      from swims
     order by course, stroke, distance, person, age, time_cs, swim_date
  ),
  ranked as (
    select b.*,
           dense_rank() over (partition by course, stroke, distance, gender, age
                              order by time_cs)::integer as place
      from (select * from best_ever union all select * from best_at_age) b
  )
  select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name,
         time_cs, meet_name, swim_date, end_date
    from ranked
   where place <= 10
   order by course, stroke, distance, gender, age nulls first, place, swim_date, swimmer_name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.school_team_relay_records(p_school_id uuid)
 RETURNS TABLE(relay_id uuid, course text, stroke text, distance integer, leg_distance integer, gender text, place integer, relay_letter text, time_cs integer, meet_name text, swim_date date, end_date date, swimmers text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()
          or public.is_in_school(p_school_id)) then
    raise exception 'Only people in this school can see its Hall of Fame.' using errcode = '42501';
  end if;

  return query
  with ranked as (
    select r.*,
           dense_rank() over (partition by r.course, r.stroke, r.distance, r.gender
                              order by r.time_cs)::integer as place
      from public.relay_results r
      join public.clubs cl on cl.id = r.club_id
     where cl.id in (select public.school_club_ids(p_school_id))
  )
  select r.id, r.course::text, r.stroke, r.distance, r.leg_distance, r.gender, r.place,
         (select name from public.clubs where id = r.club_id) || ' ' || r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
         coalesce((
           select array_agg(coalesce(trim(s.first_name) || ' ' || trim(s.last_name), l.printed_name)
                            order by l.leg)
             from public.relay_legs l
             left join public.swimmers s on s.id = l.swimmer_id
            where l.relay_id = r.id), '{}')
    from ranked r
   where r.place <= 10
   order by r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.school_hall_of_fame(p_school_id uuid, p_course text, p_age integer DEFAULT NULL::integer)
 RETURNS TABLE(course text, stroke text, distance integer, gender text, age integer, place integer, swimmer_id uuid, swimmer_name text, time_cs integer, meet_name text, swim_date date, end_date date)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()
          or public.is_in_school(p_school_id)) then
    raise exception 'Only people in this school can see its Hall of Fame.' using errcode = '42501';
  end if;

  return query
  with swims as (
    select r.course::text as course, r.stroke::text as stroke, r.distance,
           s.gender::text as gender, r.swimmer_id,
           trim(s.first_name) || ' ' || trim(s.last_name) || ' (' || cl.name || ')' as swimmer_name,
           lower(trim(s.first_name)) || '|' || lower(trim(s.last_name)) || '|' || s.birth_date::text as person,
           (extract(year from r.swim_date) - extract(year from s.birth_date))::integer as age,
           r.time_cs, r.meet_name, r.swim_date, r.end_date
      from public.swim_results r
      join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
      join public.clubs cl on cl.id = r.club_id
     where cl.id in (select public.school_club_ids(p_school_id))
       and r.course::text = p_course
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
       and (p_age is null
            or (extract(year from r.swim_date) - extract(year from s.birth_date))::integer = p_age)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best as (
    select distinct on (course, stroke, distance, person)
           course, stroke, distance, gender, p_age as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date, person
      from swims
     order by course, stroke, distance, person, time_cs, swim_date
  ),
  ranked as (
    select b.*,
           dense_rank() over (partition by course, stroke, distance, gender
                              order by time_cs)::integer as place
      from best b
  )
  select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name,
         time_cs, meet_name, swim_date, end_date
    from ranked
   where place <= 10
   order by course, stroke, distance, gender, place, swim_date, swimmer_name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.school_record_ages(p_school_id uuid)
 RETURNS TABLE(gender text, age integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_school_admin(p_school_id) or public.is_superadmin()
          or public.is_in_school(p_school_id)) then
    raise exception 'Only people in this school can see its Hall of Fame.' using errcode = '42501';
  end if;

  return query
  select distinct s.gender::text,
         (extract(year from r.swim_date) - extract(year from s.birth_date))::integer
    from public.swim_results r
    join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
    join public.clubs cl on cl.id = r.club_id
   where cl.id in (select public.school_club_ids(p_school_id))
     and r.source <> 'transfer'
     and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
   order by 1, 2;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.post_school_announcement(p_school_id uuid, p_title text, p_body text DEFAULT ''::text, p_club_ids uuid[] DEFAULT '{}'::uuid[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
   where id in (select public.school_club_ids(p_school_id))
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
$function$
;

-- Time standards of every organization the club is in.

CREATE OR REPLACE FUNCTION public.list_time_standards(p_club_id uuid)
 RETURNS TABLE(id uuid, name text, course text, levels text[], file_name text, cut_count integer, created_at timestamp with time zone, school_wide boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'You can only see your own club''s standards.' using errcode = '42501';
  end if;
  return query
    select t.id, t.name, t.course::text, t.levels, t.file_name,
           (select count(*)::integer from public.time_standard_cuts c where c.standard_id = t.id),
           t.created_at, t.school_id is not null
      from public.time_standards t
     where t.club_id = p_club_id
        or t.school_id in (select public.club_school_ids(p_club_id))
     order by t.school_id is not null, t.created_at desc;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.swimmer_standard_cuts(p_swimmer_id uuid)
 RETURNS TABLE(standard_id uuid, standard_name text, course text, levels text[], age_min integer, age_max integer, stroke text, distance integer, level text, time_cs integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_s public.swimmers;
begin
  select * into v_s from public.swimmers where id = p_swimmer_id;
  if v_s.id is null then return; end if;
  if not (public.is_club_member(v_s.club_id) or public.is_self_or_parent_of(p_swimmer_id)
          or public.is_superadmin() or public.is_school_viewer_of_club(v_s.club_id)) then
    raise exception 'You can''t see this swimmer''s standards.' using errcode = '42501';
  end if;
  return query
    with ages as (
      select distinct (extract(year from r.swim_date) - extract(year from v_s.birth_date))::integer as age
        from public.swim_results r where r.swimmer_id = p_swimmer_id
      union
      select (extract(year from current_date) - extract(year from v_s.birth_date))::integer
    )
    select t.id, t.name, t.course::text, t.levels, c.age_min, c.age_max,
           c.stroke::text, c.distance, c.level, c.time_cs
      from public.time_standards t
      join public.time_standard_cuts c on c.standard_id = t.id
     where (t.club_id = v_s.club_id or t.school_id in (select public.club_school_ids(v_s.club_id)))
       and c.gender = v_s.gender
       and exists (select 1 from ages a
                    where a.age >= c.age_min and (c.age_max is null or a.age <= c.age_max))
     order by t.id, c.stroke, c.distance, c.age_min, c.level;
end;
$function$
;

-- ---------- 6. What view-only organizations can open -------------------
-- Attendance numbers, but never coaches' notes or why someone was excused.

CREATE OR REPLACE FUNCTION public.club_attendance_summary(p_club_id uuid, p_from date, p_to date)
 RETURNS TABLE(swimmer_id uuid, first_name text, last_name text, swimmer_status text, current_group_id uuid, current_group_name text, current_group_level integer, current_group_colour text, group_id uuid, group_name text, group_level integer, group_colour text, present integer, late integer, early_up integer, dnf integer, absent integer, excused integer, group_left_out boolean, current_group_left_out boolean, competition integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public.require_signed_in();
  if not (public.is_coach(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Only coaches can see this.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select sw.id, sw.first_name, sw.last_name, sw.status::text, sw.current_group_id,
         cg.name, cg.level, cg.colour,
         g.id, g.name, g.level, g.colour,
         (count(*) filter (where a.status = 'present'))::integer,
         (count(*) filter (where a.status = 'late'))::integer,
         (count(*) filter (where a.status = 'early_up'))::integer,
         (count(*) filter (where a.status = 'dnf'))::integer,
         (count(*) filter (where a.status = 'absent'))::integer,
         (count(*) filter (where a.status = 'excused'))::integer,
         g.left_out_of_attendance,
         coalesce(cg.left_out_of_attendance, false),
         (count(*) filter (where a.status::text = 'competition'))::integer
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  join public.swimmers sw on sw.id = a.swimmer_id
  left join public.groups cg on cg.id = sw.current_group_id
  where a.club_id = p_club_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or public.expected_at_session(s.id, sw.id))
  group by sw.id, g.id, cg.id
  order by g.level desc, g.name, sw.last_name, sw.first_name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.swimmer_attendance(p_swimmer_id uuid, p_from date, p_to date)
 RETURNS TABLE(session_id uuid, session_date date, start_time time without time zone, end_time time without time zone, label text, group_name text, status text, excuse_reason text, note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare
  v_club uuid;
  v_coach boolean;
  v_viewer boolean;
  v_family boolean;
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
  if not (v_coach or v_family or v_viewer) then
    raise exception 'You can only see your own attendance.' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Pick a range of up to one year.';
  end if;

  return query
  select s.id, s.session_date, s.start_time, s.end_time, s.label, g.name,
         a.status::text, case when v_coach or v_family then a.excuse_reason::text end,
         case when v_coach then a.note end
  from public.attendance a
  join public.sessions s on s.id = a.session_id
  join public.groups g on g.id = s.group_id
  where a.swimmer_id = p_swimmer_id
    and s.session_date between p_from and p_to
    and (a.status <> 'absent' or public.expected_at_session(s.id, p_swimmer_id))
  order by s.session_date desc, s.start_time desc;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.team_records(p_club_id uuid)
 RETURNS TABLE(course text, stroke text, distance integer, gender text, age integer, place integer, swimmer_id uuid, swimmer_name text, time_cs integer, meet_name text, swim_date date, end_date date)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with swims as (
    select r.course::text as course, r.stroke::text as stroke, r.distance,
           s.gender::text as gender, r.swimmer_id,
           trim(s.first_name) || ' ' || trim(s.last_name) as swimmer_name,
           (extract(year from r.swim_date) - extract(year from s.birth_date))::integer as age,
           r.time_cs, r.meet_name, r.swim_date, r.end_date
      from public.swim_results r
      join public.swimmers s on s.id = r.swimmer_id and s.club_id = r.club_id
     where r.club_id = p_club_id
       and r.source <> 'transfer'  -- copies made when a swimmer moved clubs
       -- only times swum while the swimmer was in the club
       and (s.status = 'active' or s.left_on is null or r.swim_date <= s.left_on)
  ),
  -- Each swimmer's best in each event (earliest if they swam it twice).
  best_ever as (
    select distinct on (course, stroke, distance, swimmer_id)
           course, stroke, distance, gender, null::integer as age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, time_cs, swim_date
  ),
  -- Each swimmer's best in each event at each age.
  best_at_age as (
    select distinct on (course, stroke, distance, swimmer_id, age)
           course, stroke, distance, gender, age, swimmer_id,
           swimmer_name, time_cs, meet_name, swim_date, end_date
      from swims
     order by course, stroke, distance, swimmer_id, age, time_cs, swim_date
  ),
  ranked as (
    select b.*,
           dense_rank() over (partition by course, stroke, distance, gender, age
                              order by time_cs)::integer as place
      from (select * from best_ever union all select * from best_at_age) b
  )
  select course, stroke, distance, gender, age, place, swimmer_id, swimmer_name,
         time_cs, meet_name, swim_date, end_date
    from ranked
   where place <= 3
   order by course, stroke, distance, gender, age nulls first, place, swim_date, swimmer_name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.team_relay_records(p_club_id uuid)
 RETURNS TABLE(relay_id uuid, course text, stroke text, distance integer, leg_distance integer, gender text, place integer, relay_letter text, time_cs integer, meet_name text, swim_date date, end_date date, swimmers text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with ranked as (
    select r.*,
           dense_rank() over (partition by r.course, r.stroke, r.distance, r.gender
                              order by r.time_cs)::integer as place
      from public.relay_results r
     where r.club_id = p_club_id
  )
  select r.id, r.course::text, r.stroke, r.distance, r.leg_distance, r.gender, r.place,
         r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
         coalesce((
           select array_agg(coalesce(trim(s.first_name) || ' ' || trim(s.last_name), l.printed_name)
                            order by l.leg)
             from public.relay_legs l
             left join public.swimmers s on s.id = l.swimmer_id
            where l.relay_id = r.id), '{}')
    from ranked r
   where r.place <= 3
   order by r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.team_relay_category_records(p_club_id uuid)
 RETURNS TABLE(relay_id uuid, category text, course text, stroke text, distance integer, leg_distance integer, gender text, place integer, relay_letter text, time_cs integer, meet_name text, swim_date date, end_date date, swimmers text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  if not (public.is_club_member(p_club_id) or public.is_superadmin()
          or public.is_school_viewer_of_club(p_club_id)) then
    raise exception 'Only members of this club can see its Team Records.' using errcode = '42501';
  end if;

  return query
  with sorted as (
    select r.*, public.relay_age_category(r.age_group) as category
      from public.relay_results r
     where r.club_id = p_club_id
  ),
  ranked as (
    select s.*,
           dense_rank() over (partition by s.category, s.course, s.stroke, s.distance, s.gender
                              order by s.time_cs)::integer as place
      from sorted s
  )
  select r.id, r.category, r.course::text, r.stroke, r.distance, r.leg_distance, r.gender,
         r.place, r.relay_letter, r.time_cs, r.meet_name, r.swim_date, r.end_date,
         coalesce((
           select array_agg(coalesce(trim(s.first_name) || ' ' || trim(s.last_name), l.printed_name)
                            order by l.leg)
             from public.relay_legs l
             left join public.swimmers s on s.id = l.swimmer_id
            where l.relay_id = r.id), '{}')
    from ranked r
   where r.place <= 3
   order by r.category, r.course, r.stroke, r.distance, r.gender, r.place, r.swim_date;
end;
$function$
;

-- ---------- 7. Privacy rules ------------------------------------------
-- Read only. Notes, reasons, dues, contact details, parents, goals,
-- "can't make it" messages and invite codes stay closed to extras.

drop policy if exists "Superadmin sees extra organizations" on public.club_extra_schools;
create policy "Superadmin sees extra organizations" on public.club_extra_schools
  for select to authenticated using (public.is_superadmin());
grant select on public.club_extra_schools to authenticated;

drop policy if exists "Extra organizations view the club" on public.clubs;
create policy "Extra organizations view the club" on public.clubs
  for select to authenticated using (id in (select public.my_view_only_club_ids()));

drop policy if exists "Extra organizations view groups" on public.groups;
create policy "Extra organizations view groups" on public.groups
  for select to authenticated using (club_id in (select public.my_view_only_club_ids()));

drop policy if exists "Extra organizations view swimmers" on public.swimmers;
create policy "Extra organizations view swimmers" on public.swimmers
  for select to authenticated using (club_id in (select public.my_view_only_club_ids()));

drop policy if exists "Extra organizations view times" on public.swim_results;
create policy "Extra organizations view times" on public.swim_results
  for select to authenticated using (club_id in (select public.my_view_only_club_ids()));

drop policy if exists "Extra organizations view the club logo" on public.club_logos;
create policy "Extra organizations view the club logo" on public.club_logos
  for select to authenticated using (club_id in (select public.my_view_only_club_ids()));

-- Members of a club see the name and logo of every organization it is in.
drop policy if exists "Admins and members see their school" on public.schools;
create policy "Admins and members see their school" on public.schools
  for select to authenticated using (
    public.is_school_admin(id) or public.is_superadmin() or public.is_in_school(id)
  );

drop policy if exists "School people see the school logo" on public.school_logos;
create policy "School people see the school logo" on public.school_logos
  for select to authenticated using (
    public.is_school_admin(school_id) or public.is_superadmin() or public.is_in_school(school_id)
  );

-- ---------- 8. Who can call what --------------------------------------

revoke execute on function
  public.school_club_ids(uuid),
  public.club_school_ids(uuid),
  public.is_in_school(uuid),
  public.my_view_only_club_ids(),
  public.is_school_viewer_of_club(uuid),
  public.leave_extra_school(uuid, uuid),
  public.set_main_school(uuid, uuid),
  public.list_club_schools(uuid),
  public.list_school_clubs(uuid)
from public, anon;

-- Internal helpers: only used inside other actions.
revoke execute on function
  public.school_club_ids(uuid),
  public.club_school_ids(uuid)
from authenticated;

grant execute on function
  public.is_in_school(uuid),
  public.my_view_only_club_ids(),
  public.is_school_viewer_of_club(uuid),
  public.leave_extra_school(uuid, uuid),
  public.set_main_school(uuid, uuid),
  public.list_club_schools(uuid),
  public.list_school_clubs(uuid)
to authenticated;

select 'A club can now be in several organizations' as result;
