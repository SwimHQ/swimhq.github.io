// A small stand-in for Supabase that runs inside the visitor's browser.
//
// The demo uses the real app and the real database updates (all of
// supabase/migrations), but the database is PGlite: Postgres running in
// the browser. This file turns the app's web requests into SQL the same way
// Supabase does (PostgREST), with the same privacy rules, and answers them.
// Nothing here is ever sent anywhere.

const MAX_ROWS = 1000; // the same limit Supabase uses

const ident = (s) => '"' + String(s).replace(/"/g, '""') + '"';
const lit = (v) => (v === null || v === undefined ? 'null' : "'" + String(v).replace(/'/g, "''") + "'");
// A backslash is an ordinary character in these (standard_conforming_strings).

/** Splits on commas that are not inside brackets or quotes. */
export function splitTop(text) {
  const out = [];
  let depth = 0;
  let quoted = false;
  let cur = '';
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) {
      cur += c;
      if (c === '\\') cur += text[++i] ?? '';
      else if (c === '"') quoted = false;
      continue;
    }
    if (c === '"') quoted = true;
    if (c === '(' || c === '{') depth++;
    if (c === ')' || c === '}') depth--;
    if (c === ',' && depth === 0) {
      out.push(cur);
      cur = '';
    } else cur += c;
  }
  if (cur !== '') out.push(cur);
  return out;
}

const unquote = (s) => (/^".*"$/s.test(s) ? s.slice(1, -1).replace(/\\(.)/gs, '$1') : s);

class ApiError extends Error {
  constructor(status, body) {
    super(body.message);
    this.status = status;
    this.body = body;
  }
}

/** One condition, such as eq.5, in.(a,b) or not.is.null. */
function condition(column, text) {
  const not = text.startsWith('not.');
  if (not) text = text.slice(4);
  const dot = text.indexOf('.');
  const op = text.slice(0, dot);
  const value = text.slice(dot + 1);
  const simple = { eq: '=', neq: '<>', gt: '>', gte: '>=', lt: '<', lte: '<=' };
  let sql;
  if (simple[op]) sql = `${column} ${simple[op]} ${lit(value)}`;
  else if (op === 'is') {
    if (!/^(null|true|false|unknown)$/i.test(value)) throw new ApiError(400, { message: 'bad "is" value' });
    sql = `${column} is ${value}`;
  } else if (op === 'in') {
    const list = splitTop(value.slice(1, -1)).map((v) => lit(unquote(v)));
    sql = list.length ? `${column} in (${list.join(',')})` : 'false';
  } else if (op === 'like' || op === 'ilike') sql = `${column} ${op} ${lit(value.replace(/\*/g, '%'))}`;
  else throw new ApiError(400, { message: `The demo does not know the filter "${op}"` });
  return not ? `not (${sql})` : sql;
}

/** or=(a.eq.1,and(b.is.null,c.gt.2)) */
function logic(alias, joiner, text) {
  const parts = splitTop(text.replace(/^\(|\)$/g, '')).map((p) => {
    const nested = p.match(/^(and|or)(\(.*\))$/s);
    if (nested) return logic(alias, nested[1], nested[2]);
    const dot = p.indexOf('.');
    return condition(`${alias}.${ident(p.slice(0, dot))}`, p.slice(dot + 1));
  });
  return '(' + parts.join(` ${joiner} `) + ')';
}

function orderBy(alias, text) {
  return splitTop(text)
    .map((p) => {
      const [col, ...mods] = p.split('.');
      let s = `${alias}.${ident(col)}`;
      if (mods.includes('desc')) s += ' desc';
      if (mods.includes('nullsfirst')) s += ' nulls first';
      if (mods.includes('nullslast')) s += ' nulls last';
      return s;
    })
    .join(', ');
}

const NOT_FILTERS = new Set(['select', 'order', 'limit', 'offset', 'on_conflict', 'columns']);

export class DemoBackend {
  /** db: a PGlite database with the migrations and the demo club in it. */
  constructor(db) {
    this.db = db;
    this.files = new Map(); // meet files uploaded during this visit
  }

  /** Reads the table links and functions once. */
  async start() {
    const links = await this.db.query(`
      select c.conrelid::regclass::text as from_table, c.confrelid::regclass::text as to_table,
        (select array_agg(a.attname::text order by k.n) from unnest(c.conkey) with ordinality k(num, n)
          join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.num) as from_cols,
        (select array_agg(a.attname::text order by k.n) from unnest(c.confkey) with ordinality k(num, n)
          join pg_attribute a on a.attrelid = c.confrelid and a.attnum = k.num) as to_cols
      from pg_constraint c where c.contype = 'f' and c.connamespace = 'public'::regnamespace`);
    this.links = links.rows;
    const fns = await this.db.query(`
      select p.proname as name, p.proretset as many, p.pronargdefaults as defaults,
        t.typtype as kind, t.typname as returns, p.pronargs as count,
        coalesce(p.proargnames, '{}')::text[] as arg_names,
        array(select format_type(x, null) from unnest(p.proargtypes) with ordinality u(x, n) order by n) as arg_types
      from pg_proc p join pg_type t on t.oid = p.prorettype
      where p.pronamespace = 'public'::regnamespace and t.typname <> 'trigger'`);
    this.functions = new Map();
    for (const f of fns.rows) {
      f.args = f.arg_types.map((type, i) => ({ name: f.arg_names[i], type }));
      if (!this.functions.has(f.name)) this.functions.set(f.name, []);
      this.functions.get(f.name).push(f);
    }
    const users = await this.db.query('select id, email, raw_user_meta_data as meta, created_at from auth.users');
    this.users = new Map(users.rows.map((u) => [u.id, u]));
  }

  /** What the app keeps about the signed-in person. */
  user(id) {
    const u = this.users.get(id);
    const when = new Date(u.created_at).toISOString();
    return {
      id, aud: 'authenticated', role: 'authenticated', email: u.email,
      email_confirmed_at: when, created_at: when, updated_at: when,
      app_metadata: { provider: 'email', providers: ['email'] },
      user_metadata: u.meta, identities: [],
    };
  }

  session(id) {
    const expires = Math.floor(Date.now() / 1000) + 10 * 365 * 86400;
    const part = (o) => btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    const token = [
      part({ alg: 'HS256', typ: 'JWT' }),
      part({ sub: id, role: 'authenticated', aud: 'authenticated', exp: expires }),
      'ZGVtbw',
    ].join('.');
    return {
      access_token: token, refresh_token: 'demo', token_type: 'bearer',
      expires_in: 10 * 365 * 86400, expires_at: expires, user: this.user(id),
    };
  }

  /**
   * Answers one request. req: {method, url, headers (lower case names),
   * body: text, bytes}. userId: who is signed in, or null.
   * Returns {status, headers, body}, where body is text or bytes.
   */
  async handle(req, userId) {
    const url = new URL(req.url);
    const json = (status, body, headers = {}) => ({
      status, headers: { 'content-type': 'application/json; charset=utf-8', ...headers },
      body: body === undefined ? '' : JSON.stringify(body),
    });
    try {
      const m = url.pathname.match(/^\/(rest|auth|storage|functions)\/v1\/(.*)$/);
      if (!m) return json(404, { message: 'Not found' });
      if (m[1] === 'auth') return this.#auth(req, m[2], userId, json);
      if (m[1] === 'storage') return await this.#storage(req, m[2], userId, json);
      if (m[1] === 'functions') return json(404, { message: 'Not part of the demo' });
      const r = m[2].startsWith('rpc/')
        ? await this.#rpc(req, url, decodeURIComponent(m[2].slice(4)), userId)
        : await this.#table(req, url, decodeURIComponent(m[2]), userId);
      if (r === null) return { status: 204, headers: {}, body: null };
      // The app asked for exactly one row (.single() or .maybeSingle()).
      if ((req.headers.accept ?? '').includes('vnd.pgrst.object') && Array.isArray(r)) {
        if (r.length !== 1) {
          return json(406, {
            code: 'PGRST116', message: 'Cannot coerce the result to a single JSON object',
            details: `The result contains ${r.length} rows`, hint: null,
          });
        }
        return json(200, r[0]);
      }
      return json(req.method === 'POST' && !m[2].startsWith('rpc/') ? 201 : 200, r);
    } catch (e) {
      if (e instanceof ApiError) return json(e.status, e.body);
      if (!e.code) return json(500, { message: e.message, code: null, details: null, hint: null });
      const status = { 42501: 403, 23505: 409, 23503: 409, '42P01': 404, 42883: 404 }[e.code] ?? 400;
      return json(status, { code: e.code, message: e.message, details: e.detail ?? null, hint: e.hint ?? null });
    }
  }

  /** Runs SQL as the signed-in person, so the privacy rules apply. */
  #as(userId, sql) {
    return this.db.transaction(async (tx) => {
      const claims = userId ? { sub: userId, role: 'authenticated', email: this.users.get(userId)?.email } : {};
      await tx.query(
        `select set_config('request.jwt.claims', $1, true), set_config('request.jwt.claim.sub', $2, true),
          set_config('timezone', 'UTC', true)`,
        [JSON.stringify(claims), userId ?? ''],
      );
      await tx.exec(`set local role ${userId ? 'authenticated' : 'anon'}`);
      return (await tx.query(sql)).rows;
    });
  }

  /** The columns of select=..., with linked tables as nested JSON. */
  #columns(table, alias, select) {
    let n = 0;
    return splitTop(select)
      .map((item) => {
        const nested = item.match(/^(?:(\w+):)?(\w+)(?:!(\w+))?\((.*)\)$/s);
        if (!nested) {
          if (item === '*') return `${alias}.*`;
          const [name, col] = item.includes(':') ? item.split(':') : [item, item];
          return `${alias}.${ident(col)} as ${ident(name)}`;
        }
        const [, as, other, , inner] = nested;
        const child = `${alias}_${n++}`;
        const join = (l, mine, theirs) => l[mine].map((c, i) => `${child}.${ident(l[theirs][i])} = ${alias}.${ident(c)}`).join(' and ');
        const one = this.links.find((l) => l.from_table === table && l.to_table === other);
        if (one) {
          return `(select to_json(z) from (select ${this.#columns(other, child, inner)} from ${ident(other)} ${child}
            where ${join(one, 'from_cols', 'to_cols')} limit 1) z) as ${ident(as ?? other)}`;
        }
        const many = this.links.find((l) => l.from_table === other && l.to_table === table);
        if (!many) throw new ApiError(400, { code: 'PGRST200', message: `No link between ${table} and ${other}` });
        return `(select coalesce(json_agg(z), '[]') from (select ${this.#columns(other, child, inner)} from ${ident(other)} ${child}
          where ${join(many, 'to_cols', 'from_cols')}) z) as ${ident(as ?? other)}`;
      })
      .join(', ');
  }

  #filters(alias, params) {
    const out = [];
    for (const [k, v] of params) {
      if (NOT_FILTERS.has(k)) continue;
      if (k === 'or' || k === 'and') out.push(logic(alias, k, v));
      else if (k.includes('.')) throw new ApiError(400, { message: 'The demo cannot filter on linked tables' });
      else out.push(condition(`${alias}.${ident(k)}`, v));
    }
    return out.length ? ' where ' + out.join(' and ') : '';
  }

  #paging(alias, req, params) {
    let limit = MAX_ROWS;
    let offset = Number(params.get('offset') ?? 0);
    if (params.has('limit')) limit = Math.min(limit, Number(params.get('limit')));
    const range = (req.headers.range ?? '').match(/^(\d+)-(\d*)$/);
    if (range) {
      offset = Number(range[1]);
      if (range[2]) limit = Math.min(limit, Number(range[2]) - offset + 1);
    }
    return (params.has('order') ? ' order by ' + orderBy(alias, params.get('order')) : '') +
      ` limit ${Math.max(0, limit | 0)} offset ${offset | 0}`;
  }

  async #table(req, url, table, userId) {
    const params = url.searchParams;
    const select = (params.get('select') ?? '*').replace(/\s+(?=(?:[^"]*"[^"]*")*[^"]*$)/g, '');
    if (req.method === 'GET' || req.method === 'HEAD') {
      const rows = await this.#as(userId, `select coalesce(json_agg(q), '[]') as j from (select ${this.#columns(table, 't', select)}
        from ${ident(table)} t${this.#filters('t', params)}${this.#paging('t', req, params)}) q`);
      return rows[0].j;
    }
    const prefer = req.headers.prefer ?? '';
    const back = prefer.includes('return=representation');
    let write;
    if (req.method === 'POST') {
      const body = JSON.parse(req.body);
      const items = Array.isArray(body) ? body : [body];
      if (!items.length) return back ? [] : null;
      const cols = [...new Set(items.flatMap(Object.keys))];
      const names = cols.map(ident).join(', ');
      write = `insert into ${ident(table)} as t (${names}) select ${names}
        from json_populate_recordset(null::${ident(table)}, ${lit(JSON.stringify(items))})`;
      if (prefer.includes('resolution=')) {
        let on = params.get('on_conflict');
        if (!on) {
          const key = await this.db.query(`select a.attname as c from pg_index i join pg_attribute a
            on a.attrelid = i.indrelid and a.attnum = any(i.indkey) where i.indrelid = ${lit(table)}::regclass and i.indisprimary`);
          on = key.rows.map((r) => r.c).join(',');
        }
        write += ` on conflict (${on.split(',').map(ident).join(', ')}) do ` + (prefer.includes('merge-duplicates')
          ? `update set ${cols.map((c) => `${ident(c)} = excluded.${ident(c)}`).join(', ')}` : 'nothing');
      }
    } else if (req.method === 'PATCH') {
      const body = JSON.parse(req.body);
      const cols = Object.keys(body);
      if (!cols.length) return back ? [] : null;
      write = `update ${ident(table)} as t set ${cols.map((c) => `${ident(c)} = new_values.${ident(c)}`).join(', ')}
        from json_populate_record(null::${ident(table)}, ${lit(JSON.stringify(body))}) as new_values${this.#filters('t', params)}`;
    } else if (req.method === 'DELETE') {
      write = `delete from ${ident(table)} as t${this.#filters('t', params)}`;
    } else throw new ApiError(405, { message: 'Not allowed' });
    if (!back) {
      await this.#as(userId, write);
      return null;
    }
    const rows = await this.#as(userId, `with t as (${write} returning t.*)
      select coalesce(json_agg(q), '[]') as j from (select ${this.#columns(table, 't', select)} from t) q`);
    return rows[0].j;
  }

  async #rpc(req, url, name, userId) {
    if (name === 'delete_my_account') throw new ApiError(400, { message: 'Accounts cannot be deleted in the demo.' });
    const args = req.method === 'GET' ? Object.fromEntries(url.searchParams) : (req.body && JSON.parse(req.body)) || {};
    const given = Object.keys(args);
    const fn = (this.functions.get(name) ?? []).find((f) =>
      given.every((g) => f.args.some((a) => a.name === g)) &&
      f.args.every((a, i) => given.includes(a.name) || i >= f.count - f.defaults));
    if (!fn) {
      throw new ApiError(404, {
        code: 'PGRST202', message: `Could not find the function public.${name}(${given.join(', ')}) in the schema cache`,
        details: null, hint: null,
      });
    }
    const used = fn.args.filter((a) => given.includes(a.name));
    const from = used.length
      ? `json_to_record(${lit(JSON.stringify(args))}) as a(${used.map((a) => `${ident(a.name)} ${a.type}`).join(', ')}), lateral `
      : '';
    const call = `public.${ident(name)}(${used.map((a) => `${ident(a.name)} := a.${ident(a.name)}`).join(', ')})`;
    if (fn.returns === 'void') {
      await this.#as(userId, `select from ${from}${call} f`);
      return null;
    }
    // A function that gives back rows (a table, or a whole table row).
    const composite = fn.kind === 'c' || fn.returns === 'record';
    if (!fn.many) {
      const rows = await this.#as(userId, `select to_json(f) as j from ${from}${call} f`);
      return rows[0]?.j ?? null;
    }
    const params = url.searchParams;
    const paging = req.method === 'GET' ? '' : this.#paging('f', req, params);
    const where = req.method === 'GET' ? '' : this.#filters('f', params);
    const rows = await this.#as(userId, `select coalesce(json_agg(q.j), '[]') as j
      from (select ${composite ? 'row_to_json(f)' : 'to_json(f)'} as j from ${from}${call} f${where}${paging}) q`);
    return rows[0].j;
  }

  #auth(req, path, userId, json) {
    if (path.startsWith('logout')) return { status: 204, headers: {}, body: null };
    if (!userId) return json(403, { code: 'demo', msg: 'Signing in is not part of the demo.' });
    if (path === 'user') {
      if (req.method === 'PUT') {
        const { data, password, email } = JSON.parse(req.body);
        if (password || email) return json(403, { code: 'demo', msg: 'Logins cannot be changed in the demo.' });
        const u = this.users.get(userId);
        u.meta = { ...u.meta, ...data };
      }
      return json(200, this.user(userId));
    }
    if (path.startsWith('token')) return json(200, this.session(userId));
    return json(403, { code: 'demo', msg: 'This is not part of the demo.' });
  }

  /** Meet files: kept in memory until the tab is closed. */
  async #storage(req, path, userId, json) {
    if (!userId) return json(403, { message: 'Not allowed' });
    const key = path.replace(/^object\//, '').replace(/^(sign|authenticated|public)\//, '').split('?')[0];
    if (path.startsWith('object/sign/')) {
      return this.files.has(key) ? json(200, { signedURL: `/object/sign/${key}?token=demo` }) : json(404, { message: 'Object not found' });
    }
    if (req.method === 'POST' || req.method === 'PUT') {
      this.files.set(key, { bytes: req.bytes, type: req.headers['content-type'] });
      return json(200, { Key: key, Id: crypto.randomUUID() });
    }
    if (req.method === 'DELETE') {
      for (const p of JSON.parse(req.body).prefixes ?? []) this.files.delete(`${key}/${p}`);
      return json(200, []);
    }
    return json(404, { message: 'Object not found' });
  }
}
