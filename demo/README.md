# The SwimHQ demo

**https://swimhq.github.io/demo/** lets anyone try SwimHQ as a coach, a
parent or a swimmer in a made-up club, without signing up.

## How it works

- It is the real app, built a second time, so new screens show up in the demo
  by themselves the next time the website is published.
- It never talks to Supabase. The database runs **inside the visitor's
  browser** ([PGlite](https://pglite.dev), which is Postgres for browsers), built from the
  same files in `supabase/migrations/` as the real one.
- Each visitor has their own copy. Nothing they do is sent anywhere, and
  reloading the page starts it fresh.
- Every person in it is invented. **Never put real names in `seed.sql`.**
- Not in the demo: signing in, emails, phone notifications, deleting your
  account.
- Season totals start again on January 1, so from January 1 to March 14 the
  demo club's calendar shows early December. The rest of the year it shows
  the real day.

## What's in this folder

| File | What it is |
| --- | --- |
| `page/index.html`, `demo.js` | The start page and the bar on top. |
| `page/seed.sql` | The made-up club. Change names, groups or meets here. |
| `page/backend.js` | Answers the app's requests the way Supabase does. |
| `page/worker.js` | Runs the database in the background. |
| `page/inside.js` | Connects the app to the demo, and keeps it apart from a real login. |
| `page/clock.js` | The demo club's calendar. |
| `build.mjs` | Puts it all into `build/web/demo`. |
| `test.mjs` | Checks that run on every pull request. |

## When the "Demo" check fails

A new database update probably changed something the demo uses:

- *could not run ...sql*: the update needs something PGlite or
  `supabase/tests/supabase_stub.sql` doesn't have.
- an error from `seed.sql`: a table it fills has changed. Update `seed.sql`.
- *The demo does not know the filter ...* or *No link between ...*: teach it to
  `page/backend.js`.

## Try it on your own computer

```
flutter build web --release
flutter build web --release --output build/demo-app --base-href /demo/app/ \
  --dart-define=DEMO=true --dart-define=SUPABASE_URL=https://demo.swimhq.invalid \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=demo
cd demo && npm ci && npm test && npm run build && cd ..
python3 -m http.server -d build/web
```

Then open http://localhost:8000/demo/.
