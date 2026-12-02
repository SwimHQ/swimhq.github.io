-- Checks that only the head coach can set the club logo, and that
-- everyone in the club (but nobody outside it) can see it.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- Earlier tests hand the head coach role around, so look up who holds
-- which role in Club A now.
select tests.set_v('logoHead', (select user_id from public.club_members
  where club_id = tests.v('clubA') and role = 'head_coach'));
select tests.set_v('logoAsst', (select user_id from public.club_members
  where club_id = tests.v('clubA') and role = 'assistant_coach' limit 1));
select tests.set_v('logoSwim', (select s.user_id from public.swimmers s
  where s.club_id = tests.v('clubA') and s.user_id is not null
    and public.membership_is_current(s.club_id, s.user_id, 'swimmer') limit 1));
select tests.set_v('logoParent', (select m.user_id from public.club_members m
  where m.club_id = tests.v('clubA') and m.role = 'parent'
    and public.membership_is_current(m.club_id, m.user_id, 'parent') limit 1));

select set_config('request.jwt.claim.sub', tests.v('logoAsst')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t set the logo',
  format('select public.set_club_logo(%L, %L)', tests.v('clubA'), 'data:image/png;base64,AAAA'));
select tests.fails('the app can''t write the logo table directly',
  format('insert into public.club_logos (club_id, image) values (%L, %L)',
         tests.v('clubA'), 'data:image/png;base64,AAAA'));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t set the logo',
  format('select public.set_club_logo(%L, %L)', tests.v('clubA'), 'data:image/png;base64,AAAA'));
reset role;

select set_config('request.jwt.claim.sub', tests.v('logoHead')::text, false);
set role authenticated;
select tests.fails('only PNG or JPG pictures are accepted',
  format('select public.set_club_logo(%L, %L)', tests.v('clubA'), 'data:text/html;base64,AAAA'));
select public.set_club_logo(tests.v('clubA'), 'data:image/png;base64,AAAA');
select public.set_club_logo(tests.v('clubA'), 'data:image/jpeg;base64,BBBB');
select tests.eq('the head coach sees the new logo',
  (select count(*) from public.club_logos
    where club_id = tests.v('clubA') and image = 'data:image/jpeg;base64,BBBB'), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.v('logoSwim')::text, false);
set role authenticated;
select tests.eq('a swimmer sees the logo',
  (select count(*) from public.club_logos where club_id = tests.v('clubA')), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.v('logoParent')::text, false);
set role authenticated;
select tests.eq('a parent sees the logo',
  (select count(*) from public.club_logos where club_id = tests.v('clubA')), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.eq('someone outside the club doesn''t see it',
  (select count(*) from public.club_logos), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.v('logoHead')::text, false);
set role authenticated;
select public.set_club_logo(tests.v('clubA'), null);
reset role;
select tests.eq('the head coach can remove the logo',
  (select count(*) from public.club_logos where club_id = tests.v('clubA')), 0);

-- ===== School logos =====
select tests.set_v('logoSchoolAdmin', (select user_id from public.school_admins
  where school_id = tests.v('school') limit 1));

select set_config('request.jwt.claim.sub', tests.v('logoHead')::text, false);
set role authenticated;
select tests.fails('a club''s head coach can''t set a school''s logo',
  format('select public.set_school_logo(%L, %L)', tests.v('school'), 'data:image/png;base64,AAAA'));
reset role;

select set_config('request.jwt.claim.sub', tests.v('logoSchoolAdmin')::text, false);
set role authenticated;
select public.set_school_logo(tests.v('school'), 'data:image/png;base64,CCCC');
select tests.eq('the school admin sees the school logo',
  (select count(*) from public.school_logos where school_id = tests.v('school')), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.eq('someone outside the school doesn''t see it',
  (select count(*) from public.school_logos), 0);
reset role;
