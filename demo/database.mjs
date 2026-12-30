// Makes the demo's empty database (tables and rules, no people) from the
// same files as the real one. Used by build.mjs and test.mjs.
import { PGlite } from '@electric-sql/pglite';
import { readFileSync, readdirSync } from 'node:fs';

const supabase = new URL('../supabase/', import.meta.url);

export async function emptyDatabase() {
  const db = await PGlite.create();
  // Keeps the saved copy small.
  await db.exec('set wal_recycle = off');
  await db.exec(readFileSync(new URL('tests/supabase_stub.sql', supabase), 'utf8'));
  const files = readdirSync(new URL('migrations/', supabase)).filter((f) => f.endsWith('.sql')).sort();
  for (const f of files) {
    try {
      await db.exec(readFileSync(new URL('migrations/' + f, supabase), 'utf8'));
    } catch (e) {
      throw new Error(`The demo database could not run ${f}: ${e.message}`);
    }
  }
  return db;
}

/** The database as one compressed file, without its old change log. */
export async function saveDatabase(db) {
  for (const sql of ['vacuum', 'checkpoint', 'select pg_switch_wal()', 'checkpoint', 'select pg_switch_wal()', 'checkpoint']) {
    await db.exec(sql);
  }
  return db.dumpDataDir('gzip');
}

/** The policy versions the app asks people to accept, so the demo has them. */
export function legalVersions() {
  const dart = readFileSync(new URL('../lib/legal.dart', import.meta.url), 'utf8');
  const find = (name) => {
    const m = dart.match(new RegExp(`const ${name} = '([^']+)'`));
    if (!m) throw new Error(`${name} was not found in lib/legal.dart`);
    return m[1];
  };
  return { policy: find('privacyPolicyVersion'), terms: find('termsVersion') };
}
