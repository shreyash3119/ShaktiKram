# Notes for Claude B (KB-only phase: nothing in the repository was modified)

## Equipment (O5, approved, additive)
Add to the repository equipment list/seed: `parallettes`, `rings`, `wall`, `box_step`, `suspension_trainer` (labels in `shared/skills_tools/vocabulary/equipment_additions.json`); Claude A adds one grouping line. Until then the validator merges the additions with the repository list. Pilot exercises that use new keys: `box_pistol_squat` (+ `_left`, `_right`) and `deep_step_up` use `box_step`; `ankle_dorsiflexion_rock` uses `wall`. No pilot exercise uses `parallettes`, `rings` or `suspension_trainer`. No new muscles (V1); substitutions are recorded in each skill's `missing_vocabulary` and are not exact anatomical equivalents.

## Catalogue (A1 Q7, verified by Claude A)
Reuse, do NOT reseed (keep their stable ids): hanging_knee_raise, hanging_leg_raise, bodyweight_squat. Their stored `exercise_type` may differ from the KB type; the adapter passes the effective type and a mismatch is ignored (`TYPE_MISMATCH`) until the owner confirms a per-exercise type change (O6). Never convert silently.
New seeds verified absent by A1: hollow_body_hold, pike_compression_lift.
New seeds not reported by A1 (name-check for custom duplicates first, then seed idempotently): 20 rows: foot_supported_l_sit, tuck_l_sit, single_leg_l_sit, l_sit, support_hold, split_squat, split_squat_left, split_squat_right, assisted_pistol_squat, assisted_pistol_squat_left, assisted_pistol_squat_right, box_pistol_squat, box_pistol_squat_left, box_pistol_squat_right, pistol_squat, pistol_squat_left, pistol_squat_right, deep_step_up, shrimp_squat, ankle_dorsiflexion_rock. The 8 side rows (`*_left`, `*_right`) are built-in catalogue rows (A1 Q1).

## Engine input and output changes to implement
- Input: `bodyweight_series [{local_date, kg}]` (ascending, from body_measurements weight rows); `bodyweight_kg` retained (RULES 5).
- Checkpoint fields: `sets_scope` (window|session), `min_reps`, `min_hold_s`, `side_requirement`; metrics per `application/assets/skills/rules/metric_contract.json` (operators `>=` `>` `<=` `<`, no `==`).
- Output: `placement_basis`, `historical_exceeds_current` and the additive fields in RULES 8/14; recommendation kind `continue`; per-recommendation `priority`, `skill_key`, `resolved_exercise_keys`, `replaces_resolved_keys`, `day_label`, `next_checkpoint_key`.
- Context: `split_days`, `protected_exercise_keys` (RULES 12). New pure function `mergeRecommendations` (RULES 13).
- Mastery repeatability = distinct `local_date`s with ONE session holding the complete prescription, per side (RULES 10).
- Hold targets go into template notes text in V1 (O4); never encode seconds as reps.
- Run `shared/test_vectors/skills/*.json` (keyed-subset matching, RULES 14). Expected outcomes for estimated stage, confidence, stage statuses, skips, recommendations and merge are hand-derived: a failing vector may be a fixture error, report it.

## C2.1 additions for Claude B
- Seed the 33 new exercise rows (see `catalogue` in exercises.json; name-check first, reuse equivalent rows). Vocabulary-only rows: `kipping_bar_muscle_up`, `ring_muscle_up`.
- Implement: stage `advance_when.min_sessions` (RULES 18.6) with output `dates_current`/`dates_required`; mastery `dates_*`; `dismissal_key` and contextual dismissal in `mergeRecommendations` (18.7); activation baseline/notification identity (18.8, extended `showNow` ids 8000-8999); E1RM limits (18.2); undated bodyweight only with an empty series (18.3); reject duration + load metrics (18.1).
- Adapter: pass mapped keys as mapped and `_other` for unmapped rows; add a test that bundled `application/assets/skills` contains no synthetic key.

## C2.2 additions for Claude B
Seed 21 more exercise rows (push_up and decline_pike_push_up likely already exist: name-check first). New equipment use: `parallettes` (deficit_wall_handstand_push_up), plus existing approved keys. `handstand_push_up.dependencies` is advisory metadata, not a gate.
