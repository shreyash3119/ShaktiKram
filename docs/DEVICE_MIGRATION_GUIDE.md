# ShaktiKram Device & Backend Migration Guide

**Release:** `v1.1.2+103` · **Application ID:** `com.shaktikram.shaktikram`  
**Signing cert SHA-256:** `c8b4827e16cee387e5776932447345677f07de6fcedbad287ccdd92b6ff4a17e`

---

## A. Required Files and Prerequisites

| Item | Path / Value |
|---|---|
| Signed release APK | `F:\Projects\ShaktiKram_Temp\Releases\v1.1.2-final\SKX-v1.1.2-release.apk` (`78,430,996` B) |
| APK checksum file | `F:\Projects\ShaktiKram_Temp\Releases\v1.1.2-final\SKX-v1.1.2-release.apk.sha256` |
| Expected APK SHA-256 | `52c7503f7a4cf903c5ebb743e51cccf2a468851b5a1f76ce487398a8f264aa4e` |
| ShaktiKram account | Existing owner email and password (kept in your password manager) |
| Tailscale access | Same authorized tailnet as the backend laptop (MagicDNS + HTTPS Certificates enabled) |
| PostgreSQL backups | Latest verified `*.dump` in `D:\ShaktiKram_Backups\` and `E:\ShaktiKram_Backups\` plus an off-machine copy |
| Phone DB exports | `F:\Projects\ShaktiKram_Temp\Backups\` (additional recovery artifact; see Section F) |
| Backend services | Local Supabase (`http://127.0.0.1:55431`) and FastAPI reports API (`http://127.0.0.1:8000`) |

Verify the APK checksum on Windows before transferring:

```powershell
Get-FileHash -Algorithm SHA256 "F:\Projects\ShaktiKram_Temp\Releases\v1.1.2-final\SKX-v1.1.2-release.apk"
```

Confirm the printed hash matches `52c7503f7a4cf903c5ebb743e51cccf2a468851b5a1f76ce487398a8f264aa4e`.

---

## Normal startup on Windows

1. Manually start Docker Desktop on the backend laptop and wait for the engine to be ready.
2. Double-click `Start-ShaktiKram.bat` in the repository root.
3. Wait for **Ready for phone synchronization and report generation**. Keep the FastAPI reporting console running. You can close the startup summary.
4. Connect Tailscale on the phone. A connected Tailscale background service on the laptop is sufficient.
5. Open ShaktiKram and select **Settings → Data & sync → Sync now**.

The launcher displays the configured HTTPS addresses. If a check fails, follow the message and run the launcher again.

## B. Preparing the Old Phone

