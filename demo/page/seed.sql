-- The made-up club people see in the demo. Every name here is invented.
--
-- This runs in the visitor's browser when the demo opens, never on the real
-- database. Dates are counted from "today", so the club always looks busy.
-- demo.policy and demo.terms are set just before this runs (see worker.js).

begin;
set local session_replication_role = replica; -- history only: no alerts for it
select setseed(0.42);

-- An id that is always the same for the same word.
create function pg_temp.u(k text) returns uuid language sql immutable as $$ select md5('demo ' || k)::uuid $$;
create temp table d on commit drop as select (now() at time zone 'Asia/Manila')::date as today;
grant select on d to public;

insert into clubs (id, name, country, timezone, status, created_by, approved_at, team_names)
values (pg_temp.u('club'), 'Bluefin Swim Club', 'Philippines', 'Asia/Manila', 'approved', pg_temp.u('coach1'), now(), '{Bluefin Swim Club,BLUE}');

insert into groups (id, club_id, name, level, colour, description)
select pg_temp.u('g' || l), pg_temp.u('club'), n, l, c, t from (values
  (5, 'Seniors',   'red',    'Racing at national level'),
  (4, 'Juniors 2', 'orange', 'Racing every month'),
  (3, 'Juniors 1', 'yellow', 'First real race training'),
  (2, 'Devs 1',    'green',  'Learning all four strokes'),
  (1, 'Devs 2',    'blue',   'Water confidence and freestyle')) v(l, n, c, t);

-- ---------- Swimmers: 50, ten in each group ----------
create temp table sw on commit drop as
select n, pg_temp.u('sw' || n) as id, f as first_name, l as last_name, g as gender,
  1 + (n - 1) / 10 as lvl,
  -- how fast they are for their age (lower is faster) and how often they train
  0.97 + random() * 0.16 as speed, 0.80 + random() * 0.19 as shows_up
from (select (row_number() over ())::int as n, f, l, g from (values
  -- Devs 2
  ('Pip','Marlow','male'),('Shelly','Dizon','female'),('Gil','Navarro','male'),('Minnow','Reyes','female'),('Otto','Salazar','male'),
  ('Pearl','Bautista','female'),('Sandy','Cruz','female'),('Wade','Ramos','male'),('Lagoona','Santos','female'),('Tad','Villar','male'),
  -- Devs 1
  ('Bay','Mendoza','female'),('Cove','Castillo','male'),('Misty','Aguilar','female'),('Puddle','Torres','male'),('Coraline','Lopez','female'),
  ('Dune','Flores','male'),('Nixie','Garcia','female'),('Brooks','Rivera','male'),('Tide','Lim','male'),('Oceana','Tan','female'),
  -- Juniors 1
  ('Finn','Aquino','male'),('Isla','Ramos','female'),('Rio','Domingo','male'),('Marina','Velasco','female'),('Kai','Fernandez','male'),
  ('Delta','Soriano','female'),('Caspian','Ong','male'),('Skye','Mercado','female'),('Marlin','Pascual','male'),('Lorelei','Chua','female'),
  -- Juniors 2
  ('Reef','Mendoza','male'),('Naia','Santiago','female'),('Dylan','Wavers','male'),('Ariel','Del Mar','female'),('Triton','Uy','male'),
  ('Wren','Lagos','female'),('Fisher','Sy','male'),('Maris','Evangelista','female'),('Beck','Ocampo','male'),('Sirena','Dela Rosa','female'),
  -- Seniors
  ('Coral','Aquino','female'),('River','Santos','male'),('Nerissa','Gomez','female'),('Lake','Gutierrez','male'),('Undine','Perez','female'),
  ('Murphy','Tan','male'),('Doris','Lazaro','female'),('Ford','Hidalgo','male'),('Meredith','Rios','female'),('Dorado','Cortez','male')
) names(f, l, g)) x;
update sw set speed = 0.985, shows_up = 0.95 where n in (21, 41); -- Finn and Coral Aquino

