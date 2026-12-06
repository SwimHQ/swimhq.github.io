#!/usr/bin/env python3
"""Builds check_which_updates_ran.sql.

How it works: apply every migration to a throwaway local database
(supabase/tests/run_tests.sh does this; or see the steps at the bottom),
then run:
    python3 supabase/checks/make_check_query.py <local_db_name>
It lists, for every migration file, the functions, tables, columns,
indexes, policies, triggers, constraints and types it creates, keeps only
the ones that still exist after all migrations, and writes one read-only
query that checks each of them in the live database.

For each function, the newest file whose text contains the function's
exact body "owns" that body: the check compares a fingerprint (md5 of the
body with all spaces removed), so a file that was edited after it was run
shows up as not run. Older files that also create the function only check
that a function with that name exists.
"""
import glob, os, re, subprocess, sys, hashlib

DB = sys.argv[1] if len(sys.argv) > 1 else "full"
HERE = os.path.dirname(os.path.abspath(__file__))
MIG = os.path.join(HERE, "..", "migrations")
OUT = os.path.join(HERE, "check_which_updates_ran.sql")

def q(sql):
    r = subprocess.run(["psql", "-X", "-At", "-F", "\t", "-d", DB, "-c", sql],
                       check=True, capture_output=True, text=True)
    return [l.split("\t") for l in r.stdout.splitlines() if l]

def nows(s):
    return re.sub(r"\s", "", s)

NAME = r'((?:"?[a-z_][a-z0-9_]*"?\.)?"?[a-z_][a-z0-9_]*"?)'
def split_name(n):
    n = n.replace('"', '')
    return n.split(".", 1) if "." in n else ("public", n)

def strip_bodies(sql):
    return re.sub(r"\$([a-z_]*)\$.*?\$\1\$", "''", sql, flags=re.S | re.I)

def strip_comments(sql):
    return re.sub(r"--[^\n]*", "", sql)

files = sorted(glob.glob(os.path.join(MIG, "*.sql")))
texts = {os.path.basename(f): open(f).read() for f in files}
names = list(texts)

# What exists after all migrations.
funcs = q("""select n.nspname, p.proname, md5(regexp_replace(p.prosrc, '\\s', '', 'g')),
                    regexp_replace(p.prosrc, '\\s', '', 'g')
               from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname in ('public', 'auth')""")
db_tables = {tuple(r) for r in q("""select n.nspname, c.relname from pg_class c
    join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public'""")}
db_cols = {tuple(r) for r in q("""select table_schema, table_name, column_name
    from information_schema.columns where table_schema = 'public'""")}
db_types = {tuple(r) for r in q("""select n.nspname, t.typname from pg_type t
    join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public'""")}
db_pols = {tuple(r) for r in q("select schemaname, tablename, policyname from pg_policies")}
db_trigs = {tuple(r) for r in q("""select n.nspname, c.relname, t.tgname from pg_trigger t
    join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
    where not t.tgisinternal""")}
db_cons = {tuple(r) for r in q("""select n.nspname, c.relname, k.conname from pg_constraint k
    join pg_class c on c.oid = k.conrelid join pg_namespace n on n.oid = c.relnamespace""")}

checks = {n: [] for n in names}
def add(f, *row):
    if row not in checks[f]:
        checks[f].append(row)

clean = {n: strip_comments(t) for n, t in texts.items()}
flat = {n: nows(t.lower()) for n, t in texts.items()}

# Function bodies: newest file containing the exact body owns it.
owned = set()
for sch, name, h, body in funcs:
    if len(body) < 20:
        continue
    owners = [n for n in names if body.lower() in flat[n]
              and re.search(r"function\s+(public\.)?%s\s*\(" % re.escape(name), clean[n], re.I)]
    if owners:
        add(owners[-1], "function_body", sch, name, h)
        owned.add((owners[-1], name))