1. Follow **Normal startup on Windows** above and synchronize the old phone.
2. Confirm zero pending changes and zero unresolved items under **Settings → Data & sync → Sync issues**. Do not discard refused operations; resolve them first.
3. Note your record counts in **Settings → Data & sync → Storage** (and screenshot **Settings → Notifications**, **Settings → Security**, **Settings → Appearance**, and **Settings → Data & sync → Intelligence flags** so you can match them on the new phone).
4. Save a fresh phone database copy:
   - **Settings → Data & sync → Backup & data export → Phone database copy → Save a phone database copy**
   - Share/copy the `.db` file off the phone to `F:\Projects\ShaktiKram_Temp\Backups\`.
5. Make a full server backup:
   - In app: **Settings → Data & sync → Backup & data export → Full backup → Make a full backup** (copy the `.zip` off the phone).
   - On laptop (logical PostgreSQL dump of `public` schema):
     ```bash
     DATABASE_URL="postgres://..." backend/scripts/backup.sh /path/to/backup_dir
     ```
6. Export or copy any locally saved Excel/PDF report files you want to keep; report files stored inside app storage do not synchronize automatically.

---

## C. Installing on the New Phone

### 1. Install and connect

1. Install the signed APK on the new phone:
   - **Via ADB:**
     ```powershell
     adb install "F:\Projects\ShaktiKram_Temp\Releases\v1.1.2-final\SKX-v1.1.2-release.apk"
     ```
   - **Or directly:** Copy `SKX-v1.1.2-release.apk` to the phone and install it (allow "Install unknown apps" for your file manager).
   - Never install an unsigned or differently signed APK over an existing ShaktiKram install.
2. Install **Tailscale** from the Play Store, sign in to the same authorized tailnet, and turn the VPN on.
3. Set Android battery optimization to **Unrestricted** for both **ShaktiKram** and **Tailscale**.
4. Open ShaktiKram and sign in with your existing ShaktiKram account credentials.
5. Check server connectivity under **Settings → Data & sync → Server address**:
   - Tap **Test connection** (both lines should show `Reachable`).
   - Tap **Check sign-in** (should show `Valid session`).
   - If the server URLs differ from the built-in values, follow Section D to update them and restart the app.
6. Run **Settings → Data & sync → Sync now** and wait until initial synchronization completes with zero pending changes and zero sync issues.

### 2. Reconfigure local-only settings

Based on the current application implementation (`SharedPreferences`, SQLite local-only tables, and Android OS permissions):

| Synchronizes automatically (via PostgreSQL) | Phone-local only (reconfigure / copy manually) |
|---|---|
| Workout sessions, session exercises, sets | Server URL overrides (`srv_supabase_url`, `srv_report_url`) |
| Templates, splits, schedule entries | Intelligence feature flags (**Settings → Data & sync → Intelligence flags**, key `intel_feature_flags_v1`) |
| Exercise catalogue (`exercise_type`, `type_confirmed_at`) & muscle links (`exercise_muscles`) | Tracked lifts selection in Progress (`progress_tracked_lifts`) |
| Personal records, achievements, goals, milestones, personal targets | Notification & reminder schedules (**Settings → Notifications**) |
| Body measurements, daily check-ins, profile versions, injuries, planned breaks | Theme / appearance (**Settings → Appearance**) and training preferences (**Settings → Workout & training**) |
| Skills activations, checkpoints/attestations, overrides, recommendations & achievements | App-lock PIN & biometric toggle (**Settings → Security**) |
| — | Health Connect permissions & import marks (**Settings → Data & sync** / Lifestyle) |
| — | Device registration label & saved auth session token |
| — | Saved report/backup ZIP files in app storage, cached server insights, missed-day UI markers, running-workout draft state (`live_workout` SQLite table) |
| — | Unsynced outbox operations & sync issue history (must be cleared via sync on the old phone first) |

### 3. Post-install verification

Confirm on the new phone before erasing the old one:

- [ ] **Settings → Data & sync → Storage**: record count matches the old phone.
- [ ] Workout history, completed sessions, templates, and active split match.
- [ ] Personal records match.
- [ ] Lifestyle measurements and daily check-ins match.
- [ ] Skills active/paused tracks, stages, checkpoints, illustrations, and exercise links match.
- [ ] Intelligence flags enabled as desired (**Settings → Data & sync → Intelligence flags**) and outputs match (Stage 5/6 and `M03` remain disabled).
- [ ] **Settings → Data & sync**: zero pending changes and zero sync issues.
- [ ] Reports screen connects and generates a report/export.
- [ ] Health Connect permissions, notifications, and app lock are reconfigured and tested.
- [ ] Optionally revoke the old phone later under **Settings → Account → Manage devices** (only after verification is complete).

---

## D. Tailscale and IP Address Changes

Understand the three distinct values:

- **Phone Tailscale IP (`100.x.y.z`):** Changes when switching phones. The server does not depend on it as long as the phone is on the same tailnet.
- **Laptop Tailscale IP (`100.x.y.z`):** Assigned by Tailscale; normally stable for a given node, used only if you connect by raw IP instead of MagicDNS hostname.
- **Server Tailscale hostname (`mutant.tail1ef231.ts.net`):** What the app uses for HTTPS routing.

Current production Tailscale HTTPS endpoints:

- **Data server (Supabase):** `https://mutant.tail1ef231.ts.net`
- **Reports server (FastAPI):** `https://mutant.tail1ef231.ts.net:8443`

