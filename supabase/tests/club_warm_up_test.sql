-- Checks that only the head coach can change the club's warm-up, that
-- everyone in the club (but nobody outside it) can read it, and that a
-- half-filled warm-up is refused.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

select tests.set_v('wuHead', (select user_id from public.club_members
  where club_id = tests.v('clubA') and role = 'head_coach'));
select tests.set_v('wuAsst', (select user_id from public.club_members
  where club_id = tests.v('clubA') and role = 'assistant_coach' limit 1));
select tests.set_v('wuSwim', (select s.user_id from public.swimmers s
  where s.club_id = tests.v('clubA') and s.user_id is not null
    and public.membership_is_current(s.club_id, s.user_id, 'swimmer') limit 1));

create function tests.warm_up(p_change jsonb default '{}') returns jsonb language sql as $$
  select '{"title": "Our warm-up", "short_minutes": 5, "safety": "Stop if it hurts.",
    "parts": [{"title": "Start", "minutes": 3,
      "moves": [{"name": "Skips", "amount": "40 s", "short": true}]}],
    "notes": [{"when": "Before a race", "do": "Short version"}]}'::jsonb || p_change
$$;
grant execute on function tests.warm_up(jsonb) to authenticated;
create function tests.save_warm_up(p_change jsonb) returns text language sql as $$
  select format('select public.set_club_warm_up(%L, %L)', tests.v('clubA'), tests.warm_up(p_change))
$$;
grant execute on function tests.save_warm_up(jsonb) to authenticated;

select set_config('request.jwt.claim.sub', tests.v('wuAsst')::text, false);
set role authenticated;
select tests.fails('an assistant coach can''t change the warm-up', tests.save_warm_up('{}'));
select tests.fails('the app can''t write the warm-up table directly',
  format('insert into public.club_warm_ups (club_id, content) values (%L, ''{}'')', tests.v('clubA')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('hc2')::text, false);
set role authenticated;
select tests.fails('another club''s head coach can''t change the warm-up', tests.save_warm_up('{}'));
reset role;

select set_config('request.jwt.claim.sub', tests.v('wuHead')::text, false);
set role authenticated;
select tests.fails('a warm-up needs a name', tests.save_warm_up('{"title": " "}'));
select tests.fails('the safety line can be empty, but not missing', tests.save_warm_up('{"safety": null}'));
select tests.fails('minutes can''t be 0', tests.save_warm_up('{"short_minutes": 0}'));
select tests.fails('minutes can''t be a word', tests.save_warm_up('{"short_minutes": "five"}'));
select tests.fails('a warm-up needs a part', tests.save_warm_up('{"parts": []}'));
select tests.fails('parts must be a list', tests.save_warm_up('{"parts": null}'));
select tests.fails('a part needs a move',
  tests.save_warm_up('{"parts": [{"title": "Start", "minutes": 3, "moves": []}]}'));
select tests.fails('a move needs an amount',
  tests.save_warm_up('{"parts": [{"title": "Start", "minutes": 3, "moves": [{"name": "Skips", "short": true}]}]}'));
select tests.fails('a note needs both boxes', tests.save_warm_up('{"notes": [{"when": "Before a race"}]}'));
select tests.eq('nothing was saved by those', (select count(*) from public.club_warm_ups), 0);
select public.set_club_warm_up(tests.v('clubA'), tests.warm_up());
select public.set_club_warm_up(tests.v('clubA'), tests.warm_up('{"title": "New name", "notes": [], "safety": ""}'));
reset role;

select set_config('request.jwt.claim.sub', tests.v('wuSwim')::text, false);
set role authenticated;
select tests.eq('a swimmer reads the newest warm-up',
  (select count(*) from public.club_warm_ups
    where club_id = tests.v('clubA') and content->>'title' = 'New name'), 1);
reset role;

select set_config('request.jwt.claim.sub', tests.who('stranger')::text, false);
set role authenticated;
select tests.eq('someone outside the club can''t read it', (select count(*) from public.club_warm_ups), 0);
reset role;

select set_config('request.jwt.claim.sub', tests.v('wuHead')::text, false);
set role authenticated;
select public.set_club_warm_up(tests.v('clubA'), null);
reset role;
select tests.eq('the head coach can delete the warm-up',
  (select count(*) from public.club_warm_ups), 0);
