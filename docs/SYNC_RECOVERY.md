# Sync issues: inspect, recover, and keep data safe

## Why the app said "2 changes were not accepted" while the server shows none

- A change becomes "refused" or "conflict" on the phone only from an answer the server gave. The server stores every answer in `sync_operations` (applied, rejected, conflict, duplicate), so those two answers were given by a server database whose history no longer contains them: an earlier backend state (reset, restore, or another database), or history that was cleared. Nothing in the repo deletes `sync_operations` rows, and every operation that reaches the server's per-operation processing is recorded there, including refused ones. (A whole request refused earlier, for example for a bad sign-in, is not recorded, but the phone treats that as an error, not as a refused change.) The nine rows now on the server (several with `seq` 1) show the phone's queue numbering restarted at least once.
- The date of those two issues is not known. The phone's outbox does not keep a refusal date, only the date the change was made, which the detail view shows.
- 1,222 local records and 9 server operations are different things: most records arrive by pull, not by upload.
- Before this update a refused change was also hidden: the app reverted the record to the server's copy (or removed a record the server never had). Only the outbox row kept the original values. That is why the issues could not be seen or fixed.

## What changed

- Refused and conflicting changes **stay on the phone as entered** (marked unsent). Pulls update the server copy kept beside them and never overwrite them.
- A refused change is **never sent again with the same operation id**: the server remembers every id and would only repeat its first answer (this includes `reference_missing`, which the old code retried five times for nothing). A retry is a new operation (new id) linked to the refused one, made together with the local record in one step, once per issue. The refused one stays as history and is settled only when the server accepts the retry.
- `reference_missing` retries itself, at most five attempts in all, and only when the record it points to is known. Other refusals wait for you.
- Later changes to the same record, and changes that point at a refused record the server does not have, are **held** (not lost) until the issue is settled. Unrelated changes still go out.
- Status: "Connected. Some changes could not be synchronized." is its own state, not a failure. "Fully synced" is stamped only when nothing is waiting and nothing needs attention; "Last sync" is when the last cycle finished.
- Database v5 only adds columns (`replaces_op_id`, `resolved_at`, `resolution`) and two indexes to `outbox`. No row is changed. sqflite runs it in one transaction, so an interrupted first start leaves the old version and the next start repeats it.

## Safe backup before installing

1. Best: copy the database itself.
   - If the installed app is a **debug** build: `adb exec-out run-as com.shaktikram.shaktikram cat databases/shaktikram.db > shaktikram-backup.db`
   - A **release** build blocks that command. Then install the update over the app (do not uninstall) and, as the first thing, open Settings > Data & sync > Sync issues > **Save a copy of the phone database** and send the file to Drive or e-mail. It holds all records and the outbox.
2. The migration cannot remove data, and the update installs over the old app keeping its data. Do not uninstall, clear storage, or switch between debug and release builds (a different signature forces an uninstall).

## Inspect your two issues

Settings > Data & sync > Sync issues. Tap an issue: you see the error code and server message, attempts, operation id, record id, base revision, creation date, the original payload, whether the record is on the phone, the server's copy from the last pull, held changes, and missing links. **Check the server now** reads the live record (clearly labelled). **Copy details** puts all issue details (no keys) on the clipboard: paste them to me. Nothing is changed by looking.

## Recover them (after you know the reason)

- Conflict: **Keep my version** (retries on the newest server revision) or **Keep server version**.
- Missing link: wait; it retries itself when the record exists, or **Retry**.
- Invalid value: **Correct and retry** (existing fields only, same kind of value).
- Duplicate: **Retry** (sent as an edit on the server's version) or **Keep server version**.
- **Discard** asks for confirmation and says whether anything is lost. Details stay on the phone as history.

## Verify that new records upload (safe, small)

1. Laptop on, Supabase and the reports service running, Tailscale on both.
2. Phone: log one glass of water (harmless). The status shows "1 waiting".
3. Tap Sync now. It returns to "Up to date" and "Fully synced" shows the current time.
4. Laptop: `docker exec -i supabase_db_shaktikram psql -U postgres -c "select seq, entity, action, result from sync_operations order by created_at desc limit 3;"` should show `water_logs | upsert | applied`.
5. Do not run the development Sync check on this phone.

## Commands

```
git am --3way <patch file>
cd application
flutter pub get && dart format . && flutter analyze && flutter test
flutter test integration_test/sqlite_store_test.dart -d <device id>
flutter build apk --release
```
Install over the old app (`adb install -r build/app/outputs/flutter-apk/app-release.apk`), never uninstall.
