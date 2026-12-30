-- Checks that only the head coach can change the club's time zone and
-- currency, and that dues reminders follow them.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['bahead', 'baasst', 'baparent']) n;
insert into public.clubs (name, status) values ('Basics Club', 'approved');
select tests.set_v('baclub', (select id from public.clubs where name = 'Basics Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('baclub'), tests.who('bahead'), 'head_coach'),
  (tests.v('baclub'), tests.who('baasst'), 'assistant_coach'),
  (tests.v('baclub'), tests.who('baparent'), 'parent');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, joined_on)
values (tests.v('baclub'), 'Bay', 'Sick', '2012-01-01', 'male', '2026-01-01');
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
select club_id, id, tests.who('baparent') from public.swimmers where club_id = tests.v('baclub');

create function tests.save_basics(p_zone text, p_currency text) returns text language sql as $$
  select format('select public.set_club_basics(%L, %L, %L)', tests.v('baclub'), p_zone, p_currency)
$$;
grant execute on function tests.save_basics(text, text) to authenticated;

select tests.ok('clubs start with Manila and pesos',
  (select timezone = 'Asia/Manila' and currency = 'PHP' from public.clubs where id = tests.v('baclub')));
select set_config('request.jwt.claim.sub', tests.who('baparent')::text, false);
set role authenticated;
select tests.fails('a parent can''t change them', tests.save_basics('Asia/Tokyo', 'JPY'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('baasst')::text, false);
set role authenticated;
select tests.fails('nor can an assistant coach', tests.save_basics('Asia/Tokyo', 'JPY'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('bahead')::text, false);
set role authenticated;
select tests.fails('the currency can''t be written directly', format(
  'update public.clubs set currency = ''USD'' where id = %L', tests.v('baclub')));
select tests.fails('no made-up time zone', tests.save_basics('Asia/Atlantis', 'JPY'));
select tests.fails('...nor directly', format(
  'update public.clubs set timezone = ''Asia/Atlantis'' where id = %L', tests.v('baclub')));
select tests.fails('no made-up currency', tests.save_basics('Asia/Tokyo', 'XXX'));
select public.set_club_basics(tests.v('baclub'), 'Asia/Ho_Chi_Minh', 'VND');
-- More than the old limit of a million.
select public.save_dues_settings(tests.v('baclub'), 1500000, 5, 3, 3, false, true);
reset role;

select tests.ok('today is the club''s own day',
  public.club_today(tests.v('baclub')) = (now() at time zone 'Asia/Ho_Chi_Minh')::date);
update public.dues_settings set start_month = '2031-01-01' where club_id = tests.v('baclub');
select public.send_dues_reminders('2031-01-02');
select tests.ok('the reminder is in the club''s currency',
  (select body like '₫1,500,000 for Bay, due%' from public.notifications
    where user_id = tests.who('baparent') and kind = 'dues'));

-- By itself it only looks at clubs where it is 9 AM now.
delete from public.dues_reminders_sent;
delete from public.notifications where user_id = tests.who('baparent');
update public.dues_settings set due_day = extract(day from public.club_today(club_id)),
       start_month = date_trunc('month', public.club_today(club_id)), remind_days = '{0}'
 where club_id = tests.v('baclub');
create function tests.zone_where_it_is(p_hour integer) returns text language sql as $$
  select name from pg_timezone_names
   where name like 'Etc/GMT%' and extract(hour from now() at time zone name) = p_hour limit 1
$$;
update public.clubs set timezone = tests.zone_where_it_is(11) where id = tests.v('baclub');
select public.send_dues_reminders();
select tests.eq('nothing at 11 AM', (select count(*) from public.notifications
  where user_id = tests.who('baparent') and kind = 'dues'), 0);
update public.clubs set timezone = tests.zone_where_it_is(9) where id = tests.v('baclub');
update public.dues_settings set due_day = extract(day from public.club_today(club_id)),
       start_month = date_trunc('month', public.club_today(club_id)) where club_id = tests.v('baclub');
select public.send_dues_reminders();
select tests.eq('at 9 AM it goes out', (select count(*) from public.notifications
  where user_id = tests.who('baparent') and kind = 'dues'), 1);
\echo 'All club basics tests passed.'