insert into swimmers (id, club_id, first_name, last_name, birth_date, gender, current_group_id, joined_on, nickname)
select id, pg_temp.u('club'), first_name, last_name,
  -- ages 7-8, 9-10, 11-12, 13-14 and 15-17; birthdays spread over the year
  ((select today from d) - make_interval(years => 5 + lvl * 2 + n % 2, days => (n * 53) % 360 + 3))::date,
  gender::swimmer_gender, pg_temp.u('g' || lvl), (select today from d) - 500,
  case n when 42 then 'Riv' when 31 then 'Reefy' end
from sw;

-- ---------- Logins: the three people to try, and some others ----------
create temp table ppl on commit drop as
select pg_temp.u(k) as id, k, nm, role from (values
  ('coach1', 'Marina Delgado', 'coach'), ('coach2', 'Ben Tidewell', 'coach'), ('coach3', 'Ana Rivera', 'coach'), ('coach4', 'Leo Waters', 'coach'),
  ('parent', 'Sam Aquino', 'parent')) v(k, nm, role)
union all select pg_temp.u('user' || n), 'user' || n, first_name || ' ' || last_name, 'swimmer' from sw where n > 20
union all select pg_temp.u('parent' || n), 'parent' || n, (array['Alex','Jo','Chris','Dani','Robin','Pat'])[1 + n % 6] || ' ' || last_name, 'parent' from sw where n not in (21, 41);

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at, last_sign_in_at, created_at)
select id, k || '@demo.example', jsonb_build_object('full_name', nm, 'account_type', role,
    'privacy_version', current_setting('demo.policy'), 'terms_version', current_setting('demo.terms'),
    -- never asks to turn on phone notifications
    'push_prompt_snoozed_until', '2999-01-01T00:00:00Z'),
  now() - interval '400 days', now(), now() - interval '400 days' from ppl;
insert into profiles (id, full_name, email, phone, birth_date, nickname, email_verified_at)
select id, nm, k || '@demo.example', case when k in ('coach1', 'parent') then '0900 000 0000' end,
  case k when 'coach2' then (select today from d) + 9 - interval '34 years' end::date,
  case k when 'coach2' then 'Coach Ben' end, now() - interval '400 days' from ppl;
insert into club_members (club_id, user_id, role, can_create_groups, can_move_swimmers)
select pg_temp.u('club'), id, case when k = 'coach1' then 'head_coach' when role = 'coach' then 'assistant_coach' else role end::club_role,
  k in ('coach2', 'coach3'), k in ('coach2', 'coach3') from ppl;
update swimmers s set user_id = pg_temp.u('user' || sw.n) from sw where sw.id = s.id and sw.n > 20;
insert into parent_links (club_id, swimmer_id, parent_user_id)
select pg_temp.u('club'), id, pg_temp.u(case when n in (21, 41) then 'parent' else 'parent' || n end) from sw;
insert into parent_consents (parent_user_id, swimmer_id, policy_version)
select parent_user_id, swimmer_id, current_setting('demo.policy') from parent_links;
insert into group_coaches (group_id, club_id, user_id)
select pg_temp.u('g' || g), pg_temp.u('club'), pg_temp.u(c) from (values
  (5, 'coach1'), (4, 'coach1'), (4, 'coach2'), (3, 'coach2'), (2, 'coach3'), (1, 'coach4')) v(g, c);
insert into group_moves (club_id, swimmer_id, from_group_id, to_group_id, direction, effective_date, status, moved_by, reason, recorded_at)
select pg_temp.u('club'), id, null::uuid, pg_temp.u('g' || greatest(lvl - 1, 1)), 'joined'::move_direction, today - 500, 'done'::move_status, pg_temp.u('coach1'), null, now() - interval '500 days' from sw, d
union all
select pg_temp.u('club'), id, pg_temp.u('g' || lvl - 1), pg_temp.u('g' || lvl), 'up', today - 380, 'done', pg_temp.u('coach1'), 'Ready for the next step', now() - interval '380 days' from sw, d where lvl > 1;

-- ---------- Training: every group, and attendance up to yesterday ----------
insert into weekly_sessions (id, club_id, group_id, weekday, start_time, end_time, label, venue, starts_on, created_by, created_at)
select pg_temp.u('ws' || g || '-' || w), pg_temp.u('club'), pg_temp.u('g' || g), w, st::time, en::time,
  case w when 7 then 'Long swim' when 6 then 'Race practice' else 'Training' end, 'Main pool', today - 330, pg_temp.u('coach1'), now() - interval '330 days'
