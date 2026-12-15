# NogorCar — Supabase setup

Backend migrated from Firebase to Supabase:
Auth (GoTrue) + Postgres (schema.sql) + Edge Function `nogorcar-api`
(all old Cloud Functions callables, same action names/messages).
Firebase is now used only for FCM push. Hosting stays on Firebase Hosting.

## 1. Verify API keys (important)

Keys currently in the app (`lib/core/constants.dart`) were tested:
Auth `/auth/v1/health` responds, but PostgREST `/rest/v1/` returns **401**
for both the publishable and the secret key as copied. That usually means
the pasted keys belong to a different project than
`cqamonkypzwkhjrvjyni`, or the secret key was truncated when copied
(it ends with `Pe-`).

In THIS project (ref `cqamonkypzwkhjrvjyni`):
Dashboard → Project Settings → API → copy the Project URL, the
publishable key, and create/regenerate the **secret key**, then update:

- client: `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=...`
  (defaults in `constants.dart` are overridable) — or edit the defaults.
- Edge secrets (step 3) with the matching secret key.

Also rotate the secret key: it was pasted in chat.

## 2. Create tables

Supabase Dashboard → SQL Editor → paste `supabase/schema.sql` → Run.
Idempotent; creates all tables, RLS policies, indexes, realtime
publication entries, and the empty `config_public`/`config_private` rows.

## 3. Set Edge Function secrets

Dashboard → Edge Functions → Secrets (or `supabase secrets set`):

| Secret | Value |
|---|---|
| `SUPABASE_SECRET_KEY` | secret/service key from step 1 |
| `SUPABASE_PUBLISHABLE_KEY` | publishable key from step 1 |
| `GPS_SESSION_KEY` | base64 of 32 random bytes (a local one is in `functions/.secret.local`) |
| `CLOUDINARY_URL` | `cloudinary://<api_key>:<api_secret>@<cloud_name>` (local copy in `functions/.secret.local`) |
| `CRON_SECRET` | any long random string (cron guard) |
| `SETUP_TOKEN` | any long random string (one-time admin bootstrap) |
| `ADMIN_EMAIL` | optional, default `admin@nogorcar.app` |
| `ADMIN_USERNAME` | optional, default `mainuddin` |
| `FCM_PROJECT_ID` + `FCM_SERVICE_ACCOUNT_JSON` | optional — enables push; without them notices still work |

Generate random values in PowerShell:
`node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"`

## 4. Deploy the Edge Function

Option A — Supabase CLI (needs a personal access token, Dashboard →
Account → Access Tokens):

```powershell
npm i -g supabase
supabase link --project-ref cqamonkypzwkhjrvjyni
supabase functions deploy nogorcar-api
```

Option B — Dashboard → Edge Functions → Deploy a new function → upload
the `supabase/functions/nogorcar-api` folder (function name
`nogorcar-api`, verify_jwt = false — see `supabase/config.toml`).

## 5. Bootstrap the admin (once)

```powershell
$body = '{"action":"bootstrapAdmin","params":{"password":"<ADMIN_PASSWORD_MIN_12>"}}'
Invoke-RestMethod -Method Post `
  -Uri "https://cqamonkypzwkhjrvjyni.supabase.co/functions/v1/nogorcar-api" `
  -Headers @{"x-setup-token"="<SETUP_TOKEN>"; "Content-Type"="application/json"} `
  -Body $body
```

Admin login in the app: username `mainuddin` (or `ADMIN_USERNAME`),
password = the one above. Afterwards the admin can set prices/bKash
numbers in Admin Panel → Price & bKash (writes `config_public`).

## 6. Reminders cron (optional but recommended)

Uncomment the pg_cron block at the end of `schema.sql` (replace
`<PROJECT_REF>` and `<CRON_SECRET>`), or schedule the two actions from
the Dashboard. Without cron, subscriptions will not auto-expire and
7/3/1-day reminders will not be sent.

## Login identities

- Mobile + password: registration form; server maps the mobile to a
  synthetic GoTrue email (`<mobile>@mobile.nogorcar.app`).
- Email + password: `loginWithIdentity` / edge `loginUser {email}`.
  Registration with a real email is supported by the edge `registerUser`
  action (`email` param) when the UI adds that field.
- Lockout: 5 wrong attempts → 10 minutes (login_guards, server-side).
- Passwords are hashed/verified by GoTrue; the app never stores them.

## Legacy

`functions/` (Firebase Cloud Functions) and `firestore.rules` /
`firestore.indexes.json` are kept for reference only; `firebase.json`
now deploys Hosting only.
