# Turning on phone notifications (one-time setup)

The notification bell in SwimHQ works as soon as the SQL update is run.
Phone/computer pop-up notifications need three extra clicks-only steps in
Supabase. No Firebase, no keys to copy: the send-push function makes its
own keys the first time it runs.

## 1. Run the SQL update

1. Open the `supabase/migrations` folder on GitHub and click the file whose
   name ends in `notifications.sql`.
2. Click **Copy raw file** (the copy icon at the top right of the file).
3. In Supabase: **SQL Editor > New query**, paste, click **Run**.

## 2. Put the send-push function on Supabase

1. Open `supabase/functions/send-push/index.ts` on GitHub and click
   **Copy raw file**.
2. In Supabase: **Edge Functions > Deploy a new function > Via Editor**.
3. Name it exactly `send-push`.
4. Delete the sample code, paste, and click **Deploy function**.
   Leave "Verify JWT" switched on.

## 3. Make Supabase call it for each new notification

1. In Supabase: **Database > Webhooks** (in some dashboards it is under
   **Integrations > Database Webhooks**). If asked, click
   **Enable webhooks**.
2. **Create a new hook**:
   - Name: `send-push`
   - Table: `notifications`
   - Events: tick **Insert** only
   - Type: **Supabase Edge Functions**
   - Edge Function: `send-push`, method `POST`
   - Under HTTP Headers click **Add auth header with service key**
3. Click **Create webhook**.

## 4. Try it

1. Open SwimHQ as a swimmer or parent and tap the bell at the top.
2. Tap **Turn on** and allow notifications.
   - iPhone/iPad: first tap **Share > Add to Home Screen**, then open
     SwimHQ from the new icon. Apple only allows notifications that way.
3. As a coach (on another device or browser), cancel one of that
   swimmer's sessions. The notification should pop up within a few
   seconds.

If nothing pops up, the bell still shows it. In Supabase,
**Edge Functions > send-push > Logs** shows what went wrong.
