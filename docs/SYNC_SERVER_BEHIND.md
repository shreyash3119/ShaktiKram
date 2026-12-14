# Sync: a change refused because the server is behind the app

## Root cause
`split_versions` rows saved by the redesigned Training screen carry three fields: `always_off_sunday`, `missed_policy`,
`stop_shifts_at_week_end`. The server only accepts fields that are real columns (`pfs_check_payload_keys` reads the table's
columns), and those three columns come from `backend/supabase/migrations/20261211000100_split_schedule_rules.sql`, which was
written with the redesign but has to be applied by hand and had not been applied. So the server answered
`validation_failed: unknown or protected field(s): ...` and the 34 later changes to the split waited behind it.
Nothing is wrong with the app's data, and the three fields are kept as they are.

The same applies to `20261211000200_muscle_targets.sql` (`personal_targets.muscle_targets`, written by the Lifestyle
nutrition targets): until it is applied, saving muscle targets is refused the same way.

## What the app now does
- A refusal that names an unknown field is its own kind of issue, "server behind". Settings > Data & sync > Sync issues
  explains it in plain words and offers Retry (and Discard, which you should not need).
- It is retried by itself, as a new change with the same data and a new id (a refused id is never sent twice), after 20
  minutes, then 40, 80 ... up to every 12 hours while the server is still not updated. The changes held behind it follow it
  in order. Nothing is deleted or recreated, and a retry never duplicates a record because the first try was refused
  before anything was stored.
- `backend/scripts/audit_app_fields.py` compares every field the app sends with the server's columns. It found no other
  mismatch; the only fields that depend on a migration not yet applied are those three.

## What to do (in this order)
1. Make sure the last sync finished, or at least that the phone still holds the data (it does: nothing is deleted).
2. Back up the Supabase database (Dashboard > Database > Backups, or the existing backup script in `backend/BACKUPS.md`).
3. In the Supabase SQL editor run `20261211000100_split_schedule_rules.sql`, then `20261211000200_muscle_targets.sql`.
   Both are additive (new columns with defaults), so existing rows are untouched. Rollback notes are at the end of each file.
4. Install this patch. Open Settings > Data & sync and tap Sync now. The refused change is retried at once (it is older than
   20 minutes), and the 34 held changes follow. If you applied the migrations before installing the patch, tap Retry on the
   issue instead.
5. Do not tap Discard on the issue and do not clear the app's data.
