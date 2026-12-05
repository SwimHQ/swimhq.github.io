-- Checks deleting your own account, unlinking logins and deleting linked
-- logins (migration 67, 2026-12-05).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up: an approved club; Nia has a login and two parents =====
select tests.add_person(n) from unnest(array['dahead','daasst','dakid','dapar','dapar2','daself','dastranger']) n;
select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
select tests.set_v('daclub', public.register_club('Davao Divers'));
insert into public.groups (club_id, name, level) values (tests.v('daclub'), 'DA Squad', 1);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
values (tests.v('daclub'), 'Nia', 'Reyes', '2013-02-02', 'female', (select id from public.groups where name = 'DA Squad')),
       (tests.v('daclub'), 'Ned', 'Reyes', '2015-05-05', 'male', (select id from public.groups where name = 'DA Squad'));
select tests.set_v('nia', (select id from public.swimmers where first_name = 'Nia' and last_name = 'Reyes'));
select tests.set_v('ned', (select id from public.swimmers where first_name = 'Ned' and last_name = 'Reyes'));
reset role;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_club(tests.v('daclub'));
reset role;

select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
create temp table da_codes (name text primary key, code text);
grant all on da_codes to authenticated;
insert into da_codes values
  ('coach', public.create_invite_code(tests.v('daclub'), 'assistant_coach')),
  ('kid',   public.create_invite_code(tests.v('daclub'), 'swimmer', tests.v('nia'))),
  ('par',   public.create_invite_code(tests.v('daclub'), 'parent', tests.v('nia'))),
  ('par2',  public.create_invite_code(tests.v('daclub'), 'parent', tests.v('nia'))),
  ('par2b', public.create_invite_code(tests.v('daclub'), 'parent', tests.v('ned'))),
  ('self',  public.create_invite_code(tests.v('daclub'), 'parent', tests.v('ned')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('daasst')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from da_codes where name = 'coach'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dakid')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from da_codes where name = 'kid'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dapar')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from da_codes where name = 'par'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dapar2')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from da_codes where name = 'par2'));
select public.redeem_invite_code((select code from da_codes where name = 'par2b'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('daself')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from da_codes where name = 'self'));
reset role;

-- Nia has history that belongs to the club.
insert into public.swim_results (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, source)
values (tests.v('daclub'), tests.v('nia'), 'lcm', 'free', 50, 3200, 'DA Meet', '2026-11-01', 'manual');
-- dapar also entered an unofficial time, which keeps a copy of their name.
insert into public.unofficial_times (club_id, swimmer_id, course, stroke, distance, time_cs, meet_name, swim_date, entered_by, entered_by_name)
values (tests.v('daclub'), tests.v('nia'), 'scm', 'free', 50, 3100, 'Fun meet', '2026-10-01', tests.who('dapar'), 'Dapar');

select tests.eq('Nia has her login', (select count(*) from public.swimmers where id = tests.v('nia') and user_id = tests.who('dakid')), 1);
select tests.eq('Nia has two parents', (select count(*) from public.parent_links where swimmer_id = tests.v('nia')), 2);

-- ===== 1. Delete my own account =====
select tests.fails('signed-out visitors can''t delete accounts', 'set role anon; select public.delete_my_account()');
reset role;
select tests.fails('the app can''t call the inner delete',
  format('set role authenticated; select public.delete_login(%L, ''x'')', tests.who('daself')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
select tests.fails('a head coach can''t delete their account', 'select public.delete_my_account()');
reset role;
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.fails('the app owner can''t delete their account here', 'select public.delete_my_account()');
reset role;

select set_config('request.jwt.claim.sub', tests.who('daself')::text, false);
set role authenticated;
select public.delete_my_account();
reset role;
select tests.eq('the login is gone', (select count(*) from auth.users where id = tests.who('daself')), 0);
select tests.eq('the profile is gone', (select count(*) from public.profiles where id = tests.who('daself')), 0);
select tests.eq('the club membership is gone', (select count(*) from public.club_members where user_id = tests.who('daself')), 0);
select tests.eq('the parent link is gone', (select count(*) from public.parent_links where parent_user_id = tests.who('daself')), 0);
select tests.eq('Ned is still in the club', (select count(*) from public.swimmers where id = tests.v('ned')), 1);
select tests.eq('the club log has a note',
  (select count(*) from public.audit_log where club_id = tests.v('daclub') and action = 'account_deleted'), 1);

select set_config('request.jwt.claim.sub', tests.who('daasst')::text, false);
set role authenticated;
select public.delete_my_account();
reset role;
select tests.eq('an assistant coach can delete their account', (select count(*) from auth.users where id = tests.who('daasst')), 0);

-- ===== 2. Unlink a swimmer's login =====
select set_config('request.jwt.claim.sub', tests.who('dapar')::text, false);
set role authenticated;
select tests.fails('a parent can''t unlink the swimmer login',
  format('select public.unlink_swimmer_login(%L)', tests.v('nia')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t unlink it',
  format('select public.unlink_swimmer_login(%L)', tests.v('nia')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
select public.unlink_swimmer_login(tests.v('nia'));
reset role;
select tests.eq('Nia has no login now', (select count(*) from public.swimmers where id = tests.v('nia') and user_id is null), 1);
select tests.eq('the login left the club',
  (select count(*) from public.club_members where club_id = tests.v('daclub') and user_id = tests.who('dakid')), 0);
select tests.eq('the login still exists', (select count(*) from auth.users where id = tests.who('dakid')), 1);
select tests.eq('Nia''s times are kept', (select count(*) from public.swim_results where swimmer_id = tests.v('nia')), 1);

-- ===== 3. Unlink a parent =====
select set_config('request.jwt.claim.sub', tests.who('dastranger')::text, false);
set role authenticated;
select tests.fails('a stranger can''t unlink a parent',
  format('select public.unlink_parent(%L, %L)', tests.v('nia'), tests.who('dapar2')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
select public.unlink_parent(tests.v('nia'), tests.who('dapar2'));
reset role;
select tests.eq('dapar2 is unlinked from Nia',
  (select count(*) from public.parent_links where swimmer_id = tests.v('nia') and parent_user_id = tests.who('dapar2')), 0);
select tests.eq('dapar2 stays a parent because of Ned',
  (select count(*) from public.club_members where club_id = tests.v('daclub') and user_id = tests.who('dapar2') and role = 'parent'), 1);

select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
select public.unlink_parent(tests.v('ned'), tests.who('dapar2'));
reset role;
select tests.eq('with no child left, dapar2 leaves the club',
  (select count(*) from public.club_members where club_id = tests.v('daclub') and user_id = tests.who('dapar2')), 0);

-- ===== 4. Delete a linked login =====
-- dapar is also a member of another club, so the head coach can't delete it.
insert into public.club_members (club_id, user_id, role)
values ((select id from public.clubs where name = 'Laguna Lightning'), tests.who('dapar'), 'parent');

select set_config('request.jwt.claim.sub', tests.who('dapar')::text, false);
set role authenticated;
select tests.fails('a parent can''t delete logins',
  format('select public.delete_linked_login(%L, %L)', tests.v('nia'), tests.who('dapar')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
select tests.fails('the head coach can''t delete a login used in another club',
  format('select public.delete_linked_login(%L, %L)', tests.v('nia'), tests.who('dapar')));
select tests.fails('the head coach can''t delete a login not linked to the swimmer',
  format('select public.delete_linked_login(%L, %L)', tests.v('nia'), tests.who('dastranger')));
select tests.fails('the head coach can''t delete their own login this way',
  format('select public.delete_linked_login(%L, %L)', tests.v('nia'), tests.who('dahead')));
reset role;

-- The app owner can.
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.delete_linked_login(tests.v('nia'), tests.who('dapar'));
reset role;
select tests.eq('dapar''s login is gone', (select count(*) from auth.users where id = tests.who('dapar')), 0);
select tests.eq('their name is gone from the unofficial time',
  (select count(*) from public.unofficial_times where swimmer_id = tests.v('nia') and entered_by_name = 'Deleted account'), 1);
select tests.eq('the unofficial time is kept', (select count(*) from public.unofficial_times where swimmer_id = tests.v('nia')), 1);

-- A login that only belongs to this club: the head coach can delete it.
select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
insert into da_codes values ('kid2', public.create_invite_code(tests.v('daclub'), 'swimmer', tests.v('ned')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dakid')::text, false);
set role authenticated;
select public.redeem_invite_code((select code from da_codes where name = 'kid2'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dahead')::text, false);
set role authenticated;
select public.delete_linked_login(tests.v('ned'), tests.who('dakid'));
reset role;
select tests.eq('the head coach deleted Ned''s login', (select count(*) from auth.users where id = tests.who('dakid')), 0);
select tests.eq('Ned''s record is kept without a login',
  (select count(*) from public.swimmers where id = tests.v('ned') and user_id is null), 1);

\echo 'All delete account tests passed.'
