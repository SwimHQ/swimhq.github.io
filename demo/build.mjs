// Puts the demo together in build/web/demo. Run after both Flutter builds:
//   node demo/build.mjs <version> (see README.md)
import { cpSync, mkdirSync, readFileSync, writeFileSync, readdirSync, rmSync, existsSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { emptyDatabase, saveDatabase, legalVersions } from './database.mjs';

const here = (p) => new URL(p, import.meta.url);
const version = process.argv[2] ?? String(Date.now());
const out = here('../build/web/demo/');
if (!existsSync(here('../build/demo-app/index.html'))) throw new Error('Build the demo copy of the app first (see README.md)');

rmSync(out, { recursive: true, force: true });
mkdirSync(new URL('pglite/', out), { recursive: true });

// The start page and the pretend Supabase.
cpSync(here('page/'), out, { recursive: true });
cpSync(here('../branding/logo/swimhq-horizontal-on-dark.svg'), new URL('logo.svg', out));
cpSync(here('../assets/fonts/'), new URL('fonts/', out), { recursive: true });
const page = readFileSync(here('page/index.html'), 'utf8')
  .replaceAll('__VERSION__', version)
  .replace('__LEGAL__', JSON.stringify(legalVersions()));
writeFileSync(new URL('index.html', out), page);

// The app, with inside.js loaded before anything else in it.
cpSync(here('../build/demo-app/'), new URL('app/', out), { recursive: true });
rmSync(new URL('app/assets/packages/pdfrx', out), { recursive: true, force: true });
const app = readFileSync(here('../build/demo-app/index.html'), 'utf8');
const first = `<script src="../inside.js?v=${version}"></script>`;
const changed = app.replace(/(<base href="[^"]*">)/, `$1\n  <meta name="robots" content="noindex">\n  ${first}`);
if (!changed.includes(first)) throw new Error('web/index.html has no <base> line to put inside.js after');
writeFileSync(new URL('app/index.html', out), changed);

// Postgres for the browser.
const pglite = here('node_modules/@electric-sql/pglite/');
for (const f of readdirSync(new URL('dist/', pglite))) {
  if (f === 'index.js' || /^chunk-.*\.js$/.test(f)) cpSync(new URL('dist/' + f, pglite), new URL('pglite/' + f, out));
}
for (const f of ['pglite.wasm', 'initdb.wasm', 'pglite.data']) {
  writeFileSync(new URL(`pglite/${f}.gz`, out), gzipSync(readFileSync(new URL('dist/' + f, pglite)), { level: 9 }));
}
cpSync(new URL('LICENSE', pglite), new URL('pglite/LICENSE', out));

// The database, ready to open.
const saved = await saveDatabase(await emptyDatabase());
writeFileSync(new URL('database.tar.gz', out), Buffer.from(await saved.arrayBuffer()));
console.log(`Demo ${version} is in build/web/demo`);
process.exit(0);
