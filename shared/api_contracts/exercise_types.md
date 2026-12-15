# Exercise types: entities, views and functions (P4)

Written through `api_apply_operations` and read through Supabase REST, as in `stage1_functions.md`. Rules: `shared/calculation_specs/exercise_types.md`.

## Writable fields
| Entity | Field | Rule |
| --- | --- | --- |
| `exercises` | `exercise_type` | `weighted` (default), `bodyweight`, `weighted_bodyweight`, `assisted`, `duration`. Anything else: `validation_failed`. Editable at any time (an edit sends `base_rev`). |
| `sets` | `duration_s` | integer seconds, nullable, `>= 0`. |

A payload without the new fields is accepted exactly as before. An existing exercise row is `weighted`; **existing rows were not touched, so they carry no new revision and an app that has not pulled a change for them has no `exercise_type` key: read a missing value as `weighted`.**

## What the server refuses (`validation_failed`, per operation)
- a completed set of a `duration` exercise without `duration_s`;
- a completed set of a `bodyweight`, `weighted_bodyweight` or `assisted` exercise without `reps`;
- `duration_s < 0`, or an unknown `exercise_type`.
Weighted exercises are not checked (old behaviour). The check runs on insert and when `reps`, `duration_s` or `completed` change.

## Views (new columns are appended; existing columns are unchanged)
| View | New columns |
| --- | --- |
| `v_working_sets` | `exercise_type`, `duration_s`. A set is listed when completed, `working`, and (`reps >= 1` or `duration_s > 0`); weight may be NULL. |
| `v_exercise_session_best` | `exercise_type`, `total_reps`, `working_sets`, `max_duration_s`, `total_duration_s`, `min_assistance_kg`. `best_e1rm_kg`, `top_weight_kg`, `volume_kg` are NULL for types that have none. |
| `v_exercise_session_stats` | `exercise_type`, `max_reps`, `max_duration_s`, `total_duration_s`, `min_assistance_kg`, `prev_max_reps`, `prev_max_duration_s`, `prev_min_assistance_kg`. `volume_kg` and `top_weight_kg` are NULL for types without a kg load. |
| `v_weekly_exercise_volume` | `exercise_type`, `total_duration_s`. `volume_kg` NULL for types without a kg load. |
| `v_session_summary` | `bodyweight_reps` (reps on bodyweight, weighted-bodyweight and assisted exercises), `duration_total_s`. `volume_kg` is external-load kg only. |
| `v_exercise_trends` | `exercise_type`, `measure` (`e1rm_kg`, `max_reps`, `max_duration_s`, `assistance_kg`). For `assistance_kg` a negative `change_pct` is an improvement. |

## Records (`personal_records`, read-only for clients)
New `kind` values: `max_reps`, `max_duration_s`, `max_added_weight`, `min_assistance`. `min_assistance`: `value` = lowest assistance (kg), `previous_value` = the earlier, higher value, lower is better.
`max_reps`: `value` and `reps` = reps. `max_duration_s`: `value` = seconds. `max_added_weight`: `value` and `weight_kg` = added load. Existing kinds are unchanged.

## Functions
| Function | Change |
| --- | --- |
| `api_next_targets(p_exercise_ids, p_on)` | per exercise also `exercise_type`, `weight_meaning` (`load_kg`, `added_load_kg`, `assistance_kg`, null), `target_duration_s`. `suggested_weight_kg` is null for bodyweight and timed work. New `action` values `reduce_assistance`, `add_duration`. |
| `api_recompute_records(p_device_id, p_exercise_ids = null)` | new. Owner and registered device. Re-checks records of completed sessions with sets of those exercises. Returns `{ records_changed }`. Idempotent. |
| `pfs_exercise_measure(type)`, `pfs_set_volume(type, weight, reps)`, `pfs_set_e1rm(type, weight, reps)` | new helpers (callable by the owner; the views use them). |

## Reports (`/api/v1/reports/summary`, Excel, PDF)
`training`: new `bodyweight_reps`, `duration_total_s` (and `total_reps`, `duration_total_s` in each `weekly` row). `volume_kg` is external-load kg only.
`strength.exercises[]`: new `exercise_type`, `max_reps`, `total_reps`, `max_duration_s`, `total_duration_s`, `lowest_assistance_kg`, `first_*`/`last_*` of each measure, and `progress`: `{ measure, first, last, change_pct, lower_is_better }`.
`volume_kg` is null for exercises without a kg load. New observation codes: `bodyweight_work`, `reps_change`, `duration_change`, `assistance_change`.
