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

## Exactly why the three fields are refused (verified)
`pfs_check_payload_keys` (in `20261106000500_sync_core.sql`) refuses any payload key that is not a column of the table, read
live from `pg_attribute`. There is no separate allowlist and no cache. So the message can only mean that **the database the
app talks to has no `always_off_sunday`, `missed_policy` or `stop_shifts_at_week_end` column on `split_versions`**, that is,
`20261211000100_split_schedule_rules.sql` has not been applied to *that* database (or was applied to a different one, for
example another project, port or container). Retrying cannot fix that; only the column can.

I reproduced it on a clean PostgreSQL 16 built from the repository: without the two migrations the server answers with
exactly your message; after applying them (twice, to prove they are safe to re-run) the same original payload is accepted
(`{"result": "applied"}`) and the three values are stored as sent. The two migration files are now safe to run more than
once.

## What to do (in this order; PowerShell, from `F:\Projects\ShaktiKram`)
Never run `supabase db reset` (it wipes the database). Nothing below deletes anything.

1. Check you are on the right container, then look at what the database really has:
   ```
   docker ps --format "{{.Names}}"
   Get-Content -Raw backend\scripts\diagnose_schema.sql | docker exec -i supabase_db_shaktikram psql -U postgres -d postgres
   ```
   Section 2 should list 4 rows once fixed; today it will list none. If the container name differs, use the one shown.
   Section 1 must show the database your Supabase (the one the phone reaches through Tailscale) uses; if you run more
   than one Supabase project or container, run these steps against the right one.
2. Back up first (a copy stays inside the container and one next to the repo):
   ```
   docker exec supabase_db_shaktikram pg_dump -U postgres -Fc postgres -f /tmp/before_split_rules.dump
   docker cp supabase_db_shaktikram:/tmp/before_split_rules.dump .\before_split_rules.dump
   ```
3. Apply the two migrations directly (stops at the first error, safe to run again):
   ```
   Get-Content -Raw backend\supabase\migrations\20261211000100_split_schedule_rules.sql | docker exec -i supabase_db_shaktikram psql -U postgres -d postgres -v ON_ERROR_STOP=1
   Get-Content -Raw backend\supabase\migrations\20261211000200_muscle_targets.sql | docker exec -i supabase_db_shaktikram psql -U postgres -d postgres -v ON_ERROR_STOP=1
   ```
4. Check nothing else the app sends is missing (expect `(0 rows)`):
   ```
   Get-Content -Raw backend\scripts\check_app_columns.sql | docker exec -i supabase_db_shaktikram psql -U postgres -d postgres
   ```
   Run the diagnose script again: section 2 now lists 4 rows. No restart is needed (the check reads the live columns).
5. Phone: Settings > Data & sync > **Sync now**. The refused change was refused more than 20 minutes ago, so it is sent
   again at once. If it is still waiting, open Sync issues and tap **Retry** once. The 34 held changes follow it in order.
   Do not tap Discard and do not clear app data.
6. Verify on the laptop:
   ```
   docker exec -i supabase_db_shaktikram psql -U postgres -d postgres -c "select id, version, always_off_sunday, missed_policy, stop_shifts_at_week_end, name from split_versions order by created_at desc limit 3;"
   docker exec -i supabase_db_shaktikram psql -U postgres -d postgres -c "select entity, action, result, count(*) from sync_operations where created_at > now() - interval '1 hour' group by 1,2,3 order by 4 desc;"
   ```
   The Apex 4 Day Split version shows the values you set, and the operations show `applied`. On the phone the pending count
   is 0 and Sync issues is empty.

If step 5 is refused again with the same message, the diagnose output (section 2 and 3) shows which database is missing the
column; send me that output. Nothing in the app needs to change for it.
