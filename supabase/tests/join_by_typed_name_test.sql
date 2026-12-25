-- Joining a club by typing the swimmer's name and birthday (2026-12-25).
-- Uses the club of qr_join_no_approval_test.sql, so it runs
-- right after it.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.add_person(n) from unnest(array['tnmom','tnother','tnguess','tnask','tnprobe']) n;
update public.profiles set full_name = 'Rosa Peña', email_verified_at = now() where id = tests.who('tnmom');
update public.profiles set full_name = 'Olga Reyes', email_verified_at = now() where id = tests.who('tnother');
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender) values
  (tests.v('qrclub'), 'Bea Luz', 'Peña Jr.', '2015-05-06', 'female'),
  (tests.v('qrclub'), 'Gab Ito', 'De la Vega', '2014-02-03', 'male'),
  (tests.v('qrclub'), 'Gab Uno', 'De la Vega', '2014-02-03', 'male'),
  (tests.v('qrclub'), 'Nilo', 'Gone', '2013-01-01', 'male');
update public.swimmers set status = 'left', left_on = current_date
 where club_id = tests.v('qrclub') and first_name = 'Nilo';
select tests.set_v('bea', (select id from public.swimmers where first_name = 'Bea Luz' and club_id = tests.v('qrclub')));
create temp table tn_links (name text primary key, token text);
grant all on tn_links to authenticated;
select set_config('request.jwt.claim.sub', tests.who('qrhead')::text, false);
set role authenticated;
insert into tn_links values
  ('family', public.make_join_link(tests.v('qrclub'), true, true, false, null, 'Families 2')),
  ('staff', public.make_join_link(tests.v('qrclub'), false, false, true, null, 'Staff 2'));
reset role;

-- ===== Finding the right swimmer =====
select tests.ok('accents, capitals, Jr and a short first name still match',
  public.swimmer_by_name(tests.v('qrclub'), ' bea ', 'PENA', '2015-05-06') = tests.v('bea'));
select tests.ok('a longer first name matches too',
  public.swimmer_by_name(tests.v('qrclub'), 'Bea Luz Ana', 'Peña', '2015-05-06') = tests.v('bea'));
select tests.ok('part of a first name is not enough',
  public.swimmer_by_name(tests.v('qrclub'), 'Be', 'Peña', '2015-05-06') is null);
select tests.ok('% is not a wildcard',
  public.swimmer_by_name(tests.v('qrclub'), '%', '%', '2015-05-06') is null);
select tests.ok('twins: the short name fits both, so neither',
  public.swimmer_by_name(tests.v('qrclub'), 'Gab', 'Dela Vega', '2014-02-03') is null);
select tests.ok('twins: the full first name finds one',
  public.swimmer_by_name(tests.v('qrclub'), 'Gab Uno', 'Dela Vega', '2014-02-03') is not null);
select tests.ok('swimmers who left are not found',
  public.swimmer_by_name(tests.v('qrclub'), 'Nilo', 'Gone', '2013-01-01') is null);
select tests.ok('nor swimmers of another club',
  public.swimmer_by_name(tests.v('clubA'), 'Bea', 'Peña', '2015-05-06') is null);

-- ===== The app can't list or look up names =====
select set_config('request.jwt.claim.sub', tests.who('tnguess')::text, false);
set role authenticated;
select tests.fails('the old name list is closed',
  format('select public.club_swimmer_names(%L)', tests.v('qrclub')));
select tests.fails('the lookup is not open to the app',
  format('select public.swimmer_by_name(%L, ''Bea'', ''Peña'', null)', tests.v('qrclub')));

-- ===== Guessing =====
select tests.ok('right name, wrong birthday: the same answer as...',
  public.request_link_by_name(tests.v('qrclub'), 'Bea', 'Peña', '2015-05-07', 'parent')
    = '{"status": "no_match", "tries_left": 4}');
select tests.ok('...a name nobody has',
  public.request_link_by_name(tests.v('qrclub'), 'Zed', 'Nobody', '2015-05-06', 'parent')
    = '{"status": "no_match", "tries_left": 3}');
