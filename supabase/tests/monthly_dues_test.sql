-- Checks the 2026-12-04 monthly dues update: the Secretary switch, the
-- fee, the Dues list, the parent card and the daily reminders.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = notice;

-- ===== Set up: an approved club with a head coach, two assistants,
-- two swimmers (one with a login) and a parent of both =====
select tests.add_person(n) from unnest(array['duhead','dusec','duasst','dupar','dukid','dunosy']) n;
select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select tests.set_v('duclub', public.register_club('Dumaguete Dolphins'));
insert into public.groups (club_id, name, level) values (tests.v('duclub'), 'DU Squad', 1);
insert into public.swimmers (club_id, first_name, last_name, birth_date, gender, current_group_id)
values (tests.v('duclub'), 'Ana', 'Cruz', '2013-01-09', 'female', (select id from public.groups where name = 'DU Squad')),
       (tests.v('duclub'), 'Ben', 'Cruz', '2015-05-21', 'male', (select id from public.groups where name = 'DU Squad'));
select tests.set_v('ana', (select id from public.swimmers where first_name = 'Ana' and last_name = 'Cruz'));
select tests.set_v('ben', (select id from public.swimmers where first_name = 'Ben' and last_name = 'Cruz'));
reset role;
select set_config('request.jwt.claim.sub', tests.who('miguel')::text, false);
set role authenticated;
select public.approve_club(tests.v('duclub'));
reset role;
-- Links made by hand here (the invite flow has its own tests).
insert into public.club_members (club_id, user_id, role) values
  (tests.v('duclub'), tests.who('dusec'), 'assistant_coach'),
  (tests.v('duclub'), tests.who('duasst'), 'assistant_coach'),
  (tests.v('duclub'), tests.who('dupar'), 'parent'),
  (tests.v('duclub'), tests.who('dukid'), 'swimmer');
update public.swimmers set user_id = tests.who('dukid') where id = tests.v('ana');
insert into public.parent_links (club_id, swimmer_id, parent_user_id) values
  (tests.v('duclub'), tests.v('ana'), tests.who('dupar')),
  (tests.v('duclub'), tests.v('ben'), tests.who('dupar'));

-- ===== 1. Secretary switch =====
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.fails('an assistant can''t make themselves secretary',
  format('select public.set_coach_secretary(%L, true)',
    (select id from public.club_members where user_id = tests.who('dusec'))));
select tests.fails('club_members can''t be changed straight from the app',
  format('update public.club_members set is_secretary = true where user_id = %L', tests.who('dusec')));
select tests.eq('not a secretary yet', public.can_manage_dues(tests.v('duclub'))::int, 0);
reset role;
select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select public.set_coach_secretary(
  (select id from public.club_members where user_id = tests.who('dusec') and club_id = tests.v('duclub')), true);
select tests.fails('the head coach can''t be made secretary',
  format('select public.set_coach_secretary(%L, true)',
    (select id from public.club_members where user_id = tests.who('duhead') and club_id = tests.v('duclub'))));
select tests.eq('head coach manages dues', public.can_manage_dues(tests.v('duclub'))::int, 1);
reset role;
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select tests.eq('the secretary manages dues', public.can_manage_dues(tests.v('duclub'))::int, 1);
reset role;

