-- Checks boys only and girls only meets (runs after the meet swimmers
-- test and reuses its Meeters group: Mia is a girl, Max and Moe are boys;
-- asst1 is head coach of club A).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.ok('ALL BOYS is boys only', public.meet_for_from_name('Reef Interschool ALL BOYS') = 'male');
select tests.ok('girls only is girls only', public.meet_for_from_name('Harbor Cup (Girls only)') = 'female');
select tests.ok('both words change nothing', public.meet_for_from_name('All boys and all girls finals') is null);
select tests.ok('unclear names change nothing', public.meet_for_from_name('Cowboys Town Boys Cup') is null);

-- ===== Meets saved before this update, with Mia ticked by mistake =====
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
set role authenticated;
select tests.set_v('bm_' || k, public.save_event(null, tests.v('clubA'), t, 'meet', a, b,
                                                p_group_ids => array[tests.v('meeters')], p_notify => false))
  from (values ('now', 'Reef Cup', tests.today(), tests.today() + 1),
               ('past', 'Old Cup', tests.today() - 2, tests.today() - 1),
               ('mix', 'Mixed Cup', tests.today() + 5, tests.today() + 5),
               ('open', 'Open Cup', tests.today() + 6, tests.today() + 6)) v(k, t, a, b);
select public.save_meet_swimmers(tests.v('bm_' || k), array[tests.v('mia'), tests.v('max')])
  from unnest(array['now', 'past', 'mix', 'open']) k;
reset role;
select tests.ok('Mia is marked Competition today', tests.mark('m3', 'mia') = 'competition');
-- The names as they were typed before the update.
update public.events set title = 'Reef Cup ALL BOYS', meet_for = null where id = tests.v('bm_now');
update public.events set title = 'Old Cup ALL BOYS', meet_for = null where id = tests.v('bm_past');
update public.events set title = 'All boys and all girls cup', meet_for = null where id = tests.v('bm_mix');
update public.events set title = 'Open Cup ALL BOYS', meet_for = 'everyone' where id = tests.v('bm_open');

create table tests.before_update as select session_id, swimmer_id, status, event_id from public.attendance;
create table tests.alerts_before as select count(*) as n from public.notifications;
\i supabase/migrations/20270102000134_meets_for_boys_or_girls.sql

create function tests.going(p_meet text) returns bigint language sql stable as $$
  select count(*) from public.event_swimmers where event_id = tests.v(p_meet)
$$;
grant execute on function tests.going(text) to authenticated;
select tests.ok('the boys meet is set to boys only',
  (select meet_for from public.events where id = tests.v('bm_now')) = 'male');
select tests.ok('the girl comes off, the boy stays',
  (select array_agg(swimmer_id) from public.event_swimmers where event_id = tests.v('bm_now')) = array[tests.v('max')]);
select tests.ok('her automatic Competition mark goes', tests.mark('m3', 'mia') is null);
select tests.ok('his stays', tests.mark('m3', 'max') = 'competition');
select tests.eq('a meet that is over keeps its list', tests.going('bm_past'), 2);
select tests.eq('a name with both words keeps its list', tests.going('bm_mix'), 2);
select tests.eq('a meet a coach set to everyone keeps its list', tests.going('bm_open'), 2);
select tests.eq('no other attendance changed',
  (select count(*) from tests.before_update b
    where not exists (select 1 from public.attendance a
                      where (a.session_id, a.swimmer_id, a.status) = (b.session_id, b.swimmer_id, b.status))), 1);
select tests.ok('nobody got an alert', (select n from tests.alerts_before) = (select count(*) from public.notifications));

-- ===== Saving =====
set role authenticated;
select public.save_meet_swimmers(tests.v('bm_now'), array[tests.v('mia'), tests.v('moe')]);
select tests.ok('a girl can''t be put on a boys only meet',
  (select array_agg(swimmer_id) from public.event_swimmers where event_id = tests.v('bm_now')) = array[tests.v('moe')]
  and tests.mark('m3', 'mia') is null);
select tests.eq('she doesn''t see it',
  (select count(*) from public.swimmer_events(tests.v('mia'), tests.today(), tests.today() + 30)
    where event_id = tests.v('bm_now')), 0);