### What requires changes?

| Scenario | App code change / APK rebuild? | App URL update needed? |
|---|---|---|
| New phone or changed phone IP (same tailnet & server) | **No** | **No** |
| Switching Wi-Fi, hotspot, or mobile data | **No** | **No** |
| Laptop switches Wi-Fi/router (same Tailscale node) | **No** | **No** |
| Server Tailscale hostname, tailnet, or served port changes | **No** | **Yes** (update in Settings) |
| Backend generates a **new** Supabase publishable key | **Yes** (`AppConfig.supabasePublishableKey` is build-time only) | Only if hostname/port also changed |

### Check current server addresses

On the backend laptop:

```powershell
tailscale serve status
```

Expected mappings (tailnet-only `serve`, not public `funnel`):

- `https://mutant.tail1ef231.ts.net` → `http://127.0.0.1:55431`
- `https://mutant.tail1ef231.ts.net:8443` → `http://127.0.0.1:8000`

### Update server URLs in the app

1. Open **Settings → Data & sync → Server address → Configure URLs**.
2. Enter **Data server (Supabase)** and **Reports server** URLs.
3. Tap **Save** (or **Use built-in** to revert to the build-time URLs).
4. Tap **Test connection** (both should report `Reachable`).
5. **Restart the app once** so the new Supabase client URL takes effect (`Supabase.initialize` runs at startup).
6. After restart, tap **Check sign-in** (should report `Valid session`).

### Source-verified build-time & auth behavior

- Changing the Supabase URL in Settings does **not** sign you out: `main.dart` derives `sessionKey` from the **build-time** `AppConfig.supabaseUrl` host rather than the runtime override.
- `AppConfig.supabasePublishableKey` is compiled in via `--dart-define-from-file=dart_defines.json` and cannot be changed in Settings. Always restore the existing Supabase key configuration when migrating the backend unless you intentionally rebuild the APK.
- `SKX_SYNC_IT09_ADDITIVE_URL` (if enabled at build time) checks the active origin against the verified origin and fails closed to legacy transport on mismatch.
- Both the backend laptop and the phone must be signed in to the same authorized tailnet (or granted tailnet ACL access) and the phone must have a valid device registration under **Settings → Account → Manage devices**.

---

## E. Backend Laptop Replacement

Use the existing documented backup/restore workflow (`backend/BACKUPS.md`, `backend/scripts/backup.sh`, `backend/scripts/restore_backup.py`). **Never initialize a fresh empty database in place of the existing authoritative database.**

1. **On the old laptop** (before decommissioning):
   - Confirm no phone is mid-sync.
   - Take a final `pg_dump` using `backend/scripts/backup.sh` and copy the `.dump` + SHA-256 to an off-machine drive.
   - Also keep a verified **Full backup** `.zip` from **Settings → Data & sync → Backup & data export**.
   - Copy your Supabase configuration (including Auth/JWT keys so `AppConfig.supabasePublishableKey` stays unchanged), FastAPI `.env`, and any Supabase Storage `media` bucket files off-machine via encrypted storage.
