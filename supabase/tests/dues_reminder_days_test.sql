-- Checks the dues reminders each club chooses: who may set them, and that
-- each one goes out once, on its own day, also across months.
-- Runs after dues_inactive_test.sql (same club; Ana and Ben).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- Everyone pays the club fee; nothing sent yet in the months used here.
delete from public.dues_inactive where club_id = tests.v('duclub');
delete from public.dues_holds h using public.swimmers s where s.id = h.swimmer_id and s.club_id = tests.v('duclub');
delete from public.dues_swimmer_fees f using public.swimmers s where s.id = f.swimmer_id and s.club_id = tests.v('duclub');
update public.dues_settings set remind_days = null, enabled = true where club_id = tests.v('duclub');

create function tests.save_days(p_days text, p_due integer default 5) returns text language sql as $$
  select format('select public.save_dues(%L, 3000, %s, %L, false, true)', tests.v('duclub'), p_due, p_days)
$$;
grant execute on function tests.save_days(text, integer) to authenticated;
-- The reminders sent for a month, like "-3,3".
create function tests.days_sent(p_month date) returns text language sql as $$
  select coalesce(string_agg(day::text, ',' order by day), '') from public.dues_reminders_sent
   where club_id = tests.v('duclub') and month = p_month
$$;
-- Runs the daily job for every day from one date to another.
create function tests.run_days(p_from date, p_to date) returns void language plpgsql as $$
declare d date := p_from;
begin
  while d <= p_to loop
    perform public.send_dues_reminders(d);
    d := d + 1;
  end loop;
end $$;

select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.fails('a parent can''t change the reminders', tests.save_days('{0}'));
select tests.fails('a parent can''t read them', format('select public.dues_remind_days(%L)', tests.v('duclub')));
reset role;

select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select tests.eq('a club that never chose has the two it had',
  (select count(*) where public.dues_remind_days(tests.v('duclub')) = '{-3,3}'), 1);
select tests.fails('15 days before is refused', tests.save_days('{-15}'));
select tests.fails('29 days after is refused', tests.save_days('{29}'));
select tests.fails('an empty day is refused', tests.save_days('{1,NULL}'));
select tests.fails('11 reminders are refused', tests.save_days('{1,2,3,4,5,6,7,8,9,10,11}'));
select tests.fails('the list is needed', format('select public.save_dues(%L, 3000, 5, null, false, true)', tests.v('duclub')));
select tests.fails('day 32 is still refused', tests.save_days('{0}', 32));
select public.save_dues(tests.v('duclub'), 3000, 5, '{7,-3,0,14,7}', false, true);
select tests.eq('saved in order, without doubles',
  (select count(*) where public.dues_remind_days(tests.v('duclub')) = '{-3,0,7,14}'), 1);
reset role;

delete from public.notifications where kind = 'dues';
select tests.run_days('2030-03-01', '2030-03-31');
select tests.eq('all four go out, each once',
  (select count(*) where tests.days_sent('2030-03-01') = '-3,0,7,14'), 1);
select tests.eq('the parent got four',
  (select count(*) from public.notifications where user_id = tests.who('dupar') and kind = 'dues'), 4);
select tests.eq('two of them say it is late',
  (select count(*) from public.notifications where user_id = tests.who('dupar') and kind = 'dues'
     and title = 'March dues not paid yet'), 2);

-- Added too late: no reminder for a day long gone, nor an earlier one.
update public.dues_settings set remind_days = '{-3,2,20}' where club_id = tests.v('duclub');
select tests.run_days('2030-04-15', '2030-04-24');
select tests.eq('a reminder from long ago is skipped', (select count(*) where tests.days_sent('2030-04-01') = ''), 1);
select tests.run_days('2030-04-25', '2030-04-25');
update public.dues_settings set remind_days = '{18,20}' where club_id = tests.v('duclub');
select tests.run_days('2030-04-26', '2030-04-26');
select tests.eq('an earlier day after a later one is skipped', (select count(*) where tests.days_sent('2030-04-01') = '20'), 1);
select tests.run_days('2030-05-25', '2030-05-25');
select tests.eq('a missed day goes out late', (select count(*) where tests.days_sent('2030-05-01') = '20'), 1);

-- Around the end of the month.
update public.dues_settings set due_day = 1, remind_days = '{-3}' where club_id = tests.v('duclub');
select tests.run_days('2030-06-29', '2030-06-29');
select tests.eq('3 days before 1 July goes out in June', (select count(*) where tests.days_sent('2030-07-01') = '-3'), 1);
update public.dues_settings set due_day = 31, remind_days = '{28}' where club_id = tests.v('duclub');
delete from public.notifications where kind = 'dues';
select tests.run_days('2031-01-31', '2031-02-28');
select tests.eq('28 days after 31 January goes out in February', (select count(*) where tests.days_sent('2031-01-01') = '28'), 1);
select tests.eq('and it is about January',
  (select count(*) from public.notifications where user_id = tests.who('dupar') and title = 'January dues not paid yet'), 1);
update public.swimmers set joined_on = '2031-04-10' where club_id = tests.v('duclub');
delete from public.notifications where kind = 'dues';
select tests.run_days('2031-04-28', '2031-04-28');
select tests.eq('nobody owes for a month before they joined',
  (select count(*) from public.notifications where kind = 'dues'), 0);

-- No reminders at all.
update public.dues_settings set due_day = 5, remind_days = '{}' where club_id = tests.v('duclub');
select tests.run_days('2032-01-01', '2032-01-31');
select tests.eq('an empty list sends nothing', (select count(*) where tests.days_sent('2032-01-01') = ''), 1);