select tests.eq('he does',
  (select count(*) from public.swimmer_events(tests.v('moe'), tests.today(), tests.today() + 30)
    where event_id = tests.v('bm_now') and meet_for = 'male'), 1);
-- An older copy of the app doesn't send who it is for.
select public.save_event(tests.v('bm_now'), tests.v('clubA'), 'Reef Cup', 'meet', tests.today(), tests.today() + 1,
                         p_group_ids => array[tests.v('meeters')], p_notify => false);
select tests.ok('saving from an older app keeps boys only',
  (select meet_for from public.events where id = tests.v('bm_now')) = 'male');
-- Back to everyone, so she can be ticked again.
select public.save_event(tests.v('bm_now'), tests.v('clubA'), 'Reef Cup ALL BOYS', 'meet', tests.today(), tests.today() + 1,
                         p_group_ids => array[tests.v('meeters')], p_notify => false, p_meet_for => 'everyone');
select public.save_meet_swimmers(tests.v('bm_now'), array[tests.v('mia'), tests.v('moe')]);
select tests.eq('everyone can be ticked again', tests.going('bm_now'), 2);
select tests.ok('and her Competition mark is back', tests.mark('m3', 'mia') = 'competition');
select tests.fails('who it is for must make sense',
  format('select public.save_event(null, %L, ''X'', ''meet'', %L, %L, p_meet_for => ''dogs'')',
         tests.v('clubA'), tests.today(), tests.today()));
reset role;

-- ===== Alerts =====
-- Logins for Mia and Max, only inside this transaction.
begin;
update public.swimmers set user_id = null where user_id in (tests.who('swim3'), tests.who('hc1'));
update public.swimmers set user_id = tests.who('swim3') where id = tests.v('mia');
update public.swimmers set user_id = tests.who('hc1') where id = tests.v('max');
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, true);
select tests.set_v('bm_new', public.save_event(null, tests.v('clubA'), 'New Cup Boys only', 'meet',
  tests.today() + 9, tests.today() + 9, p_group_ids => array[tests.v('meeters')]));
select tests.ok('only the boy gets the alert about a new boys only meet',
  (select array_agg(user_id) from public.notifications where event_id = tests.v('bm_new')) = array[tests.who('hc1')]);
rollback;

-- ===== Families read who is going, for their own swimmer only =====
-- Mia and Moe are ticked for Reef Cup. For this check only, hc2 (from
-- club B) is Mia's parent, and swim3 has a login of their own.
begin;
insert into public.parent_links (swimmer_id, parent_user_id, club_id)
  values (tests.v('mia'), tests.who('hc2'), tests.v('clubA'));
set local role authenticated;
select set_config('request.jwt.claim.sub', tests.who('hc2')::text, true);
select tests.ok('a parent sees their child is going',
  tests.v('bm_now') in (select event_id from public.swimmer_going_to(tests.v('mia'))));
select tests.ok('not for a meet that is over',
  tests.v('bm_past') not in (select event_id from public.swimmer_going_to(tests.v('mia'))));
select tests.fails('a parent can''t see it for another child',
  format('select * from public.swimmer_going_to(%L)', tests.v('moe')));
select tests.eq('nor read the list itself',
  (select count(*) from public.event_swimmers where event_id = tests.v('bm_now')), 0);
select set_config('request.jwt.claim.sub', tests.who('swim3')::text, true);
select tests.fails('a teammate can''t see it',
  format('select * from public.swimmer_going_to(%L)', tests.v('mia')));
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, true);
select tests.ok('a coach sees it',
  tests.v('bm_now') in (select event_id from public.swimmer_going_to(tests.v('moe'))));
select tests.ok('nothing for a swimmer who is not ticked',
  tests.v('bm_now') not in (select event_id from public.swimmer_going_to(tests.v('max'))));
rollback;

select public.delete_event(tests.v('bm_' || k)) from unnest(array['now', 'past', 'mix', 'open']) k
 where set_config('request.jwt.claim.sub', tests.who('asst1')::text, false) is not null;
drop table tests.before_update, tests.alerts_before;
