# Sync ordering, reporting sign-in and backup repair

Baseline: `6f55bf5`. Nothing here deletes data, resets a database, disables a constraint or weakens sign-in.

## What changed and why

**Reporting service sign-in (FastAPI).** `verify_token` asks Supabase `GET /auth/v1/user` with the app's token and
this service's publishable key. Before, every non-200 answer became "401 Invalid or expired session", so a wrong key
or address on the laptop looked exactly like a bad sign-in. Now:

| Supabase answered | The app gets | Meaning |
|---|---|---|
| no connection | 503 `auth_unreachable` | The laptop cannot reach Supabase |
| 401 "No API key" / "Invalid authentication credentials" | 503 `service_misconfigured` | `SUPABASE_PUBLISHABLE_KEY` on the laptop is wrong |
| 404 | 503 `service_misconfigured` | `SUPABASE_URL` is not a Supabase API |
| 401/403 with a code (`session_not_found`, `bad_jwt`, ...) | 401 `token_rejected: <code>` | The sign-in itself is refused |
| other | 503 `auth_unavailable` | Supabase Auth problem |

The service logs only the upstream status, error code and message, never the token or key. The owner-only check is
unchanged. `GET /api/v1/health/auth` (no sign-in needed) reports `ok`, `key_rejected`, `unreachable`, `wrong_service`
or `not_configured`, plus the Supabase host. Settings > test connection shows that result.

The app no longer tells you to sign out for these: it says what is wrong and, for a refused session, to use
Check sign-in first.

**Sync ordering.** `splitPendingOps` (store_logic.dart) sorts pending changes into:
- *ready*: may be sent now;
- *waiting*: points to a record the server does not have yet but which has its own change queued. It goes in a later
  pass, after that record is accepted. This stops a child (set) travelling in the same request as, or ahead of, its
  parent (a replacement session gets a newer sequence number than its old children);
- *held*: something it depends on needs attention. The hold now reaches grandchildren (sets behind a held exercise
  behind a refused session).

If everything left is waiting (a loop), the oldest change is released, so the queue cannot stall. Counts: pending =
ready + waiting, held is separate, issues (refused + conflict) are separate. The Reports and Backup notices add
pending and issues, which never overlap.

`shouldRetry` stays `false` on purpose: the server remembers each operation id and repeats its first answer, so
resending the same id can never succeed. Recovery is always a new replacement operation, which the app makes
automatically (at most 5 times) once the records it points to are known.

**SyncCheck.** It now judges only its own meal's changes, reports other refused changes as a separate note without
touching them, and after a failure soft-deletes only its own meal (never if that meal has a refused change). It is
debug-only and still must never run on a phone with real data.

**Backups.** The phone database copy uses `VACUUM INTO` (consistent, includes the WAL), falls back to checkpoint +
copy, then opens the copy and checks `integrity_check` and record/outbox counts against the live database. It is
offered in Reports > Backup, with the share sheet to put it outside app storage. The server backup text says it
does not contain phone-only or refused changes.

## Needs evidence from the phone (not assumed)

- Which server constraint refused each profile version (`previous_version_id` FK, unique version, overlap, one
  current version). Use *Copy details* on one of those issues and read the server message.
- Whether schedule-entry deletes were for entries that never reached the server. The detail shows "not_found".
- Which exact parent first failed in the 35: the oldest refused item in each chain (workout session, schedule
  entry, profile version). The children refused with `reference_missing` follow from it.

## Recovering the existing 35 refused changes (non-destructive)

1. Settings > Data & sync > Sync issues > save a *phone database copy* first (or Reports > Backup). Keep it off the phone.
2. Update the laptop reporting service (below), then press Sync now. The app replaces `reference_missing` issues
   itself once the records they point to exist, parents first.
3. Open the *oldest* issue of each kind. These are the roots. Use *Copy details* and read the server message.
   Fix the cause (a correctable value: Resubmit edited) or choose Keep server version only when the server copy is right.
4. Children refused only with `reference_missing` need nothing from you once their parent is accepted.
5. Nothing is discarded unless you choose Discard on a specific issue. Payloads stay as history.

## Laptop (reporting service)

```
cd F:\Projects\ShaktiKram\backend\fastapi
# .env must have:
#   SUPABASE_URL=https://mutant.tail1ef231.ts.net        (the Supabase API address, as the phone uses it)
#   SUPABASE_PUBLISHABLE_KEY=<the same publishable key the app uses, never the service-role key>
# restart the service, then check:
curl https://mutant.tail1ef231.ts.net:8443/api/v1/health/auth
```
Expect `{"status":"ok", ...}`. `key_rejected` = wrong key; `wrong_service`/`unreachable` = wrong URL.
No database migration is needed for this change.

## Rollback

All changes are code. `git revert` the commits (or `git reset` your own branch before pushing). No data format
changed, so reverting loses nothing.
