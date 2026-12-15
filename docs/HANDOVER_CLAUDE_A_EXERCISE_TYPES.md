# Handover to Claude A: exercise types (P4 backend)

Everything here is as built in `backend/supabase/migrations/20261215000100_exercise_types.sql`. Nothing is run yet. Contract details: `shared/api_contracts/exercise_types.md`; rules: `shared/calculation_specs/exercise_types.md`.
Names and meanings in your section 2 are kept exactly. The deviations are listed in section 9.

## 1. Schema
- `exercises.exercise_type text not null default 'weighted'`, values `weighted | bodyweight | weighted_bodyweight | assisted | duration` (vocabulary list `exercise_type`).
- `sets.duration_s integer` nullable, `>= 0`.
- **Existing exercise rows were not updated**, so they have no new revision. A local row without the key means `weighted`. Do not assume a pull will deliver the field for old rows.
- Old app builds keep working: a payload without the new fields is applied as before.

## 2. What a set means, per type (what the input screen must collect)
| Type | Weight field | Reps | Duration |
| --- | --- | --- | --- |
| weighted | load kg (as now) | as now | hide |
| bodyweight | hide (send nothing; NULL) | required | hide |
| weighted_bodyweight | "added load kg", optional; NULL/0 = none | required | hide |
| assisted | "assistance kg" (lower is better); 0 means no assistance; leave NULL if unknown | required | hide |
| duration | hide | optional | required, whole seconds |
Never send 0 for "not applicable" and never store a bodyweight on a set. NULL and 0 stay different (0 assistance is a recorded zero; it counts for records).

## 3. What the server refuses (per operation, `validation_failed`)
Completed `duration` set without `duration_s`; completed `bodyweight`, `weighted_bodyweight`, `assisted` set without `reps`; `duration_s < 0`; unknown `exercise_type`. Weighted sets are not checked. Validate on the phone first so a normal entry is never refused. Your fake server should enforce the same rules.
An exercise type can be edited later (normal edit with `base_rev`). Existing sets are never rewritten.

## 4. Personal records (`personal_records`, read-only for clients, written by the database)
Kinds by type (the first session of an exercise is the baseline; no record on it):
- weighted: `max_weight`, `est_1rm`, `session_volume`, `best_reps_at_weight` (unchanged).
- bodyweight: `max_reps`.
- weighted_bodyweight: `max_added_weight` (added load > 0), `est_1rm` (of the added load only), `best_reps_at_weight` (added load > 0), `max_reps`.
- assisted: `min_assistance`, `best_reps_at_weight` (same assistance).
- duration: `max_duration_s`.
- every type: `workout_volume`.
Field use: `max_reps` `value` = reps (and `reps`); `max_duration_s` `value` = seconds; `max_added_weight` `value` = `weight_kg` = added load; `min_assistance` `value` = `weight_kg` = lowest assistance, `previous_value` = the earlier HIGHER value. **For `min_assistance` lower is better**: show the improvement as `previous_value - value`.
Records are history; recomputation only adds or improves them. Label an `est_1rm` record of a weighted-bodyweight exercise "added load".

## 5. Analytics rules to mirror (offline code on the phone must follow these)
- Volume (`volume_kg`): weighted `weight x reps`; weighted_bodyweight `coalesce(added,0) x reps`; other types none. Totals of kg, reps and seconds are never added together.
- Session totals: `volume_kg` (external kg), `total_reps` (all completed working sets), `bodyweight_reps` (reps on bodyweight, weighted_bodyweight, assisted exercises), `duration_total_s`.
- Estimated 1RM (Epley, 1 to 12 reps): weighted of the load; weighted_bodyweight of the added load only (none when 0 or NULL); never for the other types.
- A working set counts when completed and (`reps >= 1` or `duration_s > 0`). Do not drop a set because its weight is NULL or 0. "A workout with no logged working set" must count timed sets.
- Trend per exercise (server only): measure `e1rm_kg` | `max_reps` | `max_duration_s` | `assistance_kg`. For assistance a NEGATIVE `change_pct` is an improvement and `signal` already says improving/declining.
- Suggestions: `calc_progression` with `exercise_type`. Test cases the Dart port must pass: `shared/test_vectors/progression_types.json` (19) and `trend_types.json` (8), plus the existing vectors.