from d, (values (5, '{1,2,3,4,5,6,7}'::int[], '17:30', '19:30'), (4, '{1,2,3,4,5,6,7}', '17:30', '19:00'),
  (3, '{1,2,3,4,5,6}', '16:00', '17:30'), (2, '{1,2,4,6}', '16:00', '17:00'), (1, '{1,3,5,6}', '15:00', '16:00')) v(g, ws, st, en), unnest(ws) w;
insert into sessions (id, club_id, group_id, session_date, start_time, end_time, label, venue, weekly_session_id, created_by)
select pg_temp.u('s' || w.id || x), w.club_id, w.group_id, x::date, w.start_time, w.end_time, w.label, w.venue, w.id, w.created_by
from weekly_sessions w, d, generate_series(d.today - 330, d.today + 60, interval '1 day') x where extract(isodow from x) = w.weekday;

create temp table marks on commit drop as
select s.id as session_id, s.session_date, sw.id as swimmer_id, sw.n, sw.shows_up, random() as r, random() as r2
from sessions s join swimmers w on w.current_group_id = s.group_id join sw on sw.id = w.id, d where s.session_date < d.today;
insert into attendance (club_id, session_id, swimmer_id, status, excuse_reason, marked_by, marked_at)
select pg_temp.u('club'), session_id, swimmer_id,
  (case when r < shows_up - 0.06 then 'present' when r < shows_up - 0.02 then 'late' when r < shows_up then 'early_up'
        when r2 < 0.35 then 'excused' else 'absent' end)::attendance_status,
  (case when r >= shows_up and r2 < 0.35 then case when r2 < 0.15 then 'school' when r2 < 0.27 then 'medical' else 'family' end end)::excuse_reason,
  pg_temp.u('coach2'), session_date + time '20:00' from marks;
-- Finn, Coral and River are on a training streak.
update attendance a set status = 'present', excuse_reason = null from marks m, d
where m.session_id = a.session_id and m.swimmer_id = a.swimmer_id and m.n in (21, 41, 42) and m.session_date > d.today - 12;
update attendance a set note = 'Great turns today. Keep the last 10 metres strong!', note_for_parents = true
from (select distinct on (m.swimmer_id) m.* from marks m where n in (21, 41) order by m.swimmer_id, session_date desc) m
where m.session_id = a.session_id and m.swimmer_id = a.swimmer_id;
insert into absence_notices (session_id, swimmer_id, club_id, reason, created_by, note)
select distinct on (sw.id) s.id, sw.id, s.club_id, case sw.n when 22 then 'school' else 'medical' end::excuse_reason, pg_temp.u('parent' || sw.n),
  case sw.n when 22 then 'Science fair' else 'Sore shoulder' end
from sessions s join swimmers w on w.current_group_id = s.group_id join sw on sw.id = w.id and sw.n in (22, 44), d
where s.session_date >= d.today order by sw.id, s.session_date;

-- ---------- Meets: ten this past year, and two to come ----------
create temp table meets on commit drop as
-- Weekends: the newest meet is the last one that is over.
select m, pg_temp.u('ev' || m) as id, t as title, today - extract(isodow from today)::int - 1 + weeks * 7 as day, c as course, v as venue from d, (values
  (1, 'Spring Splash', -43, 'scm', 'Lagoon Pool'), (2, 'Bay Open', -38, 'lcm', 'City Aquatic Center'), (3, 'Island Sprints', -33, 'scm', 'Island Pool'),
  (4, 'Reef Invitational', -28, 'lcm', 'City Aquatic Center'), (5, 'Monsoon Cup', -23, 'scm', 'Lagoon Pool'), (6, 'Harbor Cup', -18, 'lcm', 'Harbor Pool'),
  (7, 'Coral Coast Classic', -13, 'lcm', 'City Aquatic Center'), (8, 'Lagoon Sprints', -8, 'scm', 'Lagoon Pool'), (9, 'Pearl Cup', -4, 'lcm', 'Harbor Pool'),
  (10, 'Bluefin Open', 0, 'lcm', 'City Aquatic Center'), (11, 'Seahorse Invitational', 2, 'lcm', 'Harbor Pool'), (12, 'National Age Groups', 6, 'lcm', 'City Aquatic Center')) v(m, t, weeks, c, v);