2. **On the new laptop:**
   - Install Docker, Supabase CLI, Python venv for `backend/fastapi`, and Tailscale.
   - Clone `F:\Projects\ShaktiKram` (and `F:\Projects\ShaktiKram_ML` if needed).
   - Restore the existing Supabase/FastAPI configuration files (keeping the original project keys and Auth data intact).
   - **Restore the authoritative PostgreSQL database** using one of the documented paths:
     - **From full backup ZIP (clean, freshly migrated DB only):**
       1. Start a clean database and apply all migrations (`supabase db push`). Do **not** run `seed.sql` or load sample data.
       2. Dry-run check (writes nothing):
          ```powershell
          python backend/scripts/restore_backup.py --check-only --database-url "<write-capable postgres URL>" backup.zip
          ```
       3. Restore (verifies per-table row counts and content hashes in one transaction):
          ```powershell
          python backend/scripts/restore_backup.py --database-url "<write-capable postgres URL>" backup.zip
          ```
       4. Sign in as the owner, call `api_claim_owner()` (clearing `app_owner` first only on a brand-new project), and re-register devices if needed.
       5. Upload any `media` bucket files separately (the script restores database tables only).
     - **From `pg_dump` (`*.dump`):** Restore into a clean target database with `pg_restore` and verify using `backend/scripts/restore_verify.sh <database>` (including Auth data if moving Supabase projects).
3. Start FastAPI from `backend/fastapi` with `.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000`.
4. Sign in to Tailscale on the new laptop (enable MagicDNS and HTTPS Certificates) and publish both services inside your tailnet only:
   ```powershell
   tailscale serve --bg --https=443 http://127.0.0.1:55431
   tailscale serve --bg --https=8443 http://127.0.0.1:8000
   tailscale serve status
   ```
5. If the Tailscale hostname changed, update **Data server (Supabase)** and **Reports server** on the phone via Section D. If you kept the same hostname and Supabase publishable key, no app changes are needed.
6. Verify health endpoints from the phone browser:
   - `https://<hostname>/auth/v1/health`
   - `https://<hostname>:8443/api/v1/health`
7. In ShaktiKram, tap **Test connection**, **Check sign-in**, **Sync now**, and generate one test report.

---

## F. Permanent Backup Checklist

Keep at least two copies (including one off-machine copy) of every item below. **Never store actual passwords, keys, or tokens in Git or Markdown files.**

| Artifact | Location | Purpose |
|---|---|---|
| Signed release APK + `.sha256` | `F:\Projects\ShaktiKram_Temp\Releases\v1.1.2-final\` | Reinstall exact signed `v1.1.2+103` binary |
| PostgreSQL dumps (`*.dump`) | `D:\ShaktiKram_Backups\`, `E:\ShaktiKram_Backups\`, plus off-machine copy | Authoritative server database recovery |
| Full app backup ZIPs | Saved from **Backup & data export** + off-machine copy | Hash-verified logical backup for `restore_backup.py` |
| Phone database exports (`*.db`) | `F:\Projects\ShaktiKram_Temp\Backups\` | **Additional forensic/recovery artifact only** — not directly importable into a fresh release installation |
| Release signing keystore (`*.jks`), original `debug.keystore`, and `*.lineage` | Stored outside the repo on encrypted backup media | Required to build future compatible updates without uninstalling |
| Keystore alias, passwords, `android/key.properties`, `dart_defines.json` | Password manager / encrypted vault (never committed) | Required for future release builds and key integrity |
| Backend configuration (`.env`, Supabase keys/config) | Encrypted backup outside the repo | Required to rebuild the backend without rotating app keys |
| Source repositories | `F:\Projects\ShaktiKram` and `F:\Projects\ShaktiKram_ML` (plus private Git remote when pushed) | Complete app, backend, migration, and ML specifications |

### Final Migration Sign-Off

- [ ] New phone installed from verified `SKX-v1.1.2-release.apk` (`52c7503f...`).
- [ ] All record counts, workouts, PRs, templates, lifestyle entries, Skills state, and Intelligence flags verified on the new phone.
- [ ] Sync is clean (`0` pending changes, `0` sync issues) and report export works.
- [ ] Local-only settings (notifications, Health Connect, app lock, appearance, tracked lifts) reconfigured.
- [ ] Fresh backup of both PostgreSQL and the phone DB stored off-machine.
- [ ] **Do NOT erase, reset, or uninstall ShaktiKram on the old phone until every checkbox above passes.**
