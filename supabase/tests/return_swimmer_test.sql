-- Checks "Return to club" for a swimmer who left (runs last): only the
-- club's coaches can, the group must be theirs, no second copy, and the
-- history is kept. Rhea joins a group, leaves, then comes back.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

\i supabase/migrations/20261220000094_return_swimmer.sql

-- A club with a swimmer login and a parent, its head coach, two new
-- groups there, and another club's head coach and group.
select tests.set_v('rSwim', (select s.id from public.swimmers s
  where s.user_id is not null and s.status = 'active'
    and exists (select 1 from public.parent_links l where l.swimmer_id = s.id)
  order by s.first_name limit 1));
select tests.set_v('rClub', (select club_id from public.swimmers where id = tests.v('rSwim')));
select tests.set_v('rSwimUser', (select user_id from public.swimmers where id = tests.v('rSwim')));
select tests.set_v('rParent', (select parent_user_id from public.parent_links where swimmer_id = tests.v('rSwim') limit 1));
select tests.set_v('rCoach', (select user_id from public.club_members
  where club_id = tests.v('rClub') and role = 'head_coach' limit 1));
select tests.set_v('rOtherCoach', (select user_id from public.club_members
  where club_id <> tests.v('rClub') and role = 'head_coach'
    and user_id not in (select user_id from public.club_members where club_id = tests.v('rClub'))
  limit 1));
insert into public.groups (club_id, name, level)
values (tests.v('rClub'), 'Return Test A', 1), (tests.v('rClub'), 'Return Test B', 1);
select tests.set_v('rGroup1', (select id from public.groups where club_id = tests.v('rClub') and name = 'Return Test A'));
select tests.set_v('rGroup2', (select id from public.groups where club_id = tests.v('rClub') and name = 'Return Test B'));
select tests.set_v('rOtherGroup', (select id from public.groups where club_id <> tests.v('rClub') limit 1));
select tests.ok('test people found', tests.v('rCoach') is not null and tests.v('rParent') is not null
  and tests.v('rOtherCoach') is not null and tests.v('rGroup2') is not null
  and tests.v('rOtherGroup') is not null);

insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
values (tests.v('rClub'), 'Rhea', 'Balik', '2013-03-03', 'female', tests.v('rGroup1'));
select tests.set_v('rhea', (select id from public.swimmers where first_name = 'Rhea' and last_name = 'Balik'));
select set_config('request.jwt.claim.sub', tests.v('rCoach')::text, false);
set role authenticated;
select public.mark_swimmer_left(tests.v('rhea'));
reset role;
select tests.eq('Rhea starts out as left',
  (select count(*) from public.swimmers where id = tests.v('rhea') and status = 'left' and current_group_id is null), 1);

-- ===== Who can't bring her back =====
select set_config('request.jwt.claim.sub', tests.v('rSwimUser')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t return a teammate',
  format('select public.return_swimmer(%L)', tests.v('rhea')));
reset role;
select set_config('request.jwt.claim.sub', tests.v('rParent')::text, false);
set role authenticated;
select tests.fails('a parent can''t return a swimmer',
  format('select public.return_swimmer(%L)', tests.v('rhea')));
reset role;
select set_config('request.jwt.claim.sub', tests.v('rOtherCoach')::text, false);
set role authenticated;
select tests.fails('another club''s coach can''t return her',
  format('select public.return_swimmer(%L)', tests.v('rhea')));
reset role;

-- ===== A group from another club is refused =====
select set_config('request.jwt.claim.sub', tests.v('rCoach')::text, false);
set role authenticated;
select tests.fails('a group from another club is refused',
  format('select public.return_swimmer(%L, %L)', tests.v('rhea'), tests.v('rOtherGroup')));
reset role;

-- ===== Re-added as a new swimmer: told to merge instead =====
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender)
values (tests.v('rClub'), 'Rhea', 'Balik', '2013-03-03', 'female');
select set_config('request.jwt.claim.sub', tests.v('rCoach')::text, false);
set role authenticated;
select tests.fails('no second copy when she was added again',
  format('select public.return_swimmer(%L)', tests.v('rhea')));
reset role;
delete from public.swimmers where first_name = 'Rhea' and last_name = 'Balik' and status = 'active';

-- ===== The head coach brings her back into the second group =====
select set_config('request.jwt.claim.sub', tests.v('rCoach')::text, false);
set role authenticated;
select public.return_swimmer(tests.v('rhea'), tests.v('rGroup2'));
select public.return_swimmer(tests.v('rhea'), tests.v('rGroup1')); -- already back: nothing changes
reset role;
select tests.eq('Rhea is active again',
  (select count(*) from public.swimmers where id = tests.v('rhea') and status = 'active' and left_on is null), 1);
select tests.eq('Rhea is in the group the coach picked',
  (select count(*) from public.swimmers where id = tests.v('rhea') and current_group_id = tests.v('rGroup2')), 1);
select tests.eq('her return is in the move history',
  (select count(*) from public.group_moves where swimmer_id = tests.v('rhea') and direction = 'joined' and to_group_id = tests.v('rGroup2')), 1);
select tests.eq('her leaving is still in the move history',
  (select count(*) from public.group_moves where swimmer_id = tests.v('rhea') and direction = 'left_club'), 1);

-- ===== A returning swimmer with a login sees the club again =====
select set_config('request.jwt.claim.sub', tests.v('rCoach')::text, false);
set role authenticated;
select public.mark_swimmer_left(tests.v('rSwim'));
reset role;
select set_config('request.jwt.claim.sub', tests.v('rSwimUser')::text, false);
set role authenticated;
select tests.eq('after leaving, no groups', (select count(*) from public.groups where club_id = tests.v('rClub')), 0);
reset role;
select set_config('request.jwt.claim.sub', tests.v('rCoach')::text, false);
set role authenticated;
select public.return_swimmer(tests.v('rSwim'), tests.v('rGroup1'));
reset role;
select set_config('request.jwt.claim.sub', tests.v('rSwimUser')::text, false);
set role authenticated;
select tests.ok('back in the club, sees the groups again',
  (select count(*) from public.groups where club_id = tests.v('rClub')) > 0);
reset role;

\echo 'All return swimmer tests passed.'
