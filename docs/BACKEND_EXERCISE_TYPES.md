# P4 backend: exercise types and bodyweight analytics

Migration: `backend/supabase/migrations/20261215000100_exercise_types.sql` (applies after `20261211000200_muscle_targets.sql`).
Everything below was written against the committed backend. **Nothing in this package has been run**: no migration, no test. All verification is pending (section 6).

## 1. What was built
- `exercises.exercise_type` (default `weighted`) and `sets.duration_s`, with checks and the vocabulary entry `exercise_type` in `shared/vocabulary/statuses.json`.
- One place for the type rules: `pfs_exercise_measure(type)` and the helpers `pfs_set_volume`, `pfs_set_e1rm`. Spec: `shared/calculation_specs/exercise_types.md`.
- Type-aware views (columns appended, none removed or renamed): `v_working_sets`, `v_exercise_session_best`, `v_exercise_trends`, `v_session_summary`, `v_exercise_session_stats`, `v_weekly_exercise_volume`.
- Type-aware rules: `calc_progression` (new input `exercise_type`), `calc_trend` (new input `lower_is_better`), `pfs_next_targets`, `pfs_detect_prs`, `pfs_add_pr`.
- New record kinds `max_reps`, `max_duration_s`, `max_added_weight`, `min_assistance`.
- Recompute: `pfs_recompute_records(uuid[])` (database owner) and `api_recompute_records(device, uuid[])` (app).
- Server check of the measure a set needs for the new types (trigger `d_pfs_set_measure_check`).
- Reports: new totals and per-exercise progress in the summary, Excel and PDF. `volume_kg` never includes bodyweight reps or seconds.
- Review and recompute scripts: `backend/scripts/review_exercise_types.sql`, `backend/scripts/recompute_records.sql`.
- Tests: `98_exercise_types.test.sql`, `sample_data_bodyweight.sql`, `test_bodyweight_reports.py`, shared vectors `progression_types.json` (19 cases) and `trend_types.json` (8 cases).

## 2. Corrections to the original prompt (the backend is the source of truth)
| Prompt said | Current backend | What was done |
| --- | --- | --- |
| `pfs_detect_records` | records are written by `pfs_detect_prs` and `pfs_add_pr` (migration `20261109000400`) | both changed |
| `v_exercise_progress`-style views | per-exercise progress comes from `v_exercise_session_best`, `v_exercise_session_stats`, `v_weekly_exercise_volume`, `v_exercise_trends` | all four changed |
| `pfs_dispatch` / `pfs_attach` must accept the new fields | the payload keys are read from the table's columns (`pfs_check_payload_keys`), inserts use only the keys sent | **no sync change needed**; the test proves an old payload still works |
| extend the record vocabulary and the generated check | `ck_personal_records_kind_values` came from a generated, already merged migration; the generator only writes `add constraint` | the constraint is dropped and re-added by hand in the new migration; the generator now never overwrites an existing migration file |
| `min_assistance` (lower is better) | `pfs_add_pr` only replaced a record with a HIGHER value | `pfs_add_pr` takes `p_lower_is_better` |
| `v_working_sets` "around line 146" of the rules migration | it required `weight_kg is not null and reps >= 1`, which hid bodyweight and timed sets from every view and from record detection | filter relaxed: `reps >= 1 or duration_s > 0`, weight optional |
| trend "per-exercise progress" | trend input was best 1RM only | `calc_trend` takes `lower_is_better`; `v_exercise_trends` picks the measure per type |

