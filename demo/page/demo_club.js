// Fills an empty demo database with the made-up club (seed.sql).
export async function addDemoClub(db, seedSql, { policy, terms }) {
  await db.query("select set_config('demo.policy', $1, false), set_config('demo.terms', $2, false)", [policy, terms]);
  await db.exec(seedSql);
}

/** Who a visitor can be. The ids come from seed.sql: md5 of "demo <word>". */
export const PEOPLE = {
  coach: { word: 'coach1', name: 'Marina Delgado' },
  parent: { word: 'parent', name: 'Sam Aquino' },
  swimmer: { word: 'user41', name: 'Coral Aquino' },
};

export async function personId(db, role) {
  const r = await db.query('select md5($1)::uuid::text as id', ['demo ' + PEOPLE[role].word]);
  return r.rows[0].id;
}
