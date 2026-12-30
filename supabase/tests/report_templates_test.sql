-- Checks that only the head coach can change a club's report templates and
-- only its coaches can read them.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['rthead', 'rtasst', 'rtswimmer', 'rtoutsider']) n;
insert into public.clubs (name, status) values ('Template Club', 'approved'), ('Template Club Two', 'approved');
select tests.set_v('rtclub', (select id from public.clubs where name = 'Template Club'));
insert into public.club_members (club_id, user_id, role) values
  (tests.v('rtclub'), tests.who('rthead'), 'head_coach'),
  (tests.v('rtclub'), tests.who('rtasst'), 'assistant_coach'),
  (tests.v('rtclub'), tests.who('rtswimmer'), 'swimmer'),
  ((select id from public.clubs where name = 'Template Club Two'), tests.who('rtoutsider'), 'head_coach');

create function tests.save_template(p_kind text, p_content text) returns text language sql as $$
  select format('select public.save_report_template(%L, %L, %L, %L)',
                tests.v('rtclub'), p_kind, 'Ours.docx', p_content)
$$;
grant execute on function tests.save_template(text, text) to authenticated;

select set_config('request.jwt.claim.sub', tests.who('rthead')::text, false);
set role authenticated;
select public.save_report_template(tests.v('rtclub'), 'meet', 'Old.docx', 'UEsDBAAA');
select public.save_report_template(tests.v('rtclub'), 'meet', ' Ours.docx ', 'UEsDBBBB');
select tests.eq('a new file takes the place of the old one',
  (select count(*)::int from public.club_report_templates
    where file_name = 'Ours.docx' and content = 'UEsDBBBB'), 1);
select tests.fails('not a Word file', tests.save_template('meet', 'JVBERi0x'));
select tests.fails('not a report we know', tests.save_template('other', 'UEsDBAAA'));
select tests.fails('too big', tests.save_template('meet', 'UEsDB' || repeat('A', 2800000)));
reset role;

select set_config('request.jwt.claim.sub', tests.who('rtasst')::text, false);
set role authenticated;
select tests.eq('an assistant coach can use it',
  (select count(*)::int from public.club_report_templates where club_id = tests.v('rtclub')), 1);
select tests.fails('but not change it', tests.save_template('meet', 'UEsDBAAA'));
select tests.fails('nor take it away', tests.save_template('meet', null));
select tests.fails('nor write the table',
  format('delete from public.club_report_templates where club_id = %L', tests.v('rtclub')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('rtswimmer')::text, false);
set role authenticated;
select tests.eq('a swimmer sees none', (select count(*)::int from public.club_report_templates), 0);
reset role;
select set_config('request.jwt.claim.sub', tests.who('rtoutsider')::text, false);
set role authenticated;
select tests.eq('nor does another club', (select count(*)::int from public.club_report_templates), 0);
select tests.fails('and they can''t change it', tests.save_template('meet', null));
reset role;

select set_config('request.jwt.claim.sub', tests.who('rthead')::text, false);
set role authenticated;
select public.save_report_template(tests.v('rtclub'), 'meet', null, null);
select tests.eq('the head coach can take it away',
  (select count(*)::int from public.club_report_templates), 0);
reset role;
