# ShaktiKram --- Sync & Reporting Setup

## 1. Overview

ShaktiKram is offline-first. The phone stores data in SQLite and synchronizes with local Supabase on the Windows laptop through Tailscale. FastAPI provides reports and exports. The laptop only needs to be running during synchronization or reporting; it does not need to stay on continuously.

Suggested routine: synchronize weekly, or whenever a fresh backup or report is needed.

## 2. Existing configuration

  Component                Address / location
  ------------------------ ---------------------------------------------
  Project root             `F:\Projects\ShaktiKram`
  FastAPI directory        `F:\Projects\ShaktiKram\backend\fastapi`
  Local Supabase API       `http://127.0.0.1:55431`
  Local PostgreSQL         `127.0.0.1:55432`
  Local FastAPI            `http://127.0.0.1:8000`
  Phone data server        `https://mutant.tail1ef231.ts.net`
  Phone reporting server   `https://mutant.tail1ef231.ts.net:8443`
  Private backups          `F:\Projects\ShaktiKram\private_db\backups`

Hosted Supabase is retained as a fallback, not as a second active synchronization destination. Do not switch between databases without a migration/reconciliation plan.

## 3. Laptop --- Start services

### Step 1: Start Docker Desktop

Open Docker Desktop and wait until its engine is running.

### Step 2: Start local Supabase

Open PowerShell:

``` powershell
cd F:\Projects\ShaktiKram
supabase start
supabase status
```

Run from the directory containing the project's `supabase/config.toml` if the root command cannot locate it. Confirm the API and database ports match the configuration above.

### Step 3: Connect Tailscale

Open Tailscale on the laptop and ensure it is connected to the same tailnet as the phone.

``` powershell
tailscale status
tailscale serve status
```

The existing HTTPS routes should persist. If they are missing, recreate them:

``` powershell
tailscale serve --bg --https=443 http://127.0.0.1:55431
tailscale serve --bg --https=8443 http://127.0.0.1:8000
tailscale serve status
```

Do not enable Tailscale Funnel; the services should remain private to the tailnet.

### Step 4: Start FastAPI (needed for reports and exports)

Open a separate PowerShell terminal:

``` powershell
cd F:\Projects\ShaktiKram\backend\fastapi
uvicorn app.main:app --reload
```

Use the existing Python environment containing the backend dependencies. Keep this terminal open while using reports. FastAPI is not required for ordinary Supabase data synchronization.

The existing FastAPI `.env` must point to local Supabase:

``` dotenv
SUPABASE_URL=http://127.0.0.1:55431
SUPABASE_PUBLISHABLE_KEY=<existing local Supabase publishable key>
DATABASE_URL=<existing local PostgreSQL connection URI>
```

Use `supabase status` to check the local configuration if necessary. Do not replace the local key with a hosted key, expose credentials, or commit `.env` files.

### Step 5: Check services

In another PowerShell terminal:

``` powershell
Invoke-RestMethod http://127.0.0.1:8000/api/v1/health
Invoke-RestMethod http://127.0.0.1:8000/api/v1/health/auth
Invoke-RestMethod https://mutant.tail1ef231.ts.net:8443/api/v1/health
Invoke-RestMethod https://mutant.tail1ef231.ts.net:8443/api/v1/health/auth
```

Health checks are useful diagnostics, but do not by themselves prove authenticated report exports work.

## 4. Phone --- Synchronize data

1.  Enable Wi-Fi or mobile data.
2.  Open Tailscale and connect to the same tailnet as the laptop. Both devices must be connected; they do not need to use the same Wi-Fi.
3.  Open ShaktiKram.
4.  Navigate to **Settings → Data & sync**.
5.  Confirm the server addresses if necessary:
    -   Data: `https://mutant.tail1ef231.ts.net`
    -   Reports: `https://mutant.tail1ef231.ts.net:8443`
6.  Check server connectivity and use **Check sign-in** if necessary.
7.  Initiate synchronization once and wait for it to finish. Automatic synchronization may already have started.
8.  Verify the latest sync time, pending changes and Sync issues screen. Ideally waiting, held, refused and conflicts should all be zero.
9.  Confirm recent records are still visible. If an issue appears, inspect its details before retrying or resolving it.

Do not clear app data, uninstall the app, reset the database or repeatedly retry rejected operations as a troubleshooting shortcut.

## 5. Reports and exports

With FastAPI running and Tailscale connected:

1.  Open Reports in ShaktiKram.
2.  Select the desired date range (monthly or yearly, as supported).
3.  Refresh the summary after synchronization.
4.  Open Export and choose Excel or PDF.
5.  Wait for the download to complete and open the exported file to verify it.
6.  Use the Backup section for backup exports or a phone database copy when needed.

Reports use server-side data; synchronize first to include recent phone entries. Live Excel/PDF/ZIP export testing was not independently confirmed at the close of the repair phase.

## 6. Backup and shutdown

Optional but recommended after important synchronization sessions:

``` powershell
cd F:\Projects\ShaktiKram
.\private_db\backup.ps1
```

Choose the local database option and verify the backup completed. This script backs up public schema/data/roles; it is not a complete Auth/Storage or phone backup. Keep private backups outside Git and retain the existing recovery copies.

When synchronization and exports are finished:

1.  Stop FastAPI using `Ctrl+C` in its terminal.
2.  Stop local Supabase gracefully:

``` powershell
cd F:\Projects\ShaktiKram
supabase stop
```

3.  Close Docker Desktop or shut down the laptop as desired.
4.  Disconnect Tailscale on the phone if it is no longer needed.
5.  Continue using ShaktiKram offline. New changes remain on the phone until the next successful sync.

Never use `supabase db reset` or `supabase stop --no-backup` as part of routine shutdown.

## 7. Troubleshooting

  ----------------------------------------------------------------------------------------------------------------------------
  Symptom                                 Check / action
  --------------------------------------- ------------------------------------------------------------------------------------
  Data server unreachable                 Docker, `supabase status`, both Tailscale connections, `tailscale serve status`

  Reports unreachable                     FastAPI terminal, port 8000, HTTPS route on 8443, health endpoints

  Sign-in rejected / HTTP 401             Check sign-in, verify local Supabase URL and matching key; do not clear phone data

  Reporting auth unavailable / HTTP 503   Check FastAPI `.env`, local Supabase availability and auth health endpoint

  Pending changes remain                  Wait for sync to finish; inspect Sync issues and connectivity

  Refused or conflicting change           Compare phone/server values; preserve wanted data; do not bulk discard

  Export incomplete                       Sync first, keep services connected until download completes, inspect FastAPI logs
  ----------------------------------------------------------------------------------------------------------------------------

## 8. Quick weekly checklist

-   [ ] Start Docker Desktop.
-   [ ] Run `supabase start` and `supabase status`.
-   [ ] Connect Tailscale on laptop and phone.
-   [ ] Check `tailscale serve status`.
-   [ ] Start FastAPI if reports are needed.
-   [ ] Synchronize from ShaktiKram and inspect Sync issues.
-   [ ] Generate reports/exports if needed.
-   [ ] Back up local database when appropriate.
-   [ ] Stop FastAPI and Supabase gracefully.

## 9. Verification status

Historical data recovery, database restoration and controlled synchronization were completed in the previous recovery phase. The final historical sleep deletion issue was resolved. Fresh-record lifecycle testing and live authenticated export testing were not independently verified; check these during normal usage. Duplicate achievement cleanup remains deferred.
