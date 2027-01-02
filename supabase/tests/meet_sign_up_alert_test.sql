-- Checks the sign-up alert for new meets (runs after the boys only meets
-- test and reuses its Meeters group: Mia is a girl, Max a boy; asst1 is
-- head coach of club A).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- Everything happens inside one transaction that is undone at the end.
begin;
-- Swim3 is Mia, hc1 is Max.
update public.swimmers set user_id = null where user_id in (tests.who('swim3'), tests.who('hc1'));
update public.swimmers set user_id = tests.who('swim3') where id = tests.v('mia');
update public.swimmers set user_id = tests.who('hc1') where id = tests.v('max');
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, true);

-- What someone was last told about a meet. Each save in this test shares
-- one transaction, so the alerts are cleared between saves.
create function tests.told(p_who text, p_meet text) returns text language sql stable as $$
  select title || ' | ' || body from public.notifications
   where user_id = tests.who(p_who) and event_id = tests.v(p_meet)
$$;
create function tests.save_meet(p_meet text, p_title text, p_link text, p_notify boolean default true,
                                p_kind public.event_kind default 'meet', p_venue text default 'Rizal Pool')
returns void language plpgsql as $$
begin
  delete from public.notifications where event_id = tests.v(p_meet);
  perform tests.set_v(p_meet, public.save_event(tests.v(p_meet), tests.v('clubA'), p_title, p_kind,
    tests.today() + 9, tests.today() + 10, p_venue => p_venue, p_link => p_link,
    p_group_ids => array[tests.v('meeters')], p_notify => p_notify));
end;
$$;
create function tests.days() returns text language sql stable as $$
  select public.notif_days((tests.today() + 9)::text, (tests.today() + 10)::text)
$$;

select tests.save_meet('su_link', 'Summer Cup', 'example.com/join');
select tests.ok('a new meet with a link asks to sign up', tests.told('swim3', 'su_link')
  = 'Summer Cup is calling 🏊 | ' || tests.days() || ' at Rizal Pool. Don''t leave it on read. Sign up now!');
select tests.eq('in one alert, not two',
  (select count(*) from public.notifications where event_id = tests.v('su_link') and user_id = tests.who('swim3')), 1);
select tests.save_meet('su_link', 'Summer Cup', 'example.com/join');
select tests.ok('a later change says changed', tests.told('swim3', 'su_link') like 'Event changed: Summer Cup |%');

select tests.save_meet('su_bare', 'Bare Cup', 'example.com/join', p_venue => null);
select tests.ok('reads well without a venue', tests.told('swim3', 'su_bare')
  = 'Bare Cup is calling 🏊 | ' || tests.days() || '. Don''t leave it on read. Sign up now!');

select tests.save_meet('su_later', 'Later Cup', null);
select tests.ok('without a link it only says there is a new meet',
  tests.told('swim3', 'su_later') = 'New meet: Later Cup | ' || tests.days() || ' at Rizal Pool');
select public.save_meet_swimmers(tests.v('su_later'), array[tests.v('mia')]);
select tests.save_meet('su_later', 'Later Cup', 'example.com/join', p_notify => false);
select tests.ok('unticked sends nothing', tests.told('hc1', 'su_later') is null);
select tests.save_meet('su_later', 'Later Cup', 'example.com/join');
select tests.ok('the sign-up alert comes with the link', tests.told('hc1', 'su_later') like 'Later Cup is calling%');
select tests.ok('but not for a swimmer who is going', tests.told('swim3', 'su_later') like 'Event changed:%');

select tests.save_meet('su_boys', 'Reef Cup Boys only', 'example.com/join');
select tests.ok('boys only: he is asked', tests.told('hc1', 'su_boys') like 'Reef Cup Boys only is calling%');
select tests.ok('boys only: she hears nothing', tests.told('swim3', 'su_boys') is null);

select tests.save_meet('su_party', 'Team Party', 'example.com/party', p_kind => 'social');
select tests.ok('other events say the same as before', tests.told('swim3', 'su_party') like 'New event: Team Party |%');

-- A meet from before this update that already had a link.
alter table public.events drop column sign_up_alert_at;
\i supabase/migrations/20270102000136_meet_sign_up_alert.sql
select tests.save_meet('su_boys', 'Reef Cup Boys only', 'example.com/join');
select tests.ok('older meets don''t ask again', tests.told('hc1', 'su_boys') like 'Event changed:%');
rollback;
