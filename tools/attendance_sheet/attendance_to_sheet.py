"""Copy SwimHQ attendance into a Google Sheet, one tab per group per month.

Runs every night from a GitHub Actions workflow in the PRIVATE repo
SwimHQ/swimhq-backups (see workflow.yml next to this file). The app stays
the master copy: each tab this script makes is cleared and rewritten on
every run, so anything typed into those tabs by hand is replaced.
It never touches tabs it did not make (their names end in "(SwimHQ)").

Settings (all come from GitHub secrets / workflow inputs, never this file):
  SUPABASE_DB_URL        database connection string (read only here)
  GOOGLE_SERVICE_ACCOUNT the robot account's JSON key, pasted whole
  SHEET_ID               the long id in the sheet's link (.../d/<id>/edit)
  CLUB_NAME              which club to copy, e.g. "Xavier School Swim Club"
  MONTHS                 "auto" (this month + last month, the default),
                         "year" (January to now), or a list like
                         "2026-11,2026-12"
"""

import calendar
import datetime as dt
import json
import os
import sys
import time
from zoneinfo import ZoneInfo

MANILA = ZoneInfo("Asia/Manila")
TAB_SUFFIX = "(SwimHQ)"

# Same letters the paper sheets use, plus the extra app marks.
MARK = {
    "present": "P",
    "competition": "C",
    "late": "L",
    "early_up": "E",
    "dnf": "DNF",
    "absent": "A",
    "excused": "EX",
}
# Same points as attendance_points() in the database.
POINTS = {"present": 1, "competition": 1, "late": 0.5, "early_up": 0.5, "dnf": 0.5, "absent": 0}

LEGEND = "P Present · C Competition · L Late · E Early-Up · DNF · A Absent · EX Excused · blank = not marked"


# ---------- Which months ----------------------------------------------------

def months_to_copy(setting, today):
    setting = (setting or "auto").strip().lower()
    if setting == "auto":
        first = today.replace(day=1)
        prev = (first - dt.timedelta(days=1)).replace(day=1)
        return [(prev.year, prev.month), (today.year, today.month)]
    if setting == "year":
        return [(today.year, m) for m in range(1, today.month + 1)]
    out = []
    for part in setting.split(","):
        y, m = part.strip().split("-")
        out.append((int(y), int(m)))
    return out


# ---------- Reading the database --------------------------------------------

def read_month(cur, club_id, year, month):
    """Returns groups, sessions and marks for one month of one club."""
    start = dt.date(year, month, 1)
    end = dt.date(year, month, calendar.monthrange(year, month)[1])
    cur.execute(
        """select id, name from public.groups
           where club_id = %s and archived_at is null
           order by level, name""",
        (club_id,),
    )
    groups = cur.fetchall()
    cur.execute(
        """select id, group_id, session_date, start_time
           from public.sessions
           where club_id = %s and status = 'scheduled'
             and session_date between %s and %s
           order by session_date, start_time""",
        (club_id, start, end),
    )
    sessions = cur.fetchall()
    cur.execute(
        """select a.session_id, a.swimmer_id, a.status::text
           from public.attendance a
           join public.sessions s on s.id = a.session_id
           where a.club_id = %s and s.status = 'scheduled'
             and s.session_date between %s and %s""",
        (club_id, start, end),
    )
    marks = cur.fetchall()
    cur.execute(
        """select id, first_name, last_name, current_group_id, status::text
           from public.swimmers where club_id = %s""",
        (club_id,),
    )
    swimmers = cur.fetchall()
    return groups, sessions, marks, swimmers


# ---------- Building one tab ------------------------------------------------

def fmt_points(x):
    return int(x) if x == int(x) else x


