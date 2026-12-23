# Turning on Apple Calendar for iPhones (one-time setup)

"Add to my calendar" works with Google Calendar straight away. iPhones and
iPads also need this small function before they can offer Apple Calendar.
No SQL and no keys.

1. Open `supabase/functions/calendar-file/index.ts` on GitHub and click
   **Copy raw file**.
2. In Supabase: **Edge Functions > Deploy a new function > Via Editor**.
3. Name it exactly `calendar-file`.
4. Delete the sample code, paste, and click **Deploy function**.
5. Open the function's settings and switch **Verify JWT with legacy
   secret** OFF. The Calendar app opens the link without signing in. The
   function reads nothing from the database.

To try it: on an iPhone, open SwimHQ, tap an event, then
**Add to my calendar > Apple Calendar**.
