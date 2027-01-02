// Checks the demo: the database updates still run in it, the made-up club
// fits them on any day of the year, and the pretend Supabase answers the
// way the real one does, privacy rules included.
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
import { emptyDatabase, saveDatabase, legalVersions } from './database.mjs';
import { addDemoClub, personId, PEOPLE } from './page/demo_club.js';
import { DemoBackend } from './page/backend.js';
import { demoOffset, setClock } from './page/clock.js';

const seed = readFileSync(new URL('page/seed.sql', import.meta.url), 'utf8');
const RealDate = Date;
let saved;

async function openDemo(day) {
  globalThis.Date = RealDate;
  if (day) {
    const now = new RealDate(day);
    setClock(globalThis, now - RealDate.now() + demoOffset(now));
  }
  const db = await PGlite.create({ loadDataDir: saved });
  await addDemoClub(db, seed, legalVersions());
  const backend = new DemoBackend(db);
  await backend.start();
  const ids = {};
  for (const role of Object.keys(PEOPLE)) ids[role] = await personId(db, role);
  const call = async (role, method, path, body, headers = {}) => {
    const r = await backend.handle({ method, url: 'https://demo.swimhq.invalid' + path, headers, body: body ? JSON.stringify(body) : '' }, ids[role] ?? null);
    return { status: r.status, body: r.body ? JSON.parse(r.body) : null };
  };
  const ok = async (...args) => {
    const r = await call(...args);
    assert.ok(r.status < 300, `${args[2]}: ${r.status} ${JSON.stringify(r.body)}`);
    return r.body;
  };
  return { db, ids, call, ok };
}

let demo;
let club;
before(async () => {
  const db = await emptyDatabase();
  saved = await saveDatabase(db);
  await db.close();
  demo = await openDemo();
  club = (await demo.ok('coach', 'GET', '/rest/v1/clubs?select=id'))[0].id;
});

const only = { accept: 'application/vnd.pgrst.object+json' };

test('the demo calendar', () => {
  const shown = (d) => {
    const now = new RealDate(d + 'T12:00:00');
    return new RealDate(+now + demoOffset(now));
  };
  for (const d of ['2027-01-01', '2027-02-14', '2027-03-14', '2028-02-29']) {
    const s = shown(d);
    assert.equal(s.getMonth(), 11);
    assert.ok(s.getDate() >= 4 && s.getDate() <= 10, `${d} shows ${s}`);
    assert.equal(s.getDay(), new RealDate(d + 'T12:00:00').getDay());
  }
  assert.equal(demoOffset(new RealDate('2027-03-15T12:00:00')), 0);
  assert.equal(demoOffset(new RealDate('2026-12-31T12:00:00')), 0);
});

for (const day of ['2027-01-01T09:00:00+08:00', '2027-03-15T09:00:00+08:00', '2027-06-06T20:00:00+08:00', '2027-12-31T23:30:00+08:00', '2028-02-29T00:30:00+08:00', '2027-10-04T07:00:00+08:00']) {
  test(`the club looks busy on ${day}`, async () => {
    try {
      const { db, ok, ids } = await openDemo(day);
      const c = (await ok('coach', 'GET', '/rest/v1/clubs?select=id'))[0].id;
      const today = (await db.query("select ((now() at time zone 'Asia/Manila')::date)::text as d")).rows[0].d;
      const sessions = await ok('coach', 'GET', `/rest/v1/sessions?select=id&session_date=eq.${today}&status=eq.scheduled`);
      assert.ok(sessions.length >= 2, 'training to take attendance for');
      const board = { p_club_id: c, p_year: Number(today.slice(0, 4)) };
      const best = await ok('coach', 'POST', '/rest/v1/rpc/season_attendance_leaderboard', board);
      assert.ok(best.length >= 3, 'attendance leaderboard');
      const improved = await ok('swimmer', 'POST', '/rest/v1/rpc/season_improvement_leaderboard', board);
      assert.ok(improved.length >= 3, 'most improved leaderboard');
      const news = await ok('swimmer', 'POST', '/rest/v1/rpc/club_new_bests', { p_club_id: c });
      assert.ok(news.length >= 3, 'new best times');
      const kids = await ok('parent', 'GET', `/rest/v1/parent_links?select=swimmer_id&parent_user_id=eq.${ids.parent}`);
      assert.equal(kids.length, 2);
      assert.deepEqual(await ok('parent', 'POST', '/rest/v1/rpc/children_to_agree'), []);
      const soon = (await db.query('select ($1::date + 60)::text as d', [today])).rows[0].d;
      const meets = await ok('parent', 'POST', '/rest/v1/rpc/swimmer_events', { p_swimmer_id: kids[0].swimmer_id, p_from: today, p_to: soon });
      assert.ok(meets.length >= 1, 'a meet to look forward to');
      await db.close();
    } finally {
      globalThis.Date = RealDate;
    }
  });
}

test('the training plan is for coaches only', async () => {
  for (const table of ['training_plan_days', 'training_plan_weeks', 'training_swum']) {
    const path = `/rest/v1/${table}?select=*&limit=5`;
    assert.ok((await demo.ok('coach', 'GET', path)).length > 0, table);
    for (const role of ['parent', 'swimmer']) {
      const r = await demo.call(role, 'GET', path);
      assert.ok(r.status >= 400 || r.body.length === 0, `${role} sees ${table}`);
    }
  }
  const [span] = await demo.ok('coach', 'POST', '/rest/v1/rpc/training_plan_span', { p_club_id: club });
  assert.ok(span.first_day < span.last_day);
});

