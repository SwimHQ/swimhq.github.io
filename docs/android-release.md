# Making the Android app for Google Play

These steps are done once, on your own computer. The app already targets
Android 16 (API 36) and asks for the internet permission.

## 1. Make your upload key (once)

The upload key proves that new versions come from you. Keep it forever:
if it is lost, Google can reset it, but it takes days.

1. Install [Android Studio](https://developer.android.com/studio). It
   includes Java, which has the `keytool` program.
2. Open a terminal and run (one line):

   ```
   keytool -genkey -v -keystore ~/swimhq-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

   It asks for a password and your name. Write the password down.
3. Make a file `android/key.properties` in your copy of the project with:

   ```
   storePassword=the password you chose
   keyPassword=the password you chose
   keyAlias=upload
   storeFile=/full/path/to/swimhq-upload.jks
   ```

4. Copy `swimhq-upload.jks` and the password somewhere safe (a password
   manager or a USB drive). **Never** upload them to GitHub. Both are
   already in `.gitignore`, so git ignores them.

Without `key.properties` the build still works, but it is signed with a
test key that Google Play refuses.

## 2. Build the app bundle

In the project folder, copy `env.example.json` to `env.json` and fill in
your Supabase address and publishable key (Supabase > Project Settings >
API), and the four Firebase values for notifications (see
`docs/push-notifications-setup.md`, section 5). `env.json` is in `.gitignore`. Then run:

```
flutter build appbundle --release --dart-define-from-file=env.json
```

The file to upload is `build/app/outputs/bundle/release/app-release.aab`.

## 3. Google Play Console

1. Make a developer account (US$25 once) at
   [play.google.com/console](https://play.google.com/console).
2. Create the app "SwimHQ". Turn on **Play App Signing** (the default).
3. Fill in the store listing, content rating, target audience and Data
   Safety form. The answers are in the pre-release audit doc.
4. Privacy policy URL: `https://swimhq.github.io/privacy.html`
5. Account deletion URL: `https://swimhq.github.io/delete-account.html`
6. Upload the `.aab` to a **closed test** track and invite at least 12
   testers. A new personal account must run that test for 14 days in a
   row before it can publish.

## Works on phones too

Hy-Tek results, Top Times and attendance sheet PDF uploads, club and
school logo pictures, Word and Excel (CSV) saving, and Save as PDF /
printing (meet report, school dashboard, race pace) work in the phone
app as well:

- PDFs are read on the phone itself (PDFium, the PDF reader inside
  Chrome), and put into lines the same way the website does
  (`lib/import/pdf_lines.dart`), so the results come out the same.
- Saving a file opens the phone's "Save to" screen (Downloads, Google
  Drive...). Printing opens the phone's print screen; pick "Save as PDF"
  as the printer to get a PDF.

## Not ready on phones yet

Email links (confirm, reset, invite) open the website, not the app.

Push notifications work on Android once the Firebase steps in
`docs/push-notifications-setup.md` (section 5) are done. iPhones need an
Apple developer account first.