select tests.fails('an empty name is refused',
  format('select public.request_link_by_name(%L, '' '', ''Peña'', ''2015-05-06'', ''parent'')', tests.v('qrclub')));
select public.request_link_by_name(tests.v('qrclub'), 'Zed', 'Nobody', '2015-05-06', 'parent') from generate_series(1, 3);
select tests.fails('after 5 tries even the right answer is refused',
  format('select public.request_link_by_name(%L, ''Bea'', ''Peña'', ''2015-05-06'', ''parent'')', tests.v('qrclub')));
reset role;
select tests.eq('guessing sent nothing to the coaches',
  (select count(*) from public.link_requests where user_id = tests.who('tnguess')), 0);

-- ===== "Find my child's club": a coach approves =====
select set_config('request.jwt.claim.sub', tests.who('tnother')::text, false);
set role authenticated;
select tests.ok('all three right: a request is sent',
  public.request_link_by_name(tests.v('qrclub'), 'Bea', 'Peña', '2015-05-06', 'parent') ->> 'status' = 'sent');
select tests.ok('asking again says so',
  public.request_link_by_name(tests.v('qrclub'), 'Bea', 'Peña', '2015-05-06', 'parent') ->> 'status' = 'already_sent');
select tests.eq('nothing about the child is shown yet',
  (select count(*) from public.swimmers where id = tests.v('bea')), 0);
reset role;

-- ===== The QR code =====
select set_config('request.jwt.claim.sub', tests.who('tnmom')::text, false);
set role authenticated;
select tests.fails('a made-up link code is refused',
  format('select public.request_link_by_name(%L, ''Bea'', ''Peña'', ''2015-05-06'', ''parent'', ''NOPE'')', tests.v('qrclub')));
select tests.fails('a coaches-only link doesn''t link parents',
  format('select public.request_link_by_name(null, ''Bea'', ''Peña'', ''2015-05-06'', ''parent'', %L)',
    (select token from tn_links where name = 'staff')));
reset role;
-- "Peña Jr." is not in "Rosa Peña", so a coach checks; without "Jr." it links.
update public.swimmers set last_name = 'Peña' where id = tests.v('bea');
select set_config('request.jwt.claim.sub', tests.who('tnmom')::text, false);
set role authenticated;
select tests.ok('same last name and confirmed email: linked at once',
  public.request_link_by_name(null, 'bea', 'pena', '2015-05-06', 'parent',
    (select token from tn_links where name = 'family')) ->> 'status' = 'linked');
select tests.eq('and now sees the child',
  (select count(*) from public.swimmers where id = tests.v('bea')), 1);
reset role;

-- ===== Not sure of the birthday =====
select set_config('request.jwt.claim.sub', tests.who('tnask')::text, false);
set role authenticated;
select tests.ok('the head coach can be asked with just the name',
  public.ask_head_coach_by_name((select token from tn_links where name = 'family'), 'Gab Ito', 'Dela Vega', 'parent')
    ->> 'status' = 'sent');
select tests.fails('not without a working link',
  'select public.ask_head_coach_by_name(''NOPE'', ''Gab Ito'', ''Dela Vega'', ''parent'')');
reset role;
select tests.eq('marked as birthday not checked',
  (select count(*) from public.link_requests where user_id = tests.who('tnask') and birthday_unverified), 1);
select set_config('request.jwt.claim.sub', tests.who('tnprobe')::text, false);
set role authenticated;
select tests.ok('a name that isn''t there is not sent',
  public.ask_head_coach_by_name((select token from tn_links where name = 'family'), 'Zed' || n, 'Nobody', 'parent')
    ->> 'status' = 'not_found') from generate_series(1, 10) n;
select tests.fails('and names can''t be guessed forever',
  format('select public.ask_head_coach_by_name(%L, ''Gab Ito'', ''Dela Vega'', ''parent'')',
    (select token from tn_links where name = 'family')));
reset role;

set role anon;
select tests.fails('signed-out visitors can''t ask',
  format('select public.request_link_by_name(%L, ''Bea'', ''Peña'', ''2015-05-06'', ''parent'')', tests.v('qrclub')));
reset role;

\echo All joining by typed name tests passed.