test('reading: linked tables, filters, order and pages', async () => {
  const mine = await demo.ok('coach', 'GET', `/rest/v1/club_members?select=role,clubs(id,name,status)&user_id=eq.${demo.ids.coach}`);
  assert.deepEqual(mine, [{ role: 'head_coach', clubs: { id: club, name: 'Bluefin Swim Club', status: 'approved' } }]);
  const events = await demo.ok('coach', 'GET', '/rest/v1/events?select=*,event_groups(group_id),rest_days(id)&kind=eq.meet&order=start_date.desc.nullslast&limit=3');
  assert.equal(events.length, 3);
  assert.deepEqual(events[0].event_groups, []);
  assert.ok(events[0].start_date > events[1].start_date);
  const names = await demo.ok('coach', 'GET', '/rest/v1/swimmers?select=first_name&last_name=in.("Del Mar",Wavers)&order=first_name.asc');
  assert.deepEqual(names, [{ first_name: 'Ariel' }, { first_name: 'Dylan' }]);
  const either = await demo.ok('coach', 'GET', '/rest/v1/swimmers?select=first_name&or=(first_name.eq.Finn,and(first_name.eq.Coral,gender.eq.female))&order=first_name');
  assert.deepEqual(either.map((r) => r.first_name), ['Coral', 'Finn']);
  const named = await demo.ok('coach', 'GET', '/rest/v1/swimmers?select=id&nickname=not.is.null');
  assert.equal(named.length, 2);
  const page = await demo.ok('coach', 'GET', '/rest/v1/attendance?select=id&order=id&offset=1000&limit=5000');
  assert.equal(page.length, 1000, 'never more than 1,000 rows, like Supabase');
  const quote = await demo.ok('coach', 'GET', `/rest/v1/swimmers?select=id&first_name=eq.${encodeURIComponent("O'Neil\\")}`);
  assert.deepEqual(quote, []);
});

test('one row, and errors', async () => {
  const one = await demo.call('coach', 'GET', '/rest/v1/swimmers?select=first_name&first_name=eq.Finn', null, only);
  assert.deepEqual(one, { status: 200, body: { first_name: 'Finn' } });
  const none = await demo.call('coach', 'GET', '/rest/v1/swimmers?select=first_name&first_name=eq.Nobody', null, only);
  assert.equal(none.status, 406);
  assert.equal(none.body.code, 'PGRST116');
  assert.match(none.body.details, /0 rows/);
  assert.equal((await demo.call('coach', 'GET', '/rest/v1/swimmers?select=no_such_column')).body.code, '42703');
  assert.equal((await demo.call('coach', 'POST', '/rest/v1/rpc/no_such_function', {})).body.code, 'PGRST202');
});

test('writing, and changes show up for the family', async () => {
  const [coral] = await demo.ok('swimmer', 'GET', `/rest/v1/swimmers?select=id,current_group_id&user_id=eq.${demo.ids.swimmer}`);
  const made = await demo.call('coach', 'POST', '/rest/v1/groups?select=id,name', { club_id: club, name: "Masters' squad", level: 6, created_by: demo.ids.coach },
    { prefer: 'return=representation', ...only });
  assert.equal(made.body.name, "Masters' squad", JSON.stringify(made));
  await demo.ok('coach', 'PATCH', `/rest/v1/groups?id=eq.${made.body.id}`, { name: 'Masters' });
  assert.deepEqual(await demo.ok('coach', 'GET', `/rest/v1/groups?select=name&id=eq.${made.body.id}`), [{ name: 'Masters' }]);
  const today = (await demo.db.query("select ((now() at time zone 'Asia/Manila')::date)::text as d")).rows[0].d;
  const [s] = await demo.ok('coach', 'GET', `/rest/v1/sessions?select=id&group_id=eq.${coral.current_group_id}&session_date=eq.${today}`);
  await demo.ok('coach', 'POST', '/rest/v1/rpc/save_attendance', { p_session_id: s.id, p_marks: [{ swimmer_id: coral.id, status: 'present' }] });
  const seen = await demo.ok('parent', 'POST', '/rest/v1/rpc/swimmer_attendance', { p_swimmer_id: coral.id, p_from: today, p_to: today });
  assert.equal(seen[0].status, 'present');
});

test('the privacy rules work here too', async () => {
  const [other] = await demo.ok('coach', 'GET', '/rest/v1/swimmers?select=id&first_name=eq.Reef');
  assert.deepEqual(await demo.ok('parent', 'GET', `/rest/v1/swim_results?select=id&swimmer_id=eq.${other.id}`), []);
  const r = await demo.call('parent', 'POST', '/rest/v1/groups', { club_id: club, name: 'Nope' });
  assert.equal(r.status, 403);
  const signedOut = await demo.call('nobody', 'GET', '/rest/v1/swimmers?select=id');
  assert.ok(signedOut.status >= 400 || signedOut.body.length === 0);
});