def build_grid(club_name, group_id, group_name, year, month, sessions, marks, swimmers, include_current):
    """Returns (rows, session_days) for one group's month.

    rows is a list of lists ready to write; session_days is the set of
    day numbers that had at least one training session.
    """
    days = calendar.monthrange(year, month)[1]
    my_sessions = [s for s in sessions if s[1] == group_id]
    session_day = {s[0]: s[2].day for s in my_sessions}
    session_order = {s[0]: i for i, s in enumerate(my_sessions)}  # by date then time
    session_days = set(session_day.values())

    # mark per (swimmer, day), several sessions on one day joined with "/"
    per = {}
    for session_id, swimmer_id, status in marks:
        if session_id not in session_day:
            continue
        per.setdefault((swimmer_id, session_day[session_id]), []).append((session_order[session_id], status))

    who = {sw for (sw, _d) in per}
    if include_current:
        who |= {s[0] for s in swimmers if s[3] == group_id and s[4] == "active"}
    by_id = {s[0]: s for s in swimmers}
    people = sorted(
        (by_id[w] for w in who if w in by_id),
        key=lambda s: (s[2].strip().lower(), s[1].strip().lower()),
    )

    title = f"{club_name} · {group_name} · {calendar.month_name[month]} {year}"
    weekday_row = ["", ""] + [calendar.day_abbr[dt.date(year, month, d).weekday()][:2] for d in range(1, days + 1)] + [""]
    header = ["No.", "SWIMMER"] + list(range(1, days + 1)) + ["TOTAL"]
    rows = [[title], weekday_row, header]
    day_counts = [0] * (days + 1)
    for n, s in enumerate(people, start=1):
        line = [n, f"{s[2].strip()}, {s[1].strip()}"]
        total = 0
        for d in range(1, days + 1):
            got = sorted(per.get((s[0], d), []))
            line.append("/".join(MARK.get(st, st) for _o, st in got))
            for _o, st in got:
                total += POINTS.get(st, 0)
                if POINTS.get(st, 0) > 0:
                    day_counts[d] += 1
        line.append(fmt_points(total))
        rows.append(line)
    rows.append(["", "TOTAL"] + [day_counts[d] if d in session_days else "" for d in range(1, days + 1)] + [""])
    rows.append([])
    rows.append(["", LEGEND])
    stamp = dt.datetime.now(MANILA).strftime("%b %d, %Y %I:%M %p")
    rows.append(["", f"Copied from SwimHQ {stamp} (Manila). Edits typed here are replaced every night; change marks in the app."])
    return rows, session_days


def tab_name(group_name, year, month):
    return f"{calendar.month_name[month].upper()} {year} {group_name} {TAB_SUFFIX}"[:99]


# ---------- Writing to Google Sheets ----------------------------------------

def col_letter(n):
    s = ""
    while n:
        n, r = divmod(n - 1, 26)
        s = chr(65 + r) + s
    return s


def write_tab(book, name, rows, session_days, days, existing):
    """Clears and rewrites one tab the script owns."""
    import gspread  # noqa: F401  (imported here so tests can skip it)

    n_rows = max(len(rows) + 5, 40)
    n_cols = days + 3
    if name in existing:
        ws = existing[name]
        ws.clear()
        if ws.row_count < n_rows or ws.col_count < n_cols:
            ws.resize(rows=max(ws.row_count, n_rows), cols=max(ws.col_count, n_cols))
    else:
        ws = book.add_worksheet(title=name, rows=n_rows, cols=n_cols)
    pause()
    ws.update(rows, "A1", value_input_option="RAW")
    pause()

    sid = ws.id
    people = len(rows) - 7  # title, weekday, header ... total, blank, legend, stamp
    last_grid_row = 3 + people + 1  # through the TOTAL row
    grey = {"red": 0.93, "green": 0.93, "blue": 0.93}
    white = {"red": 1, "green": 1, "blue": 1}
    reqs = [
        # reset colours from an earlier run, then shade days with no training
        {"repeatCell": {"range": {"sheetId": sid, "startRowIndex": 0, "endRowIndex": n_rows, "startColumnIndex": 0, "endColumnIndex": n_cols},
                        "cell": {"userEnteredFormat": {"backgroundColor": white, "textFormat": {"bold": False}}},
                        "fields": "userEnteredFormat(backgroundColor,textFormat.bold)"}},
        {"repeatCell": {"range": {"sheetId": sid, "startRowIndex": 0, "endRowIndex": 1},
                        "cell": {"userEnteredFormat": {"textFormat": {"bold": True, "fontSize": 12}}},
                        "fields": "userEnteredFormat.textFormat"}},
        {"repeatCell": {"range": {"sheetId": sid, "startRowIndex": 2, "endRowIndex": 3},
                        "cell": {"userEnteredFormat": {"textFormat": {"bold": True}, "horizontalAlignment": "CENTER"}},
                        "fields": "userEnteredFormat(textFormat.bold,horizontalAlignment)"}},
        {"repeatCell": {"range": {"sheetId": sid, "startRowIndex": 1, "endRowIndex": last_grid_row, "startColumnIndex": 2, "endColumnIndex": n_cols},
                        "cell": {"userEnteredFormat": {"horizontalAlignment": "CENTER"}},
                        "fields": "userEnteredFormat.horizontalAlignment"}},
        {"repeatCell": {"range": {"sheetId": sid, "startRowIndex": last_grid_row - 1, "endRowIndex": last_grid_row},
                        "cell": {"userEnteredFormat": {"textFormat": {"bold": True}}},
                        "fields": "userEnteredFormat.textFormat.bold"}},
        {"updateSheetProperties": {"properties": {"sheetId": sid, "gridProperties": {"frozenRowCount": 3, "frozenColumnCount": 2}},
                                   "fields": "gridProperties(frozenRowCount,frozenColumnCount)"}},
        {"updateDimensionProperties": {"range": {"sheetId": sid, "dimension": "COLUMNS", "startIndex": 0, "endIndex": 1},
                                       "properties": {"pixelSize": 40}, "fields": "pixelSize"}},
        {"updateDimensionProperties": {"range": {"sheetId": sid, "dimension": "COLUMNS", "startIndex": 1, "endIndex": 2},
                                       "properties": {"pixelSize": 220}, "fields": "pixelSize"}},
        {"updateDimensionProperties": {"range": {"sheetId": sid, "dimension": "COLUMNS", "startIndex": 2, "endIndex": 2 + days},
                                       "properties": {"pixelSize": 34}, "fields": "pixelSize"}},
    ]
    for d in range(1, days + 1):
        if d not in session_days:
            reqs.append({"repeatCell": {"range": {"sheetId": sid, "startRowIndex": 1, "endRowIndex": last_grid_row,
                                                  "startColumnIndex": 1 + d, "endColumnIndex": 2 + d},
                                        "cell": {"userEnteredFormat": {"backgroundColor": grey}},
                                        "fields": "userEnteredFormat.backgroundColor"}})
    book.batch_update({"requests": reqs})
    pause()


