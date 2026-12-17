# P9: Storage and database care

Not compiled or run here (no Flutter SDK, no device). The new tests cover the sizes, the compact rule and the file clean-ups with
real temporary folders; the SQLite parts (`databaseStats`, `compactDatabase`) can only be checked on the phone.
I could not re-read the brief's P9 paragraph in this session, so this follows the roadmap line "storage and DB care" and the standing
rules (no data loss, reuse the existing backup, no background work). Tell me anything the brief asked for that is missing.

## What was found
- Every "database copy" made from Backup > phone database copy is a full copy of the database in the app's cache folder. Nothing ever
  deleted them, so each one stayed until Android cleared the cache.
- Deleted rows leave free pages inside `shaktikram.db`; the file never shrinks by itself.
- Cached server figures, report files and CSV exports can only be removed one by one from the Reports list.
- There was nowhere to see how much space the app uses.

## What changed
- **Settings > Data & sync > Storage** (new page): database size, records, unused space inside it, saved reports/CSV, full backups,
  temporary database copies, cached figures, total.
- **Clean-ups** (each shows its result; nothing runs by itself):
  - Remove temporary database copies (only files named `shaktikram-phone-database-<14 digits>.db` and their `-wal/-shm/-journal`).
  - Clear cached figures (the existing `clearInsights`; they download again).
  - Delete reports older than 30 days: Excel/PDF/CSV only, after a dialog with the count and size. Full backups are never listed or deleted.
  - Compact database (see below).
- **Backup**: making a new database copy now removes the older copies first, so at most one stays.
- No schema change, no migration, no change to sync, the outbox or the backup/restore format.

## Compact database, step by step
1. `PRAGMA integrity_check` on the live database; if it is not `ok` nothing is changed and the page says to make a copy first.
2. Count records and outbox rows.
3. Checkpoint the log. If less than 512 KB (or under a fifth of the file) is unused, stop: "Already compact" (it only runs `PRAGMA optimize`).
4. `VACUUM`. SQLite rolls it back by itself if it fails (for example, the phone is out of space), leaving the database as it was.
5. Integrity check again and the same two counts; the message says whether they match.
It is the owner's tap only. It is not run at start-up or in the background.

## Never touched here
Records, pending/refused changes, settled sync history (`outbox` rows with a resolution), `live_workout` rows, full backups, the exports
folder's other files, and anything on the server.

## Risks
- `VACUUM` needs free space up to the size of the database while it runs; if not available it fails safely with a message.
- A dialog-confirmed report delete is permanent for that file (the data it came from is not).
- Not compiled: expect small analyzer fixes (import order, an unused import).

## Test on the phone
1. Settings > Data & sync > Storage: the figures load; the total is plausible against Android's App info.
2. Make two database copies from Backup; Storage shows one temporary copy; Remove temporary database copies: it shows 0.
3. Make a report, then Delete reports older than 30 days: "No report files older than 30 days." (A real old one is hard to make; trust the unit test.)
4. Compact database on a fresh database: "Already compact". After deleting a lot (for example clearing a big synced set on a spare install), it shows the size saved.
5. After compacting: Training, Progress and Sync Status show the same records and pending counts as before.
6. Backup > phone database copy still works and the copy opens (Backup > check file).