insert into events (id, club_id, title, kind, start_date, end_date, start_time, end_time, venue, course, whole_club, created_by, notes, meet_finished_at)
select id, pg_temp.u('club'), title, 'meet'::event_kind, day, day + 1, '07:00'::time, '17:00'::time, venue, course::pool_course, true, pg_temp.u('coach1'),
  case when m > 10 then 'Warm-up starts at 6:00. Bring your team cap.' end, case when m <= 10 then day + time '18:00' + interval '1 day' end from meets
union all
select pg_temp.u('evparty'), pg_temp.u('club'), 'Team family day', 'social', today + 18, today + 18, '10:00', '15:00', 'Beachside Park', null, true, pg_temp.u('coach1'), 'Bring a dish to share!', null from d;
insert into event_swimmers (event_id, club_id, swimmer_id, added_by)
select m.id, pg_temp.u('club'), sw.id, pg_temp.u('coach1') from meets m, sw where sw.lvl >= case m.m when 12 then 4 else 2 end;

-- Every swimmer swims a few events at each meet and slowly gets faster.
create temp table swims on commit drop as
select m.m, m.title, m.day, m.course, sw.id as swimmer_id, sw.gender, sw.lvl, e.stroke, e.distance,
  extract(year from m.day)::int - extract(year from w.birth_date)::int as age,
  (e.base * case when m.course = 'scm' then 0.98 else 1 end * case sw.gender when 'female' then 1.09 else 1 end
    * (1 + 0.075 * greatest(0, 17 - (m.day - w.birth_date) / 365.25) ^ 1.12) * sw.speed
    * (1.05 - 0.005 * m.m) * (0.985 + random() * 0.045))::int as time_cs
from meets m cross join sw join swimmers w on w.id = sw.id
cross join lateral (select * from (values
    ('free', 50, 2560, 1), ('free', 100, 5620, 2), ('back', 50, 3000, 1), ('breast', 50, 3300, 1), ('fly', 50, 2780, 2), ('free', 200, 12400, 3), ('im', 200, 13900, 3),
    ('back', 100, 6400, 4), ('breast', 100, 7250, 4), ('fly', 100, 6200, 4), ('free', 400, 26300, 4), ('back', 200, 13900, 5), ('free', 800, 54500, 5)) ev(stroke, distance, base, from_lvl)
  where sw.lvl >= from_lvl
  -- 50 free every time, the others in turn
  order by not (stroke = 'free' and distance = 50), md5(m.m % 3 || stroke || distance || sw.n) limit 1 + least(sw.lvl, 4)) e
where m.m <= 10 and (sw.lvl > 1 or m.m >= 6);

-- Training on a meet weekend counts as Competition.
update attendance a set status = 'competition', excuse_reason = null, event_id = m.id
from sessions s, meets m where s.id = a.session_id and s.session_date between m.day and m.day + 1
  and exists (select 1 from swims w where w.m = m.m and w.swimmer_id = a.swimmer_id);

insert into result_imports (id, club_id, meet_name, swim_date, end_date, file_name, added_count, relay_count, imported_by, created_at)
select pg_temp.u('imp' || m), pg_temp.u('club'), title, day, day + 1, replace(title, ' ', '-') || '-results.pdf', (select count(*) from swims s where s.m = meets.m), 8,
  pg_temp.u('coach1'), day + interval '1 day 20 hours' from meets where m <= 10;