-- ===== 2. Settings =====
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t set the fee',
  format('select public.save_dues_settings(%L, 3000, 5, 3, 3, false, true)', tests.v('duclub')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select tests.fails('a fee of zero is refused',
  format('select public.save_dues_settings(%L, 0, 5, 3, 3, false, true)', tests.v('duclub')));
select tests.fails('day 32 is refused',
  format('select public.save_dues_settings(%L, 3000, 32, 3, 3, false, true)', tests.v('duclub')));
select public.save_dues_settings(tests.v('duclub'), 3000, 5, 3, 3, false, true);
select tests.eq('settings saved', (select count(*) from public.dues_settings_get(tests.v('duclub'))
                                   where monthly_fee = 3000 and due_day = 5 and can_edit), 1);
reset role;
-- For the rest of the tests, dues count from Jan 2026.
update public.dues_settings set start_month = '2026-01-01' where club_id = tests.v('duclub');

-- Nobody else can read the fee: not the tables, not the functions.
select set_config('request.jwt.claim.sub', tests.who('dukid')::text, false);
set role authenticated;
select tests.fails('a swimmer can''t read the settings table', 'select * from public.dues_settings');
select tests.fails('a swimmer can''t read payments', 'select * from public.dues_payments');
select tests.fails('a swimmer can''t use the settings function',
  format('select * from public.dues_settings_get(%L)', tests.v('duclub')));
select tests.fails('a swimmer can''t see the Dues list',
  format('select * from public.dues_list(%L, ''2026-12-01'')', tests.v('duclub')));
select tests.eq('a swimmer gets no dues status (no amount)',
  (select count(*) from public.child_dues_status(tests.v('ana'))), 0);
select tests.fails('a swimmer can''t mark themselves paid',
  format('select public.set_dues_paid(%L, ''2026-12-01'', true)', tests.v('ana')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('duasst')::text, false);
set role authenticated;
select tests.fails('a plain assistant can''t see the Dues list',
  format('select * from public.dues_list(%L, ''2026-12-01'')', tests.v('duclub')));
select tests.fails('a plain assistant can''t mark paid',
  format('select public.set_dues_paid(%L, ''2026-12-01'', true)', tests.v('ana')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('dunosy')::text, false);
set role authenticated;
select tests.eq('a stranger gets no dues status',
  (select count(*) from public.child_dues_status(tests.v('ana'))), 0);
reset role;
set role anon;
select tests.fails('signed-out visitors can''t call dues functions',
  format('select * from public.child_dues_status(%L)', tests.v('ana')));
reset role;
select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select tests.fails('app users can''t send the reminders by hand',
  'select public.send_dues_reminders()');
reset role;

-- ===== 3. The parent sees the amount =====
select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.eq('the parent sees this month unpaid, with the fee',
  (select count(*) from public.child_dues_status(tests.v('ana')) where monthly_fee = 3000 and not paid), 1);
reset role;

-- ===== 4. Reminders (Dec 2026, due Sat 5 Dec) =====
select tests.eq('nothing before the window', public.send_dues_reminders('2026-12-01'), 0);
select tests.eq('one reminder for the parent (both children together)',
  public.send_dues_reminders('2026-12-02'), 1);
select tests.eq('it says the total and both names',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and kind = 'dues'
      and body like '₱6,000 for Ana and Ben (₱3,000 each), due Sat 5 Dec.%'), 1);
select tests.eq('running again the same window sends nothing', public.send_dues_reminders('2026-12-03'), 0);
select tests.eq('swimmers got nothing (switch off)',
  (select count(*) from public.notifications where user_id = tests.who('dukid') and kind = 'dues'), 0);

-- The secretary ticks Ana as paid.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.set_dues_paid(tests.v('ana'), '2026-12-15', true);
select public.set_dues_paid(tests.v('ana'), '2026-12-01', true);
select tests.eq('the Dues list shows 1 of 2 paid',
  (select count(*) from public.dues_list(tests.v('duclub'), '2026-12-01') where paid), 1);
select tests.eq('and who ticked it',
  (select count(*) from public.dues_list(tests.v('duclub'), '2026-12-01') where paid and marked_at is not null), 1);
reset role;

-- The head coach turns on swimmer reminders; Ben has no login.
select set_config('request.jwt.claim.sub', tests.who('duhead')::text, false);
set role authenticated;
select public.save_dues_settings(tests.v('duclub'), 3000, 5, 3, 3, true, true);
reset role;
update public.swimmers set user_id = tests.who('dukid') where id = tests.v('ana');
select tests.eq('the start month is kept when settings change',
  (select count(*) from public.dues_settings where club_id = tests.v('duclub') and start_month = '2026-01-01'), 1);

select tests.eq('not yet overdue on the 7th', public.send_dues_reminders('2026-12-07'), 0);
select tests.eq('overdue reminder on the 8th: only Ben''s parent (Ana paid, Ben has no login)',
  public.send_dues_reminders('2026-12-08'), 1);
select tests.eq('it only names Ben',
  (select count(*) from public.notifications
    where user_id = tests.who('dupar') and kind = 'dues' and title = 'December dues not paid yet'
      and body like '₱3,000 for Ben, was due Sat 5 Dec.%'), 1);

-- Ana stops being paid: her own reminder has no amount.
select set_config('request.jwt.claim.sub', tests.who('dusec')::text, false);
set role authenticated;
select public.set_dues_paid(tests.v('ana'), '2027-01-01', false);
reset role;
select tests.eq('January before-reminder: parent + Ana herself', public.send_dues_reminders('2027-01-03'), 2);
select tests.eq('the swimmer''s reminder has no peso amount',
  (select count(*) from public.notifications
    where user_id = tests.who('dukid') and kind = 'dues' and body not like '%₱%'
      and body like 'Your January club dues are due%'), 1);
select set_config('request.jwt.claim.sub', tests.who('dukid')::text, false);
set role authenticated;
select tests.eq('the swimmer reads their own reminder',
  (select count(*) from public.notifications where kind = 'dues'), 1);
reset role;

-- Turned off: nothing goes out.
update public.dues_settings set enabled = false where club_id = tests.v('duclub');
select tests.eq('turned off sends nothing', public.send_dues_reminders('2027-02-03'), 0);
select set_config('request.jwt.claim.sub', tests.who('dupar')::text, false);
set role authenticated;
select tests.eq('turned off shows no status', (select count(*) from public.child_dues_status(tests.v('ben'))), 0);
reset role;

-- Short months: due on the 31st means the 28th in Feb 2027.
select tests.eq('day 31 in February is the 28th',
  (public.dues_due_date('2027-02-01', 31) = '2027-02-28')::int, 1);

\echo All monthly dues tests passed.
