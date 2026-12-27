# A1 compliance checklist (C1.1)

Legend: DONE = implemented in data/spec/vectors; FLAG = implemented with a deviation or ambiguity listed in ARCHITECTURE_QUESTIONS.md; N/A = outside Claude C scope (B/A implement).
| A1 item | Decision | Status | Where |
|---|---|---|---|
| Q1 | Side-specific exercise keys; parent resolves to both rows; unsided can disprove only | DONE | exercises.json (`sides`, `side_of`), checkpoint `side_requirement`, RULES 3.6, 12; vectors pistol_05-07,16,19, rec_pistol_01-07 |
| Q2 | `bodyweight_series`; latest on/before set date; none -> unverified | DONE (FLAG: undated `bodyweight_kg`) | RULES 5; synth_08-10 |
| Q3 | Hold targets in notes in V1; `hold_s` kept; never seconds as reps | DONE | stage prescriptions, validate_kb (duration needs hold_s), RULES 12 |
| Q4 | Paths; file metadata; keyed-subset; wrappers; no evaluateCheckpoint vectors | DONE | package layout; RULES 14; test_vector schema |
| Q5 | Extensions additive; no corrective milestone events; override semantics | DONE | RULES 7-8, 13a |
| Q6 | context fields, `split_days`, ids, parent keys, reposition context | DONE (FLAG: raw mapped keys, `_other`) | RULES 12; recommendation_rules.json `context` |
| Q7 | No new muscles; substitutions recorded; equipment additions; existing rows marked | DONE | exercises.json `catalogue`, `missing_vocabulary`, equipment_additions.json, B_MIGRATION_NOTES.md |
| Q8 | n-th best per side; `min_sessions` = distinct local dates; policy proposed | DONE (FLAG: confidence in dates) | RULES 3.4, 9, 10 |
| Q9 | Effective type passed; mismatch ignored (`TYPE_MISMATCH`) | DONE | RULES 2; vectors synth_20; ext reason codes |
| 2.1 | Estimate / verified / historical separate; never merged | DONE (FLAG: attested kept apart from verified) | RULES 8; ext vectors for every case |
| 2.2 | Current engagement decides; stale re-entry advisory; `historical_exceeds_current` | DONE (FLAG: gap = 2) | RULES 7-8; l_sit_05,06,18,19,22; pistol_11 |
| 2.3 | Per-side mastery dates; unsided never counts; `sets_scope` | DONE (FLAG: date qualification) | RULES 10; l_sit_20,21; pistol_18,19 |
| 2.4 | `continue` kind, `ALREADY_IN_SPLIT`, `day_label`, `next_checkpoint_key`, `split_days` | DONE | rule RR11; rec_l_sit_01,09; rec_pistol_02 |
| 2.5 | `mergeRecommendations` spec and vectors (dedupe, protection, cap 3, ids) | DONE (FLAG: protected -> visible note; RR12 exempt) | RULES 13; merge_recommendations.json (10 cases) |
| 2.6 | Nine metrics, direction table, `min_reps`, `min_hold_s`, e1rm weighted only, `<=` for assistance, no `==` | DONE (FLAG: e1RM formula, duration weight) | metric_contract.json; RULES 4; synthetic vectors (24) |
| 3 | Compatibility items | DONE | runs from bundled data; no DB columns |
| 4.1-4.4 | Instructions for C1.1; other six skills not started | DONE | this package |
| O1 | Separate left/right rows | DONE | Q1 |
| O2 | Everything proposed until KB freeze | DONE | all `status: proposed`; validate_kb rejects `approved` |
| O3 | Mastery sets in one session; repeatability by distinct dates; progression stays window | DONE | `sets_scope`; validate_kb enforces session scope for mastery |
| O4 | `hold_s` kept; notes in V1 | DONE | see Q3 |
| O5 | Equipment keys approved; no new muscles | DONE | B_MIGRATION_NOTES.md |
| O6 | Type corrections need per-exercise owner confirmation | DONE (spec) | `catalogue.note`, TYPE_MISMATCH |
| O7 | Max three actionable cards across skills | DONE | merge policy `max_actionable_cards: 3` |
| O8 | Skill notifications, deduplicated, active skills only | DONE (spec only) | RULES 13a; delivery is N/A (A/B) |
| O9 | Reuse equipment availability; available unless unavailable | DONE | context `equipment_available` null = all |
| O10 | Technique-dependent mastery needs self-confirmation | DONE | mastery requires a self_report checkpoint (validate_kb) |
| Owner 4A-I | Output distinctions, stale re-entry, bodyweight, unilateral, mastery, metrics, vocabulary, recommendations, merge | DONE | see rows above |
| Owner 6 | Package structure | DONE | application/assets/skills, shared/test_vectors/skills, shared/skills_tools, docs/skills |
| Owner 7 | Validators run; categories separated | DONE | MANIFEST.md, RULES 17 |
