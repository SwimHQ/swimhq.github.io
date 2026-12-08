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
   Switch **Verify JWT with legacy secret** OFF (SwimHQ uses the new
   publishable/secret keys, which aren't legacy JWTs).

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
   - Leave HTTP Headers as they are (no auth header needed).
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

## 5. The Android app (Firebase Cloud Messaging)

Websites use the steps above. The Android app gets its notifications
through Firebase instead, which needs these extra steps once:

1. **Add the Android app in Firebase.** In the
   [Firebase console](https://console.firebase.google.com), open the
   project, click **Add app > Android**, package name
   `com.swimhq.swimbase`, nickname SwimHQ, **Register app**. Skip the
   download and the other steps.
2. **Put four values in `env.json`** (the file you build the app with).
   In Firebase: the gear icon > **Project settings > General**, scroll to
   **Your apps** and click the SwimHQ Android app:
   - `FIREBASE_API_KEY`: shown at the top of the page as **Web API key**
     (starts with `AIza`)
   - `FIREBASE_APP_ID`: **App ID** (looks like `1:1234...:android:abcd...`)
   - `FIREBASE_SENDER_ID`: on the **Cloud Messaging** tab, **Sender ID**
   - `FIREBASE_PROJECT_ID`: **Project ID**

   See `env.example.json` for the layout. These are not passwords.
3. **Give send-push the Firebase key.** In Firebase: **Project settings >
   Service accounts > Generate new private key**. A JSON file downloads.
   Open it with a text editor and copy everything. In Supabase: **Edge
   Functions > Secrets > Add new secret**, name `FCM_SERVICE_ACCOUNT`,
   paste the whole file as the value, **Save**. This one IS a password:
   never post it anywhere else or put it on GitHub.
4. **Update send-push** with the newest
   `supabase/functions/send-push/index.ts` (copy raw file, paste over the
   code in Supabase's editor, **Deploy**).
5. Build the app again (see `docs/android-release.md`), open the bell,
   tap **Turn on** and allow notifications.

If phone notifications don't arrive, **Edge Functions > send-push >
Logs** says why (for example "FCM_SERVICE_ACCOUNT secret is not set").