for n in names:
    t = strip_bodies(clean[n])
    for m in re.finditer(r"create\s+(?:or\s+replace\s+)?function\s+" + NAME, clean[n], re.I):
        sch, obj = split_name(m.group(1).lower())
        if (n, obj) not in owned and any(f[0] == sch and f[1] == obj for f in funcs):
            add(n, "function", sch, obj, None)
    for m in re.finditer(r"create\s+table\s+(?:if\s+not\s+exists\s+)?" + NAME, t, re.I):
        sch, obj = split_name(m.group(1).lower())
        if (sch, obj) in db_tables:
            add(n, "table", sch, obj, None)
    for m in re.finditer(r"create\s+(?:or\s+replace\s+)?view\s+" + NAME, t, re.I):
        sch, obj = split_name(m.group(1).lower())
        if (sch, obj) in db_tables:
            add(n, "view", sch, obj, None)
    for m in re.finditer(r"create\s+type\s+" + NAME, t, re.I):
        sch, obj = split_name(m.group(1).lower())
        if (sch, obj) in db_types:
            add(n, "type", sch, obj, None)
    for m in re.finditer(r"create\s+(?:unique\s+)?index\s+(?:if\s+not\s+exists\s+)?" + NAME, t, re.I):
        sch, obj = split_name(m.group(1).lower())
        if (sch, obj) in db_tables:
            add(n, "index", sch, obj, None)
    for stmt in t.split(";"):
        m = re.search(r"alter\s+table\s+(?:if\s+exists\s+)?(?:only\s+)?" + NAME, stmt, re.I)
        if m:
            sch, tbl = split_name(m.group(1).lower())
            for c in re.finditer(r"add\s+column\s+(?:if\s+not\s+exists\s+)?\"?([a-z_][a-z0-9_]*)", stmt, re.I):
                if (sch, tbl, c.group(1).lower()) in db_cols:
                    add(n, "column", sch, tbl, c.group(1).lower())
            for c in re.finditer(r"add\s+constraint\s+\"?([a-z_][a-z0-9_]*)", stmt, re.I):
                if (sch, tbl, c.group(1).lower()) in db_cons:
                    add(n, "constraint", sch, tbl, c.group(1).lower())
        m = re.search(r"create\s+policy\s+\"([^\"]+)\"\s+on\s+" + NAME, stmt, re.I)
        if m:
            sch, tbl = split_name(m.group(2).lower())
            if (sch, tbl, m.group(1)) in db_pols:
                add(n, "policy", sch, tbl, m.group(1))
        m = re.search(r"create\s+(?:constraint\s+)?trigger\s+\"?([a-z_][a-z0-9_]*)\"?.*?\son\s+" + NAME, stmt, re.I | re.S)
        if m:
            sch, tbl = split_name(m.group(2).lower())
            if (sch, tbl, m.group(1).lower()) in db_trigs:
                add(n, "trigger", sch, tbl, m.group(1).lower())

# Files that only change access rights or schedule a job.
EXTRA = {
    "20261126000004_table_access.sql": [
        ("privilege", "public", "groups", "INSERT"),
        ("privilege", "public", "swimmers", "INSERT"),
        ("privilege", "public", "club_members", "DELETE"),
    ],
    "20261126000006_daily_moves.sql": [("cron_job", "cron", "apply-scheduled-moves", None)],
    "20261129000039_hide_move_history_from_families.sql": [
        ("no_privilege", "public", "family_group_history", "SELECT"),
    ],
}
for n, extra in EXTRA.items():
    for row in extra:
        add(n, *row)

def lit(v):
    return "null" if v is None else "'" + str(v).replace("'", "''") + "'"

rows = []
for n in names:
    label = n.split("_", 1)[1]  # file name without the date number
    if not checks[n]:
        print("WARNING: nothing to check for", n, file=sys.stderr)
    for kind, sch, obj, detail in checks[n]:
        rows.append("  (%s, %s, %s, %s, %s, %s)" % (lit(n[:14]), lit(label), lit(kind), lit(sch), lit(obj), lit(detail)))

