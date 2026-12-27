# Privacy law checklist: what only Miguel can do

The app and its pages (privacy policy, terms of use, club data terms,
delete-account page) now cover what the Data Privacy Act and the NPC ask a
privacy notice to say. Some duties can't be done in code. They are listed
here in order of importance.

## An honest note on liability

- No policy or terms page can fully remove your liability under the Data
  Privacy Act. Philippine law voids waivers of liability for fraud, bad
  faith and gross negligence (Civil Code Articles 1171 and 1172), and
  penalties under the Act (for example Section 26, access due to
  negligence, and Section 30, hiding a breach) apply regardless of what the
  terms say.
- What the new terms *do*: limit liability for ordinary, indirect and
  outside-your-control losses "to the extent allowed by law"; make clubs
  responsible for having consent for the data they enter; and show that
  SwimHQ is a processor for club records.
- What actually protects you: (1) reasonable security that is kept up and
  written down, (2) following the NPC steps below, especially the 72-hour
  breach notice, and (3) a short review by a Philippine lawyer.

## To do

1. **Designate yourself as Data Protection Officer (DPO).** Write a one-page
   signed letter "I, Miguel ..., designate myself as Data Protection
   Officer of SwimHQ" and keep it. The policy already lists the DPO email.
2. **Confirm the details shown in the policy**: contact email
   (swimhq.projectz@gmail.com), your name or business name and an address
   you are happy to publish, age 13 for own logins, 30-day replies, and
   that the Supabase project's region is Japan (Supabase > Project
   Settings > General).
3. **Turn on 2-step verification** on GitHub, Supabase and the Gmail
   account. This is the single biggest protection against a breach.
4. **Register with the NPC** (NPC Circular 2022-04, free, online at
   https://privacy.gov.ph/). It is mandatory once SwimHQ processes
   sensitive personal information (birthdays count) of 1,000 or more
   people, and may be required earlier because the processing involves
   children. Registering early is allowed and looks good on Google Play
   and to schools.
5. **Privacy impact assessment (PIA)**: a short document listing what data
   SwimHQ has, the risks, and the safeguards. Because many users are
   children, do a child-focused one too (NPC 2024 advisory on
   child-oriented transparency). Claude can draft both from this repo.
6. **Ask a Philippine lawyer to review** privacy.html, terms.html and
   club-data-terms.html. Many lawyers do a fixed-fee review of app terms.
7. **Consider forming a business** (for example a One Person Corporation
   with the SEC) before charging clubs. A company, not you personally, is
   then the party in the terms, which limits personal exposure.
8. **Backup retention**: the private backup repo keeps old copies forever in
   its history. Plan to keep only recent backups (for example 30 days), then
   update the "How long we keep it" section of the policy.
9. **Keep the breach plan handy**: see docs/breach-response.md. File the
   NPC annual security incident report each year.
10. **Club consent**: clubs now promise, when they register, to get parents'
    consent. Parents who use the app agree once per child under 18; see who
    did in Supabase > Table Editor > parent_consents. Parents without an
    account aren't covered by that. Give clubs a simple consent form to use (Claude can draft one).
11. **Deleting a club**: the app can't reach the PDFs coaches uploaded to
    its meets. The delete box shows the folder to remove by hand in
    Supabase > Storage > meet-files.
12. **Re-check this list** when you add a feature that collects new
    information (photos, payments, location, health), when you charge
    money, or before launching in another country.

## What the website uses (checked 27 December 2026)

Update these lists, `web/privacy.html` and `web/cookies.html` together.

**Analytics and tracking scripts:** none. No ads, no crash reporting.

**Cookies:** none set by SwimHQ, so no consent banner is needed. What the
browser remembers instead is listed in `web/cookies.html`.

**Outside services**

| Service | What it receives |
| --- | --- |
| Supabase (Japan) | Everything in the database, meet files, sign-ins with internet address and browser |
| GitHub Pages | The internet address of anyone who opens the site |
| GitHub (private backups) | A nightly copy of the database |
| Gmail | Email address, name and the link in account emails |
| Apple, Google, Mozilla push | The device's alerts address; alert contents pass through |
| Google Fonts | Internet address, only when a page needs a character Inter lacks (emoji, Chinese) |
| Google Sheets | A club's meets, only if the club sets up `tools/meet_sheet` |
| Google Calendar | An event's name, date and place, only when someone taps "Add to my calendar" |

Until 27 December 2026 every visit also fetched Flutter's drawing engine and
the Roboto font from Google. `--no-web-resources-cdn` in `deploy-web.yml` and
the Roboto entry in `pubspec.yaml` stop that; keep both.

**Images and fonts**

| What | Where it came from |
| --- | --- |
| SwimHQ logo, app icons, favicon | Redrawn by `branding/make_logo.py` from the picture in `branding/reference/` |
| Icons in the app | Google Material Icons (Apache 2.0) and Cupertino Icons (MIT) |
| Emoji | Google Noto Color Emoji (Open Font License) |
| Inter font | rsms/inter (Open Font License, `assets/fonts/OFL.txt`) |
| Club and school logos | Uploaded by each club, which promises it may use them (terms, section 3) |
| QR codes, graphs | Drawn by the app |

There are no photos, stock images or customer reviews in the app.

**Accessibility:** colours are tested in `test/brand_test.dart` (WCAG 2.2 AA).
Put links next to a tick box, never inside it, and give every icon button a
`tooltip`, so screen readers can tell them apart.
