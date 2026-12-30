// Runs the demo's database away from the page, so the screens stay smooth.
import { setClock } from './clock.js';

const v = new URL(import.meta.url).search; // ?v=... the published version
let backend;
let ids;

async function unzipped(name, type) {
  const res = await fetch(name + v);
  if (!res.ok) throw new Error(`${name}: ${res.status}`);
  return new Response(res.body.pipeThrough(new DecompressionStream('gzip')), { headers: { 'content-type': type } });
}

async function start({ offset, legal }) {
  setClock(self, offset); // before the database starts, so it agrees
  const [{ PGlite }, { DemoBackend }, { addDemoClub, personId, PEOPLE }, wasm, initdb, files, saved, seed] = await Promise.all([
    import('./pglite/index.js' + v), import('./backend.js' + v), import('./demo_club.js' + v),
    unzipped('pglite/pglite.wasm.gz', 'application/wasm').then((r) => WebAssembly.compileStreaming(r)),
    unzipped('pglite/initdb.wasm.gz', 'application/wasm').then((r) => WebAssembly.compileStreaming(r)),
    unzipped('pglite/pglite.data.gz', 'application/octet-stream').then((r) => r.blob()),
    fetch('database.tar.gz' + v).then((r) => r.blob()),
    fetch('seed.sql' + v).then((r) => r.text()),
  ]);
  const db = await PGlite.create({ pgliteWasmModule: wasm, initdbWasmModule: initdb, fsBundle: files, loadDataDir: saved });
  await addDemoClub(db, seed, legal);
  backend = new DemoBackend(db);
  await backend.start();
  ids = {};
  for (const role of Object.keys(PEOPLE)) ids[role] = await personId(db, role);
}

const answers = {
  start,
  session: ({ role }) => backend.session(ids[role]),
  request: ({ req, role }) => backend.handle(req, ids[role]),
  file: ({ path }) => backend.files.get(path) ?? null,
};

self.onmessage = async ({ data: { id, what, args } }) => {
  try {
    self.postMessage({ id, ok: await answers[what](args) });
  } catch (e) {
    self.postMessage({ id, error: String(e?.message ?? e) });
  }
};
