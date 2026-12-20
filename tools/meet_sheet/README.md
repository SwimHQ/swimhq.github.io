# Meets to Google Sheets (one file per year, one tab per meet)

A Google Apps Script copies the club's meets from SwimHQ into Google
Sheets every 30 minutes (only meets that changed are rewritten):

- **One file per year**, named `SwimHQ Meets 2026 - <club>`. On 1 January
  the script makes a new file for the new year by itself. During January
  it keeps last year's file up to date too, for late splits.
- **One tab per meet**, named like `Dec 11 Batang Pinoy 2026`. Each tab has
  the meet's name, dates, venue and course on top, then one row per swim:
  session, swimmer, event ("Event 301 Boys 50m Freestyle 8-9"), heat, lane,
  seed time, splits, final time, +/- seed, and the split length.
- Only meets that have an uploaded meet program are copied, because that
  is where the swims come from.
- The app is the master. Tabs are rewritten on every run, so fix things in
  SwimHQ, not in the sheet. A meet renamed in the app keeps its tab.

It runs as a Google Apps Script in your own Google account, not with the
old attendance service account. Files a service account makes have no
storage in Drive, so it can't make the new file each year. Files made in
your account show up in your Drive like any other.

## Who owns it, and who can edit

- **The head coach should do the setup**, signed in to Google with the
  same email they registered in SwimHQ. Whoever sets the script up owns
  the yearly files (Google doesn't let a script hand files to someone
  else).
- Every coach of the club (head coach and assistant coaches, using the
  emails they registered in SwimHQ) is added as an **editor** of each
  yearly file, and gets Google's "shared with you" email. New coaches are
  added on the next run; coaches who leave the club are taken off. People
  you share the file with yourself are never removed.
- An email with no Google account behind it (for example some Yahoo
  addresses) can't be added; the script skips it and carries on.

## Setup (once, about 10 minutes)

1. Go to https://script.google.com and click **New project**. Name it
   `SwimHQ meets to Sheets`.
2. Delete what is in `Code.gs`. Paste the whole of `Code.gs` from this
   folder (on GitHub, use **Copy raw file**), then click **Save**.
3. Click **Project Settings** (the gear icon). Under **Script properties**,
   add these properties:
   | Property | Value |
   | --- | --- |
   | `SUPABASE_URL` | Supabase > Project Settings > API > Project URL |
   | `SUPABASE_SERVICE_KEY` | Supabase > Project Settings > API > `service_role` key (secret: keep it only here) |
   | `CLUB_ID` | your club's id (run `select id, name from clubs;` in the Supabase SQL Editor) |
   | `CLUB_NAME` | the name for the file, e.g. `Xavier School Swim Club` |
   | `FOLDER_ID` | optional: a Google Drive folder for the files (the id at the end of the folder's link) |
4. Go back to **Editor**, pick `installAutoCopy` in the function list at
   the top, and click **Run**. Google asks you to allow access to your
   Sheets, Drive and outside services: click **Allow**. This first run
   makes this year's file, and from then on it runs every 30 minutes.
5. To update the sheet right away at any time, run `syncMeets`.

## Notes

- The Supabase SQL files `meet_sheet_rows.sql` and `meet_sheet_coaches.sql` must be run first. Only the
  service key can read through it, not the app's users.
- The script never touches any other file.