def pause():
    # Google allows about 60 writes a minute; stay well under it.
    time.sleep(1.2)


# ---------- Main ------------------------------------------------------------

def main():
    import gspread
    import psycopg2

    need = ["SUPABASE_DB_URL", "GOOGLE_SERVICE_ACCOUNT", "SHEET_ID", "CLUB_NAME"]
    # Pasted secrets often end with a stray newline or space: drop it.
    for k in need + ["MONTHS"]:
        os.environ[k] = os.environ.get(k, "").strip()
    missing = [k for k in need if not os.environ[k]]
    if missing:
        sys.exit("Missing settings: " + ", ".join(missing) + ". Add them under Settings > Secrets and variables > Actions.")

    today = dt.datetime.now(MANILA).date()
    months = months_to_copy(os.environ.get("MONTHS"), today)

    conn = psycopg2.connect(os.environ["SUPABASE_DB_URL"])
    conn.set_session(readonly=True)
    cur = conn.cursor()
    club_name = os.environ["CLUB_NAME"].strip()
    cur.execute("select id, name from public.clubs where lower(trim(name)) = lower(%s)", (club_name,))
    clubs = cur.fetchall()
    if len(clubs) != 1:
        sys.exit(f'Found {len(clubs)} clubs named "{club_name}". Check the CLUB_NAME secret matches the club name in the app exactly.')
    club_id, club_name = clubs[0]

    try:
        key = json.loads(os.environ["GOOGLE_SERVICE_ACCOUNT"])
    except json.JSONDecodeError:
        sys.exit("GOOGLE_SERVICE_ACCOUNT is not valid JSON. Paste the whole key file, from { to }.")
    gc = gspread.service_account_from_dict(key)
    try:
        book = gc.open_by_key(os.environ["SHEET_ID"].strip())
    except gspread.exceptions.APIError as e:
        sys.exit(f"Could not open the sheet ({e}). Share it with {key.get('client_email')} as Editor.")
    existing = {ws.title: ws for ws in book.worksheets()}

    written = 0
    for year, month in months:
        groups, sessions, marks, swimmers = read_month(cur, club_id, year, month)
        include_current = (year, month) == (today.year, today.month)
        days = calendar.monthrange(year, month)[1]
        for group_id, group_name in groups:
            rows, session_days = build_grid(club_name, group_id, group_name, year, month,
                                            sessions, marks, swimmers, include_current)
            if len(rows) == 7 and not session_days:
                continue  # nobody and no sessions this month: no empty tab
            name = tab_name(group_name, year, month)
            write_tab(book, name, rows, session_days, days, existing)
            print(f"Wrote {name}: {len(rows) - 7} swimmers, {len(session_days)} training days")
            written += 1
    conn.close()
    print(f"Done. {written} tabs updated.")


if __name__ == "__main__":
    main()
