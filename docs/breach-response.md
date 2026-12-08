# What to do if SwimHQ's data leaks (breach response plan)

This is SwimHQ's personal data breach plan, written to follow the Data
Privacy Act (RA 10173) and NPC Circular 16-03. Keep it short and follow it
step by step. The breach response team is the Data Protection Officer
(Miguel) plus anyone he adds, such as a helper who knows Supabase.

## The clock

- **Hour 0** is when you have *reasonable belief* that personal data was
  seen, copied, changed or lost by someone who should not have it.
- **Within 72 hours**: notify the NPC and the affected people, if the
  notice rules below apply. You may not wait until the investigation is
  finished. If you need more time, ask the NPC for an extension in writing.
- **Within 5 days** of notifying: send the NPC a full report.

## Step 1. Stop it (first hours)

1. Write down the time you found out and what you saw. Start an entry in the
   incident log (below).
2. Change passwords: Supabase account, database password (then update the
   `SUPABASE_DB_URL` secret in the private backup repo), GitHub, Gmail.
3. If a key leaked, rotate it in Supabase (Project Settings > API) and
   update the app.
4. If needed, pause the project in Supabase or take the site offline.
5. Do not delete logs or evidence. Download the Supabase logs.

## Step 2. Work out what happened (first day)

- Which tables or people were affected? How many people? Any children?
- Was it sensitive information (birthdays/age, "Medical" excuses), or
  passwords, or information that could be used for identity fraud?
- Was the data encrypted, or is it now in public?
- Ask Claude to help read the logs and check database rules.

## Step 3. Do you have to notify? (Circular 16-03 Section 11)

You **must** notify the NPC and the affected people when **all three** are
true:

1. it involves sensitive personal information (SwimHQ has birthdays, so
   almost every real leak of swimmer records counts) or information that
   could enable identity fraud (such as passwords or email + birthday);
2. there is reason to believe someone unauthorised got it;
3. it is likely to cause a real risk of serious harm to the people affected.

When unsure, notify. Telling no one when you had to (concealment) is a
crime under Section 30 of the Act; a late or imperfect notice is far less
serious.

## Step 4. Notify

**NPC**: through the NPC's breach notification system (DBNMS) at
https://privacy.gov.ph/ (check the site for the current way). Include:

- what happened, when, and how it was found;
- the kinds of data and roughly how many people;
- what has been done and what will be done to fix it and prevent it again;
- the name and contact of the Data Protection Officer.

**Affected people** (and the clubs): email them, and post a notice in the
app. Use plain words. Template:

> Subject: Important: a security problem affected your SwimHQ information
>
> On [date] we found that [what happened]. The information involved was
> [list]. We have [what we did]. To protect yourself, please [change your
> password / watch for suspicious messages]. We have told the National
> Privacy Commission. If you have questions, email
> swimhq.projectz@gmail.com.
>
> SwimHQ Data Protection Officer

Also tell each affected club's head coach, since the club is the controller
for its swimmers' records.

## Step 5. Learn from it

- Fix the cause, then run the security checks again.
- Finish the incident log entry and the 5-day full report.

## Incident log (keep for every incident, even tiny ones)

Keep a private file (not in this public repo) with one entry per incident:

| Date found | What happened | Data and number of people | Notified NPC? (date) | Notified people? (date) | What was fixed |
|---|---|---|---|---|---|

Every year, the NPC asks for an **annual security incident report**
(a summary of all incidents, including ones that did not need a notice).
Check https://privacy.gov.ph/ each January for the deadline and form.