## 6. Server read surface (new columns are appended to existing views)
`v_working_sets` (+`exercise_type`, `duration_s`); `v_exercise_session_best` (+`exercise_type`, `total_reps`, `working_sets`, `max_duration_s`, `total_duration_s`, `min_assistance_kg`); `v_exercise_session_stats` (+`exercise_type`, `max_reps`, `max_duration_s`, `total_duration_s`, `min_assistance_kg`, `prev_max_reps`, `prev_max_duration_s`, `prev_min_assistance_kg`); `v_weekly_exercise_volume` (+`exercise_type`, `total_duration_s`); `v_session_summary` (+`bodyweight_reps`, `duration_total_s`); `v_exercise_trends` (+`exercise_type`, `measure`).
Per-exercise `volume_kg` and `top_weight_kg` are NULL for types with no kg load; session totals use 0. NULL means "not applicable", so do not render it as 0.

## 7. Suggestions (`api_next_targets`)
Each item now also has `exercise_type`, `weight_meaning` (`load_kg` | `added_load_kg` | `assistance_kg` | null), `target_duration_s`. `suggested_weight_kg` is null for bodyweight and timed work.
Actions: existing `increase`, `add_reps`, `repeat`, `deload`, `review`, `no_history` plus NEW `reduce_assistance` (suggested_weight_kg = assistance to use, never below 0) and `add_duration` (`target_duration_s`). New reason codes `top_of_range_bodyweight`, `duration_progress`.

## 8. What the app has to build or change
1. Exercise editor/picker: an `exercise_type` field (default Weighted); show the meaning of the weight field per type (section 2). Send only the fields that apply.
2. Set entry per type, with local validation matching section 3; store and sync `duration_s`. Add `duration_s` to the local set model, the sync payload and the fake server.
3. Display per type: bodyweight reps, hold time, assistance, added load; never show a "0 kg" volume for bodyweight work. History/Home totals: external-kg volume, bodyweight reps and timed seconds as separate figures.
4. Phone-side calculations (records, e1RM, suggestions, week/session totals, "empty workout" rule) follow section 5, and pass the shared vectors.
5. After the owner changes the type of an exercise that has history: call `api_recompute_records(device_id, [exercise ids])`, then refresh the cached insights/progress (the insight cache is keyed on server answers). Tell the owner that earlier records made under the old type stay as history.
6. Reports screens: new fields in the summary JSON (`training.bodyweight_reps`, `training.duration_total_s`, `strength.exercises[].progress` etc., see the contract). Excel and PDF are made by the service.
7. Defaults: read a missing `exercise_type` as `weighted`. The built-in catalogue (144 exercises) is all `weighted` until the owner changes them; `backend/scripts/review_exercise_types.sql` lists candidates by equipment and name. No type is guessed by the server.

## 9. Deviations from your prompt (documented in `docs/BACKEND_EXERCISE_TYPES.md`)
- Function and view names corrected to the current backend (`pfs_detect_prs`, `pfs_add_pr`, `v_exercise_session_best` and others).
- No change to `pfs_dispatch` or `pfs_attach` was necessary.
- `volume_kg` includes the ADDED load of weighted-bodyweight sets (kg actually lifted beyond body weight); nothing else.
- Added server validation of the measure a set needs for the new types (can be dropped: trigger `d_pfs_set_measure_check`).
- `calc_trend` gained `lower_is_better`; `calc_progression` gained `exercise_type` and `duration_step_s`; `pfs_add_pr` gained a direction flag.
- `api_recompute_records` (app) and `pfs_recompute_records` (owner SQL) added for item 7 of your prompt.

## 10. Not done / pending
- Nothing was executed: migration, SQL tests, vectors, pytest and the restore check are all pending on the owner's machine.
- No `max_duration_s` goal metric. No ML. No change to the Flutter code (not mine to edit).
- The phone's own record/e1RM code is not in this repository snapshot I changed; it must be brought in line (section 8.4).
