-- Checks the sign-up alert for new meets (runs after the boys only meets
-- test and reuses its Meeters group: Mia is a girl, Max a boy; asst1 is
-- head coach of club A).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- Everything happens inside one transaction that is undone at the end.
begin;
-- Swim3 is Mia, hc1 is Max, hc2 is Max's parent.
update public.swimmers set user_id = null where user_id in (tests.who('swim3'), tests.who('hc1'));
update public.swimmers set user_id = tests.who('swim3') where id = tests.v('mia');
update public.swimmers set user_id = tests.who('hc1') where id = tests.v('max');
insert into public.parent_links (swimmer_id, parent_user_id, club_id)
  values (tests.v('max'), tests.who('hc2'), tests.v('clubA')) on conflict do nothing;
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
select tests.ok('a new meet with a link asks parents to sign up', tests.told('hc2', 'su_link')
  = 'Free parking not guaranteed. Proud parent moments are 🥹 | Summer Cup, ' || tests.days() || ' at Rizal Pool. Sign up now!');
select tests.ok('swimmers get one about the team', tests.told('swim3', 'su_link')
  = 'Don''t leave your teammates hanging 🤝 | Summer Cup, ' || tests.days() || ' at Rizal Pool. Sign up now!');
select tests.eq('in one alert, not two',
  (select count(*) from public.notifications where event_id = tests.v('su_link') and user_id = tests.who('swim3')), 1);
select tests.save_meet('su_link', 'Summer Cup', 'example.com/join');
select tests.ok('a later change says changed', tests.told('swim3', 'su_link') like 'Event changed: Summer Cup |%');

select tests.save_meet('su_bare', 'Bare Cup', 'example.com/join', p_venue => null);
select tests.ok('reads well without a venue', tests.told('hc2', 'su_bare')
  like '% | Bare Cup, ' || tests.days() || '. Sign up now!');

select tests.save_meet('su_later', 'Later Cup', null);
select tests.ok('without a link it only says there is a new meet',
  tests.told('swim3', 'su_later') = 'New meet: Later Cup | ' || tests.days() || ' at Rizal Pool');
select public.save_meet_swimmers(tests.v('su_later'), array[tests.v('mia')]);
select tests.save_meet('su_later', 'Later Cup', 'example.com/join', p_notify => false);
select tests.ok('unticked sends nothing', tests.told('hc1', 'su_later') is null);
select tests.save_meet('su_later', 'Later Cup', 'example.com/join');
select tests.ok('the sign-up alert comes with the link', tests.told('hc2', 'su_later') like '% | Later Cup,%Sign up now!');
select tests.ok('but not for a swimmer who is going', tests.told('swim3', 'su_later') like 'Event changed:%');

select tests.save_meet('su_boys', 'Reef Cup Boys only', 'example.com/join');
select tests.ok('boys only: he is asked', tests.told('hc2', 'su_boys') like '% | Reef Cup Boys only,%Sign up now!');
select tests.ok('boys only: she hears nothing', tests.told('swim3', 'su_boys') is null);

select tests.save_meet('su_party', 'Team Party', 'example.com/party', p_kind => 'social');
select tests.ok('other events say the same as before', tests.told('swim3', 'su_party') like 'New event: Team Party |%');

-- ===== Send again =====
-- Everything here shares one now(), so "last sent" is moved back by hand.
create function tests.an_hour_ago() returns void language sql as $$
  update public.events set sign_up_alert_at = now() - interval '2 days' where id in (tests.v('su_later'), tests.v('su_link'))
$$;
delete from public.notifications where event_id = tests.v('su_later');
select tests.fails('not twice within a few minutes',
  format('select public.send_meet_sign_up_again(%L)', tests.v('su_later')));
select tests.an_hour_ago();
select tests.ok('sending again reaches someone', public.send_meet_sign_up_again(tests.v('su_later')) >= 1);
select tests.ok('it asks to sign up', tests.told('hc2', 'su_later') like '% | Later Cup,%Sign up now!');
select tests.ok('a swimmer who is going isn''t asked again', tests.told('swim3', 'su_later') is null);
select tests.fails('a meet without a link can''t be sent',
  format('select public.send_meet_sign_up_again(%L)',
         public.save_event(null, tests.v('clubA'), 'Linkless Cup', 'meet', tests.today() + 9, tests.today() + 9)));
select set_config('request.jwt.claim.sub', tests.who('swim3')::text, true);
select tests.fails('a swimmer can''t send it', format('select public.send_meet_sign_up_again(%L)', tests.v('su_link')));
select tests.fails('or set a deadline', format('select public.save_meet_deadline(%L, null)', tests.v('su_link')));
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, true);

-- ===== The three texts take turns =====
-- Max is asked about four meets in a row.
delete from public.notifications where user_id in (tests.who('hc1'), tests.who('hc2'));
select tests.save_meet('su_t' || n, 'Cup ' || n, 'example.com/join') from generate_series(1, 4) n;
select tests.ok('swimmers: A, B, C, then A again',
  tests.told('hc1', 'su_t1') like 'Don''t leave your teammates hanging 🤝 | Cup 1,%'
  and tests.told('hc1', 'su_t2') = 'FOMO is real. So is Cup 2 👀 | ' || tests.days()
        || ' at Rizal Pool. Be in the team photo, not just liking it. Sign up now!'
  and tests.told('hc1', 'su_t3') like 'The relay needs legs. Yours, actually 🦵 | Cup 3,%Sign up now!'
  and tests.told('hc1', 'su_t4') like 'Don''t leave%');
