# Nightly attendance copy to Google Sheets

> **ARCHIVED (7 Dec 2026).** Switched off for now. The workflow in the
> private SwimHQ/swimhq-backups repo is disabled, and the Google Sheet
> tabs were deleted because one tab per group per month was too cluttered.
> The code is kept here so it can be turned back on later (for example as
> a separate SwimHQ file, or the current month only). To turn it back on:
> swimhq-backups > Actions > "attendance-sheet" > Enable workflow.

Every night at 2:30 AM Manila, a GitHub Actions workflow copies the club's
attendance from SwimHQ into a Google Sheet: one tab per group per month,
named like `DECEMBER 2026 Varsity (SwimHQ)`, laid out like the old paper
sheets (names down the side, days 1-31 across, a TOTAL column and row).

- The app is the master. The `(SwimHQ)` tabs are rewritten every night,
  so fix marks in the app, not in the sheet.
- Tabs without `(SwimHQ)` in the name are never read or changed.
- Nightly runs refresh this month and last month (coaches can edit marks
  for 7 days). Run it by hand with `year` to fill January to now.
- Marks: P Present, C Competition, L Late, E Early-Up, DNF, A Absent,
  EX Excused, blank = not marked. Two sessions on one day show as `P/L`.
  Grey columns = no training that day. TOTAL uses the app's points
  (Present/Competition 1, Late/Early-Up/DNF 0.5).

## Where things live

- This folder (public repo): the script. No secrets, no names.
- `workflow.yml`: copied into the PRIVATE repo `SwimHQ/swimhq-backups` as
  `.github/workflows/attendance-sheet.yml`. Its secrets live there.

## Secrets (in swimhq-backups > Settings > Secrets and variables > Actions)

| Name | What |
| --- | --- |
| `SUPABASE_DB_URL` | already there for the nightly backup |
| `GOOGLE_SERVICE_ACCOUNT` | the whole JSON key of a Google Cloud service account with the Google Sheets API turned on |
| `SHEET_ID` | the id in the sheet link: `docs.google.com/spreadsheets/d/<SHEET_ID>/edit` |
| `CLUB_NAME` | the club's name exactly as in the app |

Share the Google Sheet with the service account's email (ends in
`iam.gserviceaccount.com`) as **Editor**.

## Test locally

```
pip install -r requirements.txt
SUPABASE_DB_URL=... GOOGLE_SERVICE_ACCOUNT="$(cat key.json)" SHEET_ID=... \
CLUB_NAME="Xavier School Swim Club" python attendance_to_sheet.py
```
