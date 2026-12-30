// The page around the demo: choosing who to be, and the bar on top.
import { demoOffset, setClock } from './clock.js';

const v = new URL(import.meta.url).search;
const $ = (id) => document.getElementById(id);
const offset = demoOffset();
let role = null;
let wanted = null;
let started = false;

// ---------- the database, in a worker ----------
const worker = new Worker('worker.js' + v, { type: 'module' });
const waiting = new Map();
let next = 0;
worker.onmessage = ({ data }) => {
  const w = waiting.get(data.id);
  waiting.delete(data.id);
  if ('error' in data) w.reject(new Error(data.error));
  else w.resolve(data.ok);
};
const ask = (what, args) => new Promise((resolve, reject) => {
  waiting.set(++next, { resolve, reject });
  worker.postMessage({ id: next, what, args });
});

// ---------- what the app inside can use (see inside.js) ----------
window.swimhqDemo = {
  address: 'https://demo.swimhq.invalid',
  storage: new Map(),
  setClock: (scope) => setClock(scope, offset),
  file: (path) => ask('file', { path }),
  async request(req) {
    // Signed out from Settings: back to "Who do you want to be?".
    if (req.url.includes('/auth/v1/logout')) setTimeout(showStart, 0);
    return ask('request', { req, role });
  },
};

function showStart() {
  role = wanted = null;
  $('frame').replaceChildren();
  document.body.classList.remove('playing', 'loading');
  $('start').focus();
}

async function become(who) {
  wanted = who;
  document.body.classList.add('loading');
  if (!started) return; // carries on when the database is ready
  const session = await ask('session', { role: who });
  if (wanted !== who) return; // tapped another one meanwhile
  role = who;
  const text = JSON.stringify(session);
  window.swimhqDemo.storage.set('sb-demo-auth-token', text);
  window.swimhqDemo.storage.set('flutter.sb-demo-auth-token', JSON.stringify(text));
  const app = document.createElement('iframe');
  app.title = `SwimHQ demo, seen as a ${who}`;
  app.src = 'app/' + v;
  app.addEventListener('load', () => {
    app.contentWindow.addEventListener('flutter-first-frame', () => document.body.classList.remove('loading'));
    app.focus();
  });
  $('frame').replaceChildren(app);
  document.body.classList.add('playing');
  for (const b of document.querySelectorAll('[data-role]')) b.setAttribute('aria-pressed', String(b.dataset.role === who));
}

for (const b of document.querySelectorAll('[data-role]')) {
  b.addEventListener('click', () => {
    if (b.dataset.role !== role) become(b.dataset.role);
  });
}
$('over').addEventListener('click', () => location.reload());
if (offset) $('december').hidden = false;

worker.onerror = () => failed();
function failed(e) {
  console.error(e);
  document.body.classList.remove('loading', 'playing');
  $('problem').hidden = false;
}

ask('start', { offset, legal: window.SWIMHQ_LEGAL }).then(() => {
  started = true;
  if (wanted) return become(wanted);
}).catch(failed);