insert into swim_results (id, club_id, swimmer_id, course, stroke, distance, time_cs, seed_cs, meet_name, swim_date, end_date, event_id, source, import_id, entered_by, created_at, place, event_group)
select pg_temp.u('r' || m || swimmer_id || stroke || distance), pg_temp.u('club'), swimmer_id, course::pool_course, stroke::swim_stroke, distance, time_cs,
  -- the entry time: their best before this meet, or a guess for a first swim
  coalesce(min(time_cs) over (partition by swimmer_id, course, stroke, distance order by m rows between unbounded preceding and 1 preceding), (time_cs * (1.0 + random() * 0.03))::int),
  title, day, day + 1, pg_temp.u('ev' || m), 'import', pg_temp.u('imp' || m), pg_temp.u('coach1'), day + interval '1 day 20 hours',
  (row_number() over (partition by m, gender, stroke, distance, least(greatest((age - 1) / 2, 4), 8) order by time_cs))::int,
  case gender when 'male' then 'Boys ' else 'Girls ' end || case when age <= 8 then '8 & Under' when age >= 17 then '17 & Over' else (age - 1) / 2 * 2 + 1 || '-' || (age - 1) / 2 * 2 + 2 end
from swims;

insert into relay_results (id, club_id, course, stroke, distance, leg_distance, gender, age_group, relay_letter, time_cs, meet_name, swim_date, end_date, event_id, source, import_id, created_at)
select pg_temp.u('rel' || m || st || g || lv), pg_temp.u('club'), course::pool_course, st, 200, 50, g, ag, 'A',
  (case st when 'free' then 10900 else 12200 end * case g when 'female' then 1.08 else 1 end * f * (1.03 - 0.004 * m))::int,
  title, day, day + 1, id, 'import', pg_temp.u('imp' || m), day + interval '1 day 20 hours'
from meets, unnest('{free,medley}'::text[]) st, unnest('{male,female}'::text[]) g, (values (5, '13 & Over', 1.0), (3, '12 & Under', 1.33)) a(lv, ag, f) where m <= 10;
insert into relay_legs (relay_id, leg, swimmer_id, printed_name, age)
select r.id, x.leg, x.id, x.last_name || ', ' || x.first_name, extract(year from r.swim_date)::int - extract(year from x.birth_date)::int
from relay_results r cross join lateral (select w.*, row_number() over (order by w.id) as leg from swimmers w
  where w.gender::text = r.gender and w.current_group_id = pg_temp.u(case when r.age_group like '13%' then 'g5' else 'g3' end) order by w.id limit 4) x;

-- Heats and lanes for the next meet, as if its program had been uploaded.
insert into event_files (id, event_id, club_id, kind, file_name, path, session, uploaded_by)
select pg_temp.u('prog'), pg_temp.u('ev11'), pg_temp.u('club'), 'program', 'Seahorse-Invitational-program.pdf', 'demo/program.pdf', 'Saturday AM', pg_temp.u('coach1');
insert into event_program_swims (file_id, event_id, club_id, swimmer_id, sort, session, event_number, age_group, race, heat, lane, seed)
select pg_temp.u('prog'), pg_temp.u('ev11'), pg_temp.u('club'), b.swimmer_id, row_number() over (order by b.distance, b.stroke, b.swimmer_id), 'Saturday AM',
  (10 + dense_rank() over (order by b.distance, b.stroke, b.gender))::text, case b.gender when 'male' then 'Boys' else 'Girls' end || ' Open',
  b.distance || ' ' || case b.stroke when 'free' then 'Free' when 'back' then 'Back' when 'breast' then 'Breast' when 'fly' then 'Fly' else 'IM' end,
  1 + (row_number() over (partition by b.distance, b.stroke, b.gender order by b.best desc) - 1) / 8, 1 + (row_number() over (partition by b.distance, b.stroke, b.gender order by b.best desc) - 1) % 8,
  case when b.best >= 6000 then b.best / 6000 || ':' else '' end || lpad((b.best % 6000 / 100)::text, case when b.best >= 6000 then 2 else 1 end, '0') || '.' || lpad((b.best % 100)::text, 2, '0')
from (select swimmer_id, gender, stroke, distance, min(time_cs) as best, row_number() over (partition by swimmer_id order by distance, stroke) as k
  from swims where course = 'lcm' and lvl >= 2 group by 1, 2, 3, 4) b where k <= 3;

