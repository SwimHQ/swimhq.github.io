-- Checks the 2026-12-09 club join links: one link (or QR code) for many
-- people, with Parents / Swimmers / Coaches chosen per link.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up: an approved club, a Secretary, a plain assistant =====
select tests.add_person(n) from unnest(array['jlhead','jlsec','jlasst','jlpar','jlcoach','jlteen']) n;
select set_config('request.jwt.claim.sub', tests.who('jlhead')::text, false);
set role authenticated;
select tests.set_v('jlclub', public.register_club('Jolo Jets'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_club(tests.v('jlclub'));
reset role;
insert into public.club_members (club_id, user_id, role, is_secretary)
values (tests.v('jlclub'), tests.who('jlsec'), 'assistant_coach', true),
       (tests.v('jlclub'), tests.who('jlasst'), 'assistant_coach', false);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('jlclub'), 'Jana', 'Lim', '2015-05-06', 'female');
select tests.set_v('jana', (select id from public.swimmers where first_name = 'Jana' and last_name = 'Lim'));
create temp table jl_links (name text primary key, token text);
grant all on jl_links to authenticated, anon;

-- ===== 1. Who can make links =====
select set_config('request.jwt.claim.sub', tests.who('jlsec')::text, false);
set role authenticated;
insert into jl_links values ('family', public.make_join_link(tests.v('jlclub'), true, true, false, null, 'Families'));
insert into jl_links values ('staff', public.make_join_link(tests.v('jlclub'), false, false, true, 7, 'Staff'));
select tests.eq('a Secretary sees both links',
  (select count(*) from public.list_join_links(tests.v('jlclub'))), 2);
select tests.fails('a link must be for someone',
  format('select public.make_join_link(%L, false, false, false)', tests.v('jlclub')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('jlasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t make a link',
  format('select public.make_join_link(%L, true, true, false)', tests.v('jlclub')));
select tests.fails('a plain assistant can''t list links',
  format('select * from public.list_join_links(%L)', tests.v('jlclub')));
select tests.fails('nobody reads the links table directly',
  'select * from public.club_join_links');
reset role;

select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select tests.eq('the superadmin sees the links',
  (select count(*) from public.list_join_links(tests.v('jlclub'))), 2);
reset role;

-- ===== 2. Opening a link =====
select set_config('request.jwt.claim.sub', tests.who('jlpar')::text, false);
set role authenticated;
select tests.eq('a working link shows the club',
  (select count(*) from public.join_link_details((select token from jl_links where name = 'family'))), 1);
select tests.eq('a made-up link shows nothing',
  (select count(*) from public.join_link_details('ZZZZZZZZZZZZ')), 0);
reset role;

-- ===== 3. Parents and swimmers ask =====
select set_config('request.jwt.claim.sub', tests.who('jlpar')::text, false);
set role authenticated;
select tests.fails('a staff link is not for parents',
  format('select public.request_link_with_join(%L, %L, %L, %L)',
         (select token from jl_links where name = 'staff'), tests.v('jana'), '2015-05-06', 'parent'));
select tests.eq('a parent asks for a listed swimmer',
  (select count(*) from (select public.request_link_with_join(
     (select token from jl_links where name = 'family'), tests.v('jana'), '2015-05-06', 'parent')
     ->> 'status' as s) x where s = 'sent'), 1);
select tests.eq('a parent asks to add a new swimmer',
  (select count(*) from (select public.request_new_swimmer(
     (select token from jl_links where name = 'family'), 'Jojo', 'Lim', '2013-02-03', 'male', 'parent')
     ->> 'status' as s) x where s = 'sent'), 1);
select tests.fails('an under-13 can''t ask for their own login',
  format('select public.request_new_swimmer(%L, %L, %L, %L, %L, %L)',
         (select token from jl_links where name = 'family'), 'Kiko', 'Lim', '2020-01-01', 'male', 'swimmer'));
select tests.fails('a family link is not for coaches',
  format('select public.request_coach_join(%L)', (select token from jl_links where name = 'family')));
reset role;

-- ===== 4. A coach asks =====
select set_config('request.jwt.claim.sub', tests.who('jlcoach')::text, false);
set role authenticated;
select tests.eq('a coach asks with the staff link',
  (select count(*) from (select public.request_coach_join((select token from jl_links where name = 'staff'))
     ->> 'status' as s) x where s = 'sent'), 1);
reset role;

-- ===== 5. Approving =====
select set_config('request.jwt.claim.sub', tests.who('jlasst')::text, false);
set role authenticated;
select tests.eq('an assistant sees family requests but not the coach one',
  (select count(*) from public.coach_link_requests() where club_id = tests.v('jlclub')), 2);
select tests.fails('an assistant can''t approve a coach',
  format('select public.answer_link_request(%L, true)',
         (select id from public.link_requests where user_id = tests.who('jlcoach'))));
select public.answer_link_request(r.request_id, true)
  from public.coach_link_requests() r where r.club_id = tests.v('jlclub') and r.is_new;
reset role;
select tests.eq('approving adds the new swimmer (no group yet)',
  (select count(*) from public.swimmers
    where club_id = tests.v('jlclub') and first_name = 'Jojo' and current_group_id is null), 1);
select tests.eq('and links the parent',
  (select count(*) from public.parent_links pl join public.swimmers s on s.id = pl.swimmer_id
    where s.first_name = 'Jojo' and pl.parent_user_id = tests.who('jlpar')), 1);

select set_config('request.jwt.claim.sub', tests.who('jlhead')::text, false);
set role authenticated;
select tests.eq('the head coach sees the coach request',
  (select count(*) from public.coach_link_requests() where club_id = tests.v('jlclub') and role = 'assistant_coach'), 1);
select public.answer_link_request(r.request_id, true)
  from public.coach_link_requests() r where r.club_id = tests.v('jlclub') and r.role = 'assistant_coach';
reset role;
select tests.eq('the coach joined as an assistant',
  (select count(*) from public.club_members
    where club_id = tests.v('jlclub') and user_id = tests.who('jlcoach') and role = 'assistant_coach'), 1);

-- ===== 6. Turning a link off =====
select set_config('request.jwt.claim.sub', tests.who('jlhead')::text, false);
set role authenticated;
select public.turn_off_join_link(l.link_id)
  from public.list_join_links(tests.v('jlclub')) l where l.label = 'Families';
select tests.eq('a turned-off link stops working',
  (select count(*) from public.join_link_details((select token from jl_links where name = 'family'))), 0);
select tests.eq('the other link still works',
  (select count(*) from public.list_join_links(tests.v('jlclub'))), 1);
reset role;
