# SwimHQ email templates

Paste each file into Supabase: **Authentication > Emails** (or Email Templates), pick the template, set the Subject, replace the body, Save.

| Supabase template | File | Subject |
|---|---|---|
| Confirm signup | confirm-signup.html | Confirm your SwimHQ account |
| Reset password | reset-password.html | Reset your SwimHQ password |
| Magic link | magic-link.html | Confirm your SwimHQ email |
| Change email address | change-email.html | Confirm your new SwimHQ email address |
| Invite user | invite-user.html | You're invited to SwimHQ |
| Reauthentication | reauthentication.html | Your SwimHQ verification code |

All share the same header (navy, logo) and footer (Privacy, Terms). The logo loads from https://swimhq.github.io/icons/Icon-192.png.

**Magic link** is used as SwimHQ's "Confirm your email" email (since 2026-12-20, when Supabase's own "Confirm email" switch was turned off so parents can sign in before confirming). Its link goes to `?token_hash=...&type=email`, which the app opens itself (lib/email_check.dart). **Confirm signup** is then no longer sent, but keep it in case the switch is turned back on.