-- ---------- Goals, standards, high fives, the Saturday race ----------
insert into swim_goals (swimmer_id, club_id, course, stroke, distance, target_cs, start_cs, set_by, set_at)
select sw.id, pg_temp.u('club'), 'lcm', b.stroke::swim_stroke, b.distance, (b.best * 0.975)::int, b.worst, pg_temp.u('user' || sw.n), now() - interval '90 days'
from sw join lateral (select stroke, distance, min(time_cs) as best, max(time_cs) as worst from swims where swimmer_id = sw.id and course = 'lcm' and distance <= 100
  group by 1, 2 order by distance, stroke desc limit 2) b on true where sw.n > 20;
insert into time_standards (id, club_id, name, course, levels, created_by)
select pg_temp.u('ts' || c), pg_temp.u('club'), 'Demo standards ' || upper(c), c::pool_course, '{Bronze,Silver,Gold}', pg_temp.u('coach1') from unnest('{lcm,scm}'::text[]) c;
insert into time_standard_cuts (standard_id, gender, age_min, age_max, stroke, distance, level, time_cs)
select t.id, g::swimmer_gender, a, case when a < 17 then a + 1 else 99 end, v.s::swim_stroke, v.d, l.n,
  (v.b * case g when 'female' then 1.09 else 1 end * (1 + 0.075 * greatest(0, 16.5 - a) ^ 1.12) * l.f)::int
from time_standards t, unnest('{male,female}'::text[]) g, generate_series(7, 17, 2) a,
  (values ('free', 50, 2560), ('free', 100, 5620), ('back', 50, 3000), ('breast', 50, 3300), ('fly', 50, 2780), ('free', 200, 12400), ('im', 200, 13900), ('back', 100, 6400), ('breast', 100, 7250), ('fly', 100, 6200)) v(s, d, b),
  (values ('Bronze', 1.12), ('Silver', 1.05), ('Gold', 0.98)) l(n, f);
insert into high_fives (result_id, from_swimmer_id, kind, created_at)
select r.id, f.id, case when random() < 0.6 then 'clap' else 'fire' end, now() - random() * interval '1 day'
from swim_results r, sw f where r.event_id = pg_temp.u('ev10') and f.n > 20 and f.id <> r.swimmer_id and random() < 0.05;
insert into playday_teams (id, club_id, goal, always_fun)
select pg_temp.u('team' || t), pg_temp.u('club'), g, f from (values (1, 80, false), (2, 80, false), (3, 80, true)) v(t, g, f);
insert into playday_team_groups (group_id, team_id, club_id)
select pg_temp.u('g' || g), pg_temp.u('team' || t), pg_temp.u('club') from (values (5, 1), (4, 1), (3, 2), (2, 3), (1, 3)) v(g, t);

-- ---------- Training plan: 8 weeks, this is the third ----------
create temp table plan on commit drop as
select g.l as lvl, x::date as day, extract(isodow from x)::int as dow,
  (x::date - (date_trunc('week', d.today)::date - 14)) / 7 + 1 as week
from d, generate_series(1, 5) g(l),
  generate_series(date_trunc('week', d.today) - interval '14 days', date_trunc('week', d.today) + interval '40 days', interval '1 day') x
where extract(isodow from x) < 7;
insert into training_plan_days (group_id, club_id, day, focus, metres_from, metres_to, optional, goal, easy_week)
select pg_temp.u('g' || p.lvl), pg_temp.u('club'), p.day, v.focus, m.metres, m.metres + case when p.lvl = 1 then 300 else 0 end, p.dow = 6, v.goal, p.week = 4
from plan p
join (values
  (1, 'Technique', 1.0, 'Same number of strokes on every length, with long glides off the wall.'),
  (2, 'Aerobic',   1.2, 'Even pace from the first length to the last.'),
  (3, 'Speed',     0.9, 'Full speed for 15 metres, then easy. Rest until it feels fresh again.'),
  (4, 'Threshold', 1.1, 'Hold the same time on every repeat, hard but in control.'),
  (5, 'Race pace', 0.9, 'Swim the speed of your goal time, with race turns.'),
  (6, 'Easy',      0.6, 'Loosen up, then relays and games.')) v(dow, focus, share, goal) using (dow)
