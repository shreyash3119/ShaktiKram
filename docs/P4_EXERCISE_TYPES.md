# P4 — Exercise types and bodyweight analytics (app side)

Status: **app part done, backend part (Claude B) pending.** Nothing here is compiled or run: no Flutter SDK was available.

## The contract (shared with Claude B, see his prompt)
- `exercises.exercise_type` text, default `weighted`: `weighted | bodyweight | weighted_bodyweight | assisted | duration`.
- `sets.duration_s` integer, seconds.
- `sets.weight_kg` means: weighted = the load; bodyweight = left out (NULL); weighted_bodyweight = added load (NULL/0 = none);
  assisted = assistance, lower is better; duration = left out. **Left out is not 0.**
- No bodyweight snapshot is stored on a set. Units are never mixed (kg, reps and seconds stay separate measures).

## What the app does now
| Area | Change |
|---|---|
| Model | `Exercise.exerciseType` (missing = weighted), `LoggedSet.durationSeconds`; `exercise_type.dart`, `exercise_sets.dart` hold every per-type rule in one place |
| Exercise form | "How it is logged" chips in both layouts. On edit the type is sent only if it changed |
| Logging | Fields follow the type: kg+reps / reps / +kg(optional)+reps / assist kg(optional)+reps / time (`45`, `1:30`) |
| Edit set, finished-workout dialog, builder "last", summary | use `setText` / `setShort` |
| PRs, best set | weighted = e1RM; bodyweight = reps; weighted bodyweight = added load e1RM (else reps); assisted = least assistance then reps; duration = longest time |
| Volume (kg) | only weighted and added load. Bodyweight reps, assistance and time never become kg |
| Muscle sets (28-day) | bodyweight/assisted/timed working sets now count (they were dropped before) |
| Strength change, e1RM charts | only types where a 1RM means something (`hasE1rm`) |
| New helpers | `repSessions`, `repChange` in `progress_math.dart` (not yet drawn, see Pending) |

## Compatibility with a server that is not migrated yet
- A weighted exercise and a weighted set are sent **exactly as before** (no new keys).
- `exercise_type` is sent only for non-weighted exercises, `duration_s` only for timed sets. Until Claude B's migration is
  applied the server refuses them as "unknown or protected field". That is the `serverBehind` kind from the earlier patch:
  the operation is kept and retried automatically (20 min, doubling to 12 h). Nothing is discarded.
- Bodyweight sets omit `weight_kg`; the server column is already nullable, so these need no migration at all.
- Local DB: no schema change (records are JSON). Existing data keeps working: every old exercise reads as weighted.

## Pending, depends on Claude B (not assumed)
1. Migration for `exercises.exercise_type` and `sets.duration_s`, then the audit script run on the local Supabase.
2. Server PR kinds. The exercise screen reads `max_reps`, `max_duration_s`, `max_added_weight` (names are from the
   prompt; **verify against his ZIP**). `min_assistance` is not shown yet.
3. Server views/volume: weighted-load volume plus separate reps/time totals, and `v_working_sets` no longer requiring a weight.
4. Recomputing history after the migration, and the owner's review of any exercise that should not stay `weighted`.

## Pending on the app side (P4b, next patch)
- Progress → Strength: draw `repSessions` / `repChange` for non-weighted exercises (reps, time, assistance trends).
- `progress_screen.dart` / `report_sections.dart` / `progress_strength.dart` weight text for non-weighted exercises.
- Editing a weighted-bodyweight or assisted set cannot clear an already recorded kg back to "none" (an edit sends values only).

## Integration checklist for Claude B's ZIP
1. Diff his migration against the contract above (column names, default, CHECK values, nullability, `duration_s` range).
2. Check the field-key check (`pfs_check_payload_keys`) accepts both new columns for exercises and sets.
3. Compare his PR kind names and units with the list above; align the app, not the other way, unless his are wrong.
4. Confirm volume views do not multiply assistance by reps.
5. Apply order: his backend patch first (migration, then audit), then this app patch. Back up before the migration.

## Manual test list
1. Create a Bodyweight exercise (Pull-up): log 10 and 8 reps with no weight field. It saves; the list shows `10 reps`.
2. Create a Duration exercise (Plank): log `45`, then `1:30`. A time of `0` or `1:75` is refused.
3. Weighted bodyweight (Weighted dip): log `+10` kg, and one set with the field empty (`BW × n`).
4. Assisted (Assisted pull-up): log `assist 30` kg; the next workout offers the last assistance.
5. Old weighted exercises behave exactly as before (kg + reps, e1RM, PRs).
6. Before the backend migration: the new sets sync as "waiting for server" and retry later; nothing is lost.
7. Progress → Muscles counts bodyweight sets in the 28-day totals.

## Status after Claude B's backend (2026-12-15)
Checked against his package (details in `docs/BACKEND_EXERCISE_TYPES.md` section 7, and `HANDOVER_CLAUDE_A_EXERCISE_TYPES.md`):
- Column names, values, nullability and NULL-vs-0 rules match the app. Record kinds `max_reps`, `max_duration_s`, `max_added_weight`, `min_assistance` match what the exercise screen reads. Volume (weighted load plus added load of weighted bodyweight) matches `loadVolume`.
- The server refuses a completed timed set without `duration_s` and a completed bodyweight/weighted-bodyweight/assisted set without reps; the app validates the same before saving, and the fake test server enforces it.
- `99_app_exercise_type_payloads.test.sql` pushes the app's exact payloads through the sync API.
Still open: `min_assistance` display (lower is better, improvement = previous_value − value); calling `api_recompute_records` after an exercise type is changed (the owner can run `backend/scripts/recompute_records.sql`); the phone's own suggestion rules for the new `reduce_assistance` / `add_duration` actions are server-side only for now; P4b charts.
Apply order: backend patch (`P4-backend-claude-b.patch`), back up and apply the migration, then this patch.
