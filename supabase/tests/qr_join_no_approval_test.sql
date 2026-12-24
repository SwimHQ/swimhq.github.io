-- Checks the 2026-12-20 change: QR code / join link sign-ups are linked
-- right away when the birthday is right, the last names match AND the
-- email is confirmed (2026-12-24). Otherwise a coach still approves, and
-- always for a swimmer who isn't on the list. Runs after club_join_links_test.sql.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['qrhead','qrmom','qrother','qrteen','qrnew','qrcoach']) n;
update public.profiles set full_name = 'Maria Santos Dela Cruz' where id = tests.who('qrmom');
update public.profiles set full_name = 'Rosa Reyes' where id = tests.who('qrother');
update public.profiles set full_name = 'Paolo Dela-Cruz' where id = tests.who('qrteen');
update public.profiles set full_name = 'Ana Peñaflor' where id = tests.who('qrnew');

select set_config('request.jwt.claim.sub', tests.who('qrhead')::text, false);
set role authenticated;
select tests.set_v('qrclub', public.register_club('Quezon Rays'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_club(tests.v('qrclub'));
reset role;
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('qrclub'), 'Juan', 'Dela Cruz', '2016-03-04', 'male'),
       (tests.v('qrclub'), 'Pia', 'Dela Cruz', '2008-07-08', 'female');
select tests.set_v('juan', (select id from public.swimmers where first_name = 'Juan' and club_id = tests.v('qrclub')));
-- These people have confirmed their email.
update public.profiles set email_verified_at = now()
 where id in (select tests.who(n) from unnest(array['qrmom','qrother','qrteen','qrnew']) n);
select tests.set_v('pia', (select id from public.swimmers where first_name = 'Pia' and club_id = tests.v('qrclub')));
create temp table qr_links (name text primary key, token text);
grant all on qr_links to authenticated, anon;
select set_config('request.jwt.claim.sub', tests.who('qrhead')::text, false);
set role authenticated;
insert into qr_links values ('family', public.make_join_link(tests.v('qrclub'), true, true, false, null, 'Families'));
insert into qr_links values ('staff', public.make_join_link(tests.v('qrclub'), false, false, true, null, 'Staff'));
reset role;

-- ===== 1. Matching last name + right birthday: linked at once =====
select set_config('request.jwt.claim.sub', tests.who('qrmom')::text, false);
set role authenticated;
select tests.eq('a wrong birthday is still refused',
  (select count(*) from (select public.request_link_with_join(
     (select token from qr_links where name = 'family'), tests.v('juan'), '2016-03-05', 'parent')
     ->> 'status' as s) x where s = 'wrong_birthday'), 1);
select tests.eq('mum with the same last name is linked right away',
  (select count(*) from (select public.request_link_with_join(
     (select token from qr_links where name = 'family'), tests.v('juan'), '2016-03-04', 'parent')
     ->> 'status' as s) x where s = 'linked'), 1);
reset role;
select tests.eq('the parent link exists with no coach',
  (select count(*) from public.parent_links where swimmer_id = tests.v('juan') and parent_user_id = tests.who('qrmom')), 1);
select tests.eq('nothing waits on the approval list',
  (select count(*) from public.link_requests where user_id = tests.who('qrmom') and status = 'pending'), 0);
select tests.eq('the coaches are told',
  (select count(*) from public.notifications where user_id = tests.who('qrhead') and kind = 'link_answer'), 1);
select set_config('request.jwt.claim.sub', tests.who('qrmom')::text, false);
set role authenticated;
select tests.eq('the parent now sees the child',
  (select count(*) from public.swimmers where id = tests.v('juan')), 1);
select tests.fails('linking twice is refused',
  format('select public.request_link_with_join(%L, %L, %L, %L)',
         (select token from qr_links where name = 'family'), tests.v('juan'), '2016-03-04', 'parent'));
reset role;

-- ===== 2. Different last name: goes to the approval list =====
select set_config('request.jwt.claim.sub', tests.who('qrother')::text, false);
set role authenticated;
select tests.eq('a different last name waits for a coach',
  (select count(*) from (select public.request_link_with_join(
     (select token from qr_links where name = 'family'), tests.v('juan'), '2016-03-04', 'parent')
     ->> 'status' as s) x where s = 'sent'), 1);
select tests.eq('and is not linked yet',
  (select count(*) from public.swimmers where id = tests.v('juan')), 0);
select tests.eq('a new swimmer with a different last name waits too',
  (select count(*) from (select public.request_new_swimmer(
     (select token from qr_links where name = 'family'), 'Leo', 'Tan', '2014-01-02', 'male', 'parent')
     ->> 'status' as s) x where s = 'sent'), 1);
reset role;
select tests.eq('no swimmer Leo Tan was added',
  (select count(*) from public.swimmers where first_name = 'Leo' and last_name = 'Tan'), 0);

-- ===== 3. A swimmer claims their own profile ("Dela-Cruz" = "Dela Cruz") =====
select set_config('request.jwt.claim.sub', tests.who('qrteen')::text, false);
set role authenticated;
select tests.eq('a teen swimmer with the same last name gets their login at once',
  (select count(*) from (select public.request_link_with_join(
     (select token from qr_links where name = 'family'), tests.v('pia'), '2008-07-08', 'swimmer')
     ->> 'status' as s) x where s = 'linked'), 1);
reset role;
select tests.eq('the swimmer login is set',
  (select count(*) from public.swimmers where id = tests.v('pia') and user_id = tests.who('qrteen')), 1);

-- ===== 4. Not on the list: always waits for a coach =====
select set_config('request.jwt.claim.sub', tests.who('qrnew')::text, false);
set role authenticated;
select tests.eq('a new swimmer waits for a coach, even with the same last name',
  (select count(*) from (select public.request_new_swimmer(
     (select token from qr_links where name = 'family'), 'Bea', 'Penaflor', '2015-09-10', 'female', 'parent')
     ->> 'status' as s) x where s = 'sent'), 1);
select tests.eq('a made-up swimmer login waits too',
  (select count(*) from (select public.request_new_swimmer(
     (select token from qr_links where name = 'family'), 'Ana', 'Penaflor', '2009-09-10', 'female', 'swimmer')
     ->> 'status' as s) x where s = 'sent'), 1);
select tests.eq('and sees no swimmers', (select count(*) from public.swimmers), 0);
select tests.eq('and no coaches'' details',
  (select count(*) from public.profiles where id = tests.who('qrhead')), 0);
reset role;
select tests.eq('nobody was added to the club',
  (select count(*) from public.swimmers where club_id = tests.v('qrclub') and last_name = 'Penaflor'), 0);
-- A listed swimmer typed as "not on the list" gives the same answer
-- whether or not the birthday is right.
update public.profiles set full_name = 'Ana Dela Cruz' where id = tests.who('qrnew');
select set_config('request.jwt.claim.sub', tests.who('qrnew')::text, false);
set role authenticated;
select tests.eq('right and wrong birthdays get the same answer',
  (select count(*) from unnest(array['2016-03-04', '2016-03-05']::date[]) d
    where public.request_new_swimmer((select token from qr_links where name = 'family'),
      'Juan', 'Dela Cruz', d, 'male', 'parent') = '{"status": "sent"}'::jsonb), 2);
reset role;
select tests.eq('and nothing is linked',
  (select count(*) from public.parent_links where parent_user_id = tests.who('qrnew')), 0);
select set_config('request.jwt.claim.sub', tests.who('qrhead')::text, false);
set role authenticated;
select public.answer_link_request(r.request_id, r.swimmer_name = 'Bea Penaflor')
  from public.coach_link_requests() r where r.is_new and r.asker_name = 'Ana Dela Cruz';
reset role;
select tests.eq('approved: Bea is added with no group and her parent is linked',
  (select count(*) from public.parent_links pl join public.swimmers s on s.id = pl.swimmer_id
    where s.first_name = 'Bea' and s.current_group_id is null and pl.parent_user_id = tests.who('qrnew')), 1);

-- ===== 4b. Email not confirmed: waits for a coach =====
select tests.add_person('qrunconf');
update public.profiles set full_name = 'Luz Dela Cruz' where id = tests.who('qrunconf');
select set_config('request.jwt.claim.sub', tests.who('qrunconf')::text, false);
select set_config('request.jwt.claims', '{"amr":[{"method":"password","timestamp":1}]}', false);
set role authenticated;
select tests.eq('right birthday and name but no confirmed email waits',
  (select count(*) from (select public.request_link_with_join(
     (select token from qr_links where name = 'family'), tests.v('pia'), '2008-07-08', 'parent') as a) x
    where a->>'status' = 'sent' and a->>'reason' = 'email'), 1);
select tests.eq('and sees nothing yet', (select count(*) from public.swimmers), 0);
reset role;
select set_config('request.jwt.claims', '', false);
select set_config('request.jwt.claim.sub', tests.who('qrhead')::text, false);
set role authenticated;
select tests.eq('the coach sees the email isn''t confirmed',
  (select count(*) from public.coach_link_requests() where asker_name = 'Luz Dela Cruz' and not email_confirmed), 1);
reset role;
-- They confirm (sign in from the email link) and try again.
select set_config('request.jwt.claim.sub', tests.who('qrunconf')::text, false);
select set_config('request.jwt.claims', '{"amr":[{"method":"otp","timestamp":2}]}', false);
set role authenticated;
select tests.eq('after confirming, trying again links right away',
  (select count(*) from (select public.request_link_with_join(
     (select token from qr_links where name = 'family'), tests.v('pia'), '2008-07-08', 'parent')
     ->> 'status' as s) x where s = 'linked'), 1);
reset role;
select set_config('request.jwt.claims', '', false);
select tests.eq('and nothing is left waiting',
  (select count(*) from public.link_requests where user_id = tests.who('qrunconf') and status = 'pending'), 0);
delete from public.parent_links where parent_user_id = tests.who('qrunconf');

-- ===== 5. Coaches still need the head coach =====
select set_config('request.jwt.claim.sub', tests.who('qrcoach')::text, false);
set role authenticated;
select tests.eq('a coach still only asks',
  (select count(*) from (select public.request_coach_join((select token from qr_links where name = 'staff'))
     ->> 'status' as s) x where s = 'sent'), 1);
reset role;
select tests.eq('and is not a coach yet',
  (select count(*) from public.club_members where user_id = tests.who('qrcoach') and club_id = tests.v('qrclub')), 0);

-- ===== 6. The helpers can't be called directly =====
select set_config('request.jwt.claim.sub', tests.who('qrother')::text, false);
set role authenticated;
select tests.fails('nobody calls the instant-link helper directly',
  format('select public.last_name_matches(%L, %L)', tests.who('qrother'), 'Reyes'));
reset role;

-- ===== 7. At most 2 parents per swimmer =====
select tests.add_person(n) from unnest(array['qrdad','qrlola']) n;
update public.profiles set full_name = 'Jose Dela Cruz' where id = tests.who('qrdad');
update public.profiles set full_name = 'Lola Dela Cruz' where id = tests.who('qrlola');
update public.profiles set email_verified_at = now() where id in (tests.who('qrdad'), tests.who('qrlola'));
-- Juan has mum (QR). Rosa's request waits. Dad makes the 2nd.
select set_config('request.jwt.claim.sub', tests.who('qrdad')::text, false);
set role authenticated;
select tests.eq('a second parent can link',
  (select count(*) from (select public.request_link_with_join(
     (select token from qr_links where name = 'family'), tests.v('juan'), '2016-03-04', 'parent')
     ->> 'status' as s) x where s = 'linked'), 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('qrlola')::text, false);
set role authenticated;
select tests.fails('a third parent is refused',
  format('select public.request_link_with_join(%L, %L, %L, %L)',
         (select token from qr_links where name = 'family'), tests.v('juan'), '2016-03-04', 'parent'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('qrhead')::text, false);
set role authenticated;
select tests.fails('a coach can''t approve a third parent either',
  format('select public.answer_link_request(%L, true)',
         (select id from public.link_requests where user_id = tests.who('qrother') and swimmer_id = tests.v('juan') and status = 'pending')));
reset role;
select tests.eq('Juan still has 2 parents',
  (select count(*) from public.parent_links where swimmer_id = tests.v('juan')), 2);

-- ===== 8. Wrong birthday: ask the head coach =====
select tests.add_person(n) from unnest(array['qraunt','qrasst']) n;
update public.profiles set full_name = 'Tita Dela Cruz' where id = tests.who('qraunt');
insert into public.club_members (club_id, user_id, role)
values (tests.v('qrclub'), tests.who('qrasst'), 'assistant_coach');
select set_config('request.jwt.claim.sub', tests.who('qraunt')::text, false);
set role authenticated;
select tests.fails('a third parent can''t ask the head coach either',
  format('select public.ask_head_coach_to_link(%L, %L, %L)',
         (select token from qr_links where name = 'family'), tests.v('juan'), 'parent'));
select tests.eq('a wrong birthday can be sent to the head coach',
  (select count(*) from (select public.ask_head_coach_to_link(
     (select token from qr_links where name = 'family'), tests.v('pia'), 'parent')
     ->> 'status' as s) x where s = 'sent'), 1);
select tests.eq('asking twice says already sent',
  (select count(*) from (select public.ask_head_coach_to_link(
     (select token from qr_links where name = 'family'), tests.v('pia'), 'parent')
     ->> 'status' as s) x where s = 'already_sent'), 1);
reset role;
select tests.eq('it is not linked yet',
  (select count(*) from public.parent_links where swimmer_id = tests.v('pia') and parent_user_id = tests.who('qraunt')), 0);
select tests.eq('only the head coach is told',
  (select count(*) from public.notifications
    where kind = 'link_request' and title like '%birthday%' and user_id = tests.who('qrasst')), 0);

select set_config('request.jwt.claim.sub', tests.who('qrasst')::text, false);
set role authenticated;
select tests.eq('an assistant doesn''t see it',
  (select count(*) from public.coach_link_requests() where birthday_unverified), 0);
select tests.fails('an assistant can''t approve it',
  format('select public.answer_link_request(%L, true)',
         (select id from public.link_requests where user_id = tests.who('qraunt') and status = 'pending')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('qrhead')::text, false);
set role authenticated;
select tests.eq('the head coach sees it marked',
  (select count(*) from public.coach_link_requests() where birthday_unverified and swimmer_id = tests.v('pia')), 1);
select public.answer_link_request(r.request_id, true)
  from public.coach_link_requests() r where r.birthday_unverified and r.swimmer_id = tests.v('pia');
reset role;
select tests.eq('approved by the head coach, the aunt is linked',
  (select count(*) from public.parent_links where swimmer_id = tests.v('pia') and parent_user_id = tests.who('qraunt')), 1);