cross join lateral (select (round((array[900, 1400, 2400, 3200, 4000])[p.lvl] * v.share * case when p.week = 4 then 0.7 else 1 end / 100) * 100)::int as metres) m;
insert into training_plan_weeks (club_id, monday, note)
select pg_temp.u('club'), date_trunc('week', d.today)::date + 7, 'Easy week' from d
union all select pg_temp.u('club'), date_trunc('week', d.today)::date + 35, 'Test week: 200 free on Friday' from d;
-- As planned on most days, a little less now and then.
insert into training_swum (group_id, club_id, day, metres_from, metres_to, note, saved_by)
select p.group_id, p.club_id, p.day, p.metres_from - less.m, p.metres_to - less.m,
  case when less.m > 0 then 'Started late, so we skipped the last set.' end, pg_temp.u('coach1')
from training_plan_days p, d, lateral (select case when extract(day from p.day)::int % 6 = 0 then 200 else 0 end as m) less
where p.club_id = pg_temp.u('club') and p.day < d.today and not p.optional;

-- ---------- Monthly dues ----------
insert into dues_settings (club_id, monthly_fee, due_day, start_month, enabled, updated_by)
select pg_temp.u('club'), 3000, 28, (date_trunc('month', today) - interval '4 months')::date, true, pg_temp.u('coach1') from d;
insert into dues_payments (swimmer_id, club_id, month, marked_by, marked_at)
select sw.id, pg_temp.u('club'), (date_trunc('month', today) - make_interval(months => k))::date, pg_temp.u('coach1'), now() - make_interval(months => k)
from sw, d, generate_series(0, 4) k where k > 0 or sw.n % 4 <> 0;

-- ---------- The pre-swim warm-up ----------
insert into club_warm_ups (club_id, content) values (pg_temp.u('club'), '{
  "title": "Bluefin wake-up", "short_minutes": 4, "safety": "Stop if anything hurts, and tell a coach.",
  "parts": [
    {"title": "Get warm", "minutes": 3, "moves": [
      {"name": "Easy jog on the spot", "amount": "1 min", "short": true},
      {"name": "Star jumps", "amount": "20", "short": false}]},
    {"title": "Get loose", "minutes": 5, "moves": [
      {"name": "Big arm circles", "amount": "10 each way", "short": true},
      {"name": "Hip circles", "amount": "10 each way", "short": false},
      {"name": "Reach tall, then touch your toes", "amount": "6", "short": true}]}],
  "notes": [{"when": "Before every race", "do": "Short version, 15 minutes before"}]}');

-- ---------- The bell ----------
insert into notifications (user_id, club_id, kind, swimmer_id, event_id, title, body, group_key, created_at, push_sent_at)
select pg_temp.u(p), pg_temp.u('club'), k, pg_temp.u(s), pg_temp.u(e), t, b, 'demo' || p || t, now() - ago, now() from (values
  ('coach1', 'attendance_reminder', null, null, 'Attendance reminder', 'Remember to take attendance for today''s training.', interval '2 hours'),
  ('coach1', 'event', null, 'ev11', 'New event', 'Seahorse Invitational was added to the calendar.', interval '2 days'),
  ('parent', 'results', 'sw21', 'ev10', 'New results for Finn', 'Bluefin Open: Finn''s new times are in.', interval '1 day'),
  ('parent', 'results', 'sw41', 'ev10', 'New results for Coral', 'Bluefin Open: Coral''s new times are in.', interval '1 day'),
  ('parent', 'event', null, 'evparty', 'New event', 'Team family day was added to the calendar.', interval '3 days'),
  ('user41', 'high_five', 'sw41', null, 'High five!', 'River and 2 others cheered your 50 Free.', interval '5 hours'),
  ('user41', 'results', 'sw41', 'ev10', 'New results', 'Bluefin Open: your new times are in.', interval '1 day')) v(p, k, s, e, t, b, ago);
insert into shared_meet_reports (club_id, meet_name, first_day, last_day, shared_by, shared_at)
select pg_temp.u('club'), title, day, day + 1, pg_temp.u('coach1'), now() - interval '1 day' from meets where m = 10;

commit;
analyze;