select tests.ok('parents: their own three, then the first again',
  tests.told('hc2', 'su_t1') like 'Free parking%'
  and tests.told('hc2', 'su_t2') like 'Your weekend plans%'
  and tests.told('hc2', 'su_t3') = 'Warm up those cheering voices 📣 | Cup 3, ' || tests.days()
        || ' at Rizal Pool. Your swimmer does the laps, you do the yelling. Sign up now!'
  and tests.told('hc2', 'su_t4') like 'Free parking%');
select tests.ok('reminders take turns too',
  (select array_agg(t.title order by v) from generate_series(0, 2) v,
     public.notification_text('event', jsonb_build_array(jsonb_build_object('reason', 'deadline', 'v', v,
       'title', 'Cup', 'date', '2027-01-16', 'end', '2027-01-17', 'sign_up_by', '2027-01-08'))) t)
  = array['Last call for Cup 📣', 'Cup is still waiting for your reply 👀', 'Final lap to join Cup 🏁']);

-- ===== The deadline =====
select tests.fails('the deadline can''t be after the meet starts',
  format('select public.save_meet_deadline(%L, %L)', tests.v('su_link'), tests.today() + 10));
select tests.fails('a social has no deadline',
  format('select public.save_meet_deadline(%L, %L)', tests.v('su_party'), tests.today() + 3));
select tests.fails('reminders are before the deadline',
  format('select public.save_meet_deadline(%L, %L, ''{-1}'')', tests.v('su_link'), tests.today() + 3));
select public.save_meet_deadline(tests.v('su_link'), tests.today() + 5, '{1,3,3}');
select tests.ok('families see the deadline',
  (select sign_up_by from public.swimmer_events(tests.v('mia'), tests.today(), tests.today() + 30)
    where event_id = tests.v('su_link')) = tests.today() + 5);

-- Hour h of the club's day, n days from today. Cleared first.
create function tests.remind(n integer, h integer) returns integer language plpgsql as $$
begin
  delete from public.notifications where event_id = tests.v('su_link');
  return public.send_meet_sign_up_reminders(
    ((tests.today() + n) + make_interval(hours => h)) at time zone
      (select coalesce(timezone, 'Asia/Manila') from public.clubs where id = tests.v('clubA')));
end;
$$;
select tests.an_hour_ago();
select tests.eq('nothing before 9 AM', tests.remind(2, 8), 0);
select tests.eq('nothing on other days', tests.remind(1, 9), 0);
select tests.ok('3 days before, at 9 AM', tests.remind(2, 9) >= 2);
select tests.ok('it says when sign-up closes', tests.told('swim3', 'su_link')
  = 'Last call for Summer Cup 📣 | Sign-up closes ' || public.notif_day((tests.today() + 5)::text)
    || '. Cheering from the stands is fun, but racing is better!');
select tests.ok('parents get it too', tests.told('hc2', 'su_link') = tests.told('swim3', 'su_link'));
select tests.eq('each reminder goes once', tests.remind(2, 10), 0);
select public.save_meet_swimmers(tests.v('su_link'), array[tests.v('mia')]);
select tests.ok('the next one comes 1 day before', tests.remind(4, 9) >= 1);
select tests.ok('not to a swimmer who is going now',
  tests.told('swim3', 'su_link') is null and tests.told('hc2', 'su_link') is not null);
select tests.eq('nothing after the deadline', tests.remind(6, 9), 0);
-- A new deadline starts over, but not on the day of the alert itself.
select public.save_meet_deadline(tests.v('su_link'), tests.today() + 4, '{1}');
update public.events set sign_up_alert_at = now() + interval '3 days' where id = tests.v('su_link');
select tests.eq('not on a day they got the alert', tests.remind(3, 20), 0);
select tests.an_hour_ago();
select tests.ok('a new deadline reminds again', tests.remind(3, 9) >= 1);
select public.save_meet_deadline(tests.v('su_link'), tests.today() + 4, '{}');
delete from public.meet_sign_up_reminders_sent;
select tests.eq('no reminders picked, none sent', tests.remind(3, 9), 0);
update public.events set sign_up_by = tests.today() - 1 where id = tests.v('su_link');
select tests.fails('can''t be sent again after the deadline',
  format('select public.send_meet_sign_up_again(%L)', tests.v('su_link')));
rollback;

-- ===== A meet from before this update =====
-- (The update has its own begin and commit, so this is outside one.)
select set_config('request.jwt.claim.sub', tests.who('asst1')::text, false);
select tests.set_v('su_old', public.save_event(null, tests.v('clubA'), 'Old Link Cup', 'meet',
  tests.today() + 9, tests.today() + 9, p_link => 'example.com/join', p_notify => false));
alter table public.events drop column sign_up_alert_at;
\i supabase/migrations/20270102000136_meet_sign_up_alert.sql
select tests.ok('meets that already had a link don''t ask by themselves',
  (select sign_up_alert_at from public.events where id = tests.v('su_old')) is not null);
select public.delete_event(tests.v('su_old'));