sql = """-- Which database updates have been run?
-- READ-ONLY: this only looks, it changes nothing. Safe to run any time.
-- Paste into Supabase > SQL Editor > New query > Run.
-- One row per file in supabase/migrations:
--   already_run = true  -> that update is in your database, nothing to do.
--   already_run = false -> run that file (oldest first), then run this check again.
--   missing     -> what the check could not find (or "old version" if the file
--                  was changed after you ran it).
-- Made by supabase/checks/make_check_query.py (do not edit by hand).
with checks(file_no, file_ends_with, kind, sch, obj, detail) as (values
%s
),
results as (
  select c.*,
    case c.kind
      when 'table' then to_regclass(quote_ident(c.sch) || '.' || quote_ident(c.obj)) is not null
      when 'view' then to_regclass(quote_ident(c.sch) || '.' || quote_ident(c.obj)) is not null
      when 'index' then to_regclass(quote_ident(c.sch) || '.' || quote_ident(c.obj)) is not null
      when 'type' then exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace
                                where n.nspname = c.sch and t.typname = c.obj)
      when 'column' then exists (select 1 from information_schema.columns
                                  where table_schema = c.sch and table_name = c.obj and column_name = c.detail)
      when 'function' then exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                                    where n.nspname = c.sch and p.proname = c.obj)
      when 'function_body' then exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                                    where n.nspname = c.sch and p.proname = c.obj
                                      and md5(regexp_replace(p.prosrc, '\\s', '', 'g')) = c.detail)
      when 'policy' then exists (select 1 from pg_policies
                                  where schemaname = c.sch and tablename = c.obj and policyname = c.detail)
      when 'trigger' then exists (select 1 from pg_trigger t join pg_class r on r.oid = t.tgrelid
                                    join pg_namespace n on n.oid = r.relnamespace
                                   where n.nspname = c.sch and r.relname = c.obj and t.tgname = c.detail)
      when 'constraint' then exists (select 1 from pg_constraint k join pg_class r on r.oid = k.conrelid
                                       join pg_namespace n on n.oid = r.relnamespace
                                      where n.nspname = c.sch and r.relname = c.obj and k.conname = c.detail)
      when 'privilege' then has_table_privilege('authenticated', quote_ident(c.sch) || '.' || quote_ident(c.obj), c.detail)
      when 'no_privilege' then not has_table_privilege('authenticated', quote_ident(c.sch) || '.' || quote_ident(c.obj), c.detail)
      when 'cron_job' then case when to_regclass('cron.job') is null then false
                                else coalesce(array_length(xpath('/table/row', query_to_xml(
                                       format('select 1 from cron.job where jobname = %%L', c.obj),
                                       false, false, '')), 1), 0) > 0 end
    end as ok
  from checks c
)
select row_number() over (order by file_no, file_ends_with) as nr,
       file_ends_with,
       bool_and(ok) as already_run,
       string_agg(case when not ok then
                    case when kind = 'function_body'
                         then 'function ' || obj || case when exists (
                                select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                                 where n.nspname = sch and p.proname = obj)
                              then ' (old version)' else '' end
                         when kind = 'privilege' then 'access rights on ' || obj
                         when kind = 'no_privilege' then 'families can still read ' || obj
                         when kind = 'cron_job' then 'hourly job ' || obj || ' (needs pg_cron turned on)'
                         else kind || ' ' || obj || coalesce(' ' || detail, '') end
                  end, ', ') as missing
  from results
 group by file_no, file_ends_with
 order by file_no, file_ends_with;
""" % ",\n".join(rows)
open(OUT, "w").write(sql)
print("wrote", OUT, "with", len(rows), "checks for", len(names), "files")
for n in names:
    print(len(checks[n]), n)
