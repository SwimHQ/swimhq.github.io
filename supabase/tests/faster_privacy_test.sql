-- Checks the faster privacy checks: for every login, the lists worked out
-- once ("my clubs", "my children") say exactly the same as the older
-- one-by-one questions, also when a school is suspended, a swimmer has
-- left or a parent is unlinked.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

create table tests.list_check (step text, what text, yes bigint, wrong bigint);
create function tests.compare_lists(p_step text) returns void language plpgsql as $$
declare u uuid;
begin
  for u in select id from auth.users union all select gen_random_uuid() loop
    perform set_config('request.jwt.claim.sub', u::text, true);
    insert into tests.list_check
      select p_step, x.what, count(*) filter (where x.old), count(*) filter (where x.old <> x.new)
        from (
          select 'coach' as what, public.is_coach(c.id) as old,
                 c.id in (select public.my_coach_club_ids()) as new from public.clubs c
          union all
          select 'member', public.is_club_member(c.id),
                 c.id in (select public.my_member_club_ids()) from public.clubs c
          union all
          select 'team', public.has_club_role(c.id, array['head_coach', 'assistant_coach', 'swimmer']::public.club_role[]),
                 c.id in (select public.my_team_club_ids()) from public.clubs c
          union all
          select 'school', public.is_school_admin_of_club(c.id),
                 c.id in (select public.my_school_club_ids()) from public.clubs c
          union all
          select 'family', public.is_self_or_parent_of(s.id),
                 s.id in (select public.my_family_swimmer_ids()) from public.swimmers s
        ) x group by x.what;
  end loop;
end $$;

begin;
-- Make sure one club is in a school with an admin.
insert into public.schools (id, name, status)
  values ('00000000-0000-4000-8000-000000000108', 'Faster Checks School', 'approved');
insert into public.school_admins (school_id, user_id)
  values ('00000000-0000-4000-8000-000000000108', tests.who('stranger'));
update public.clubs set school_id = '00000000-0000-4000-8000-000000000108' where id = tests.v('clubA');
select tests.compare_lists('normal');
update public.schools set status = 'suspended' where id = '00000000-0000-4000-8000-000000000108';
select tests.compare_lists('school suspended');
update public.swimmers set status = 'left' where user_id is not null;
delete from public.parent_links;
select tests.compare_lists('swimmers left, parents unlinked');

select tests.eq('the lists never differ from the one-by-one questions',
  (select sum(wrong) from tests.list_check)::bigint, 0);
select tests.eq('...and every kind of list was really tried',
  (select count(*) from (select what from tests.list_check where step = 'normal'
                          group by what having sum(yes) > 0) x), 5);
select tests.eq('a suspended school''s admin loses its club',
  (select (sum(yes) filter (where step = 'normal' and what = 'school')
         > sum(yes) filter (where step = 'school suspended' and what = 'school'))::int
     from tests.list_check)::bigint, 1);
rollback;
select set_config('request.jwt.claim.sub', '', false);

\echo All faster privacy tests passed.
