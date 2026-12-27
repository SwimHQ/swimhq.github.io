-- Checks that parents agree once per child, however they were linked.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['okpar', 'okcoach']) n;
insert into public.club_members (club_id, user_id, role)
values (tests.v('qrclub'), tests.who('okcoach'), 'assistant_coach');
do $$
declare n text; v uuid;
begin
  foreach n in array array['okone', 'oktwo', 'okthree', 'okadult', 'okasked'] loop
    insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
    values (tests.v('qrclub'), initcap(n), 'Consenttest',
            case when n = 'okadult' then current_date - interval '18 years' - interval '2 days'
                 else current_date - interval '18 years' + interval '2 days' end, 'female')
    returning id into v;
    perform tests.set_v(n, v);
  end loop;
end $$;
-- Already linked before this update: two children and a grown-up one.
insert into public.parent_links (club_id, swimmer_id, parent_user_id)
select tests.v('qrclub'), tests.v(n), tests.who('okpar')
  from unnest(array['okone', 'oktwo', 'okadult']) n;

select set_config('request.jwt.claim.sub', tests.who('okpar')::text, false);
set role authenticated;
select tests.eq('asked for both children, not the 18-year-old',
  (select count(*) from public.children_to_agree()
    where swimmer_id in (tests.v('okone'), tests.v('oktwo'))), 2);
select tests.eq('and for nobody else', (select count(*) from public.children_to_agree()), 2);
select tests.fails('can''t agree for someone else''s child',
  format('select public.agree_for_children(array[%L]::uuid[], ''v1'')', tests.v('okthree')));
select public.agree_for_children(array[tests.v('okone')], 'v1');
select tests.eq('one yes is for one child only',
  (select count(*) from public.children_to_agree() where swimmer_id = tests.v('oktwo')), 1);
select public.agree_for_children(array[tests.v('okone'), tests.v('oktwo')], 'v2');
select tests.eq('nobody left to ask about', (select count(*) from public.children_to_agree()), 0);
select tests.fails('the table is closed to the app', 'select * from public.parent_consents');
select tests.fails('saving for another parent is closed to the app',
  format('select public.save_parent_consent(%L, %L, ''v1'', now())', tests.who('stranger'), tests.v('okone')));
reset role;
select tests.eq('the first yes stays',
  (select count(*) from public.parent_consents
    where swimmer_id = tests.v('okone') and policy_version = 'v1'), 1);
select tests.eq('one line per child in the club history',
  (select count(*) from public.audit_log
    where action = 'parent_agreed' and actor_id = tests.who('okpar')), 2);

-- ===== An invite code (no tick on a form): asked after it's used =====
insert into public.invite_codes (club_id, role, swimmer_id, code)
values (tests.v('qrclub'), 'parent', tests.v('okthree'), 'OKOK-1234');
select set_config('request.jwt.claim.sub', tests.who('okpar')::text, false);
set role authenticated;
select public.redeem_invite_code('OKOK-1234');
select tests.eq('asked after using an invite code',
  (select count(*) from public.children_to_agree() where swimmer_id = tests.v('okthree')), 1);

-- ===== The form with the tick: not asked again after approval =====
select public.request_link(tests.v('okasked'),
  (current_date - interval '18 years' + interval '2 days')::date, 'parent');
select public.agree_on_link_request('v3');
reset role;
select tests.eq('no yes is saved before the coach approves',
  (select count(*) from public.parent_consents where swimmer_id = tests.v('okasked')), 0);
select set_config('request.jwt.claim.sub', tests.who('okcoach')::text, false);
set role authenticated;
select tests.eq('a coach isn''t asked for other people''s children',
  (select count(*) from public.children_to_agree()), 0);
select public.answer_link_request(
  (select id from public.link_requests where swimmer_id = tests.v('okasked')), true);
reset role;
select tests.eq('the tick on the form counts once approved',
  (select count(*) from public.parent_consents
    where swimmer_id = tests.v('okasked') and parent_user_id = tests.who('okpar')
      and policy_version = 'v3'), 1);
select set_config('request.jwt.claim.sub', tests.who('okpar')::text, false);
set role authenticated;
select tests.eq('that tick didn''t count for another child',
  (select count(*) from public.children_to_agree() where swimmer_id = tests.v('okthree')), 1);
select tests.eq('and only that child is left', (select count(*) from public.children_to_agree()), 1);
reset role;

-- ===== Signed out =====
select set_config('request.jwt.claim.sub', '', false);
set role anon;
select tests.fails('signed-out people can''t ask', 'select * from public.children_to_agree()');
reset role;
\echo All parent consent tests passed.