## 3. Decisions and deviations to know about
1. **`volume_kg`** = external-load kg: weighted `weight x reps`, plus the ADDED load of weighted-bodyweight sets. Bodyweight, assisted and timed work never enter it. Reps without a load are `bodyweight_reps`; seconds are `duration_total_s`. Per-exercise views return NULL volume for types with no kg load (a session total returns 0).
2. **Existing exercises were not touched**, so no row gets a new revision (a revision bump would make an old unsynced phone edit look like a conflict). Apps must read a missing `exercise_type` as `weighted`. The owner's edit to a type is an ordinary edit.
3. **Weighted behaviour is unchanged.** Weighted record rules only look at sets that have a weight, exactly as before; the old 50 shared vectors are untouched.
4. **A weighted exercise with only 0 kg sets** used to show no trend. Its trend now falls back to most reps (`measure = max_reps`).
5. **Weighted bodyweight**: `est_1rm` and `best_reps_at_weight` use the ADDED load only (nothing is computed from body weight; none is stored). `max_added_weight` fires the first time a load above 0 beats an earlier session (including from 0).
6. **Server check on sets** (not requested, added for the contract's "required"): completed sets of a `duration` exercise need `duration_s`, and of `bodyweight`, `weighted_bodyweight`, `assisted` need `reps`. Weighted exercises are not checked, so old app builds keep working. If you prefer no server check, drop the trigger `d_pfs_set_measure_check`; nothing else depends on it.
7. **Goals**: the existing metric `max_reps:<exercise id>` now works for bodyweight exercises (it needed weight before). A `max_duration_s` goal metric was not added.
8. **Muscle exposure and recovery views** count sets, not weights, and now also see bodyweight sets (they used to drop them through `v_working_sets`). No change in their code.
9. **A backup made before this migration** has a different database layout, so the restore script refuses it on a migrated database (by design). Make a new full backup after migrating.
10. **The phone also calculates** records, e1RM and suggestions offline (docs `FLUTTER_*`). Those must follow the same rules (handover note).

## 4. Migration instructions
The migration is additive. It adds two columns, new functions and re-defines views and functions with `create or replace`. It rewrites no row of any table (existing sets, sessions and records are untouched).

**Before applying**
1. Back up: `DATABASE_URL=... backend/scripts/backup.sh backups` (a dump of the `public` schema) **and** a full app backup (`GET /api/v1/backup/export`, then validate it). On the local Supabase: `.\private_db\backup.ps1`. Keep the files off the laptop.
2. Apply any pending earlier migrations first, in order: `20261211000100_split_schedule_rules.sql`, `20261211000200_muscle_targets.sql`.
3. Do not use `supabase db reset`.

**Apply** with your usual manual workflow (for example `supabase db push`, or paste the file in the SQL Editor; it is one transaction-safe script of DDL, run it as the `postgres` role).

**Check afterwards** (read-only):
```sql
select exercise_type, count(*) from exercises group by 1;          -- every row 'weighted'
select count(*) from personal_records;                              -- same as before
select pg_get_constraintdef(oid) from pg_constraint where conname = 'ck_personal_records_kind_values';
select * from v_session_summary limit 3;                            -- bodyweight_reps, duration_total_s at the end
```
Then in the app: sync, open Training > Exercises, set the types you want (run `backend/scripts/review_exercise_types.sql` for a list of candidates), then run `backend/scripts/recompute_records.sql` for those exercises.

## 5. Rollback
Migrations here are forward-only, and the new views and functions refer to the new columns, so **the supported rollback is to restore the backup taken before applying** (`BACKUPS.md`: restore into a clean, freshly migrated database up to the previous migration, or a `pg_restore` of the dump). No data is lost that way except what was entered after the migration.

If you only need the old behaviour for the numbers, a soft rollback is possible without dropping anything: set the types back to weighted (`update exercises set exercise_type = 'weighted' where exercise_type <> 'weighted';`, which creates new revisions for those rows only). Weighted exercises then behave as before. The new columns, the new record rows and the wider `pr_kind` list can stay: they are unused. Do not drop `sets.duration_s` or `exercises.exercise_type` while the new views exist.
Records created under the new kinds stay in `personal_records` (records are history). Do not narrow `ck_personal_records_kind_values` again unless you delete those rows (do not).

## 6. Testing instructions (ALL PENDING, not run)
Needs PostgreSQL (17 locally), Python with `backend/fastapi/requirements-dev.txt`, as for earlier stages. Do not run against a hosted project.
1. Full run: `bash backend/tests/run.sh` (it builds `pfs_test` from all migrations, runs the vocabulary check, the shared vectors, every `*.test.sql` including the new `98_exercise_types.test.sql`, then `stage5.sh` which now also loads `sample_data_bodyweight.sql` and runs the pytest files including `test_bodyweight_reports.py`, and finally the restore verification).
2. Just the new pieces, after the database exists: `psql -v ON_ERROR_STOP=1 -d pfs_test -f backend/tests/98_exercise_types.test.sql`; `python backend/tests/run_vectors.py pfs_test` (expect the 27 new cases to pass beside the old ones); `python backend/tests/check_vocabulary_sync.py pfs_test`.
3. Things I would look at first if something fails: view column order or type errors in `create or replace view` (the existing columns must match exactly); the `on conflict` index expression in `pfs_add_pr`; the `max_added_weight` and `est_1rm` expectations in test 98 for the weighted-bodyweight sessions; the `141` and `360` totals in `test_bodyweight_reports.py`.
4. Manual: run `backend/scripts/review_exercise_types.sql` on a copy of your real data and check the candidate list makes sense; change one exercise type in the app and run `recompute_records.sql`; open a report for a period containing it.

## 7. Integration review (Claude A, 2026-12-15)
Run on a scratch PostgreSQL 16 (never your data): `bash backend/tests/run.sh` finished with **ALL TESTS PASSED** (migrations, vocabulary check, 77 vectors, every SQL test, 82 pytest, restore check). Changes made to Claude B's package:
1. `reports/excel.py` and `reports/pdf.py` in his ZIP were copies from before the Reports "sections" commit; copying them over would have removed the export sections (`SECTION_OF`). His changes were merged onto the current files instead.
2. `98_exercise_types.test.sql`: a PL/pgSQL variable named `x` made the fingerprint query ambiguous; renamed to `ss`.
3. `test_bodyweight_reports.py`: the PDF test now collapses white space (table cells wrap "Most reps in a set").
4. The migration is now safe to run twice (`add column if not exists`, constraints dropped before added, `create or replace`, `drop ... if exists`). Run twice on a scratch DB without error.
5. New `99_app_exercise_type_payloads.test.sql`: the exact payload shapes the Flutter app sends (old payload without the type, typed exercises, a bodyweight set with no weight, a timed set, refusals, a type edit) through `api_apply_operations`.
Still not verified: the migration on your real local database (view definitions against your real data).
