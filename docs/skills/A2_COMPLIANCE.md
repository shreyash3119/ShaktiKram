# A2 compliance checklist (C2.1)
DONE = implemented in schema/validators/rules/vectors. SPEC = specification only (delivery and persistence are Claude A/B).
| A2 item | Ruling | Status | Where |
|---|---|---|---|
| 1.1 | Verified and attested stay separate (`highest_verified_stage_key`, `highest_attested_stage_key`); UI never merges them | DONE | RULES 8; every extension vector |
| 1.2 | Undated `bodyweight_kg` only when `bodyweight_series` is empty; never for an earlier set | DONE | RULES 5/18.3; skills_common; synth_10, synth_29-30 |
| 1.3 | `historical_exceeds_current` gap >= 2, proposed | DONE | policy field; hs_12 (below gap), mu_13 (above) |
| 1.4 | Mastery needs the complete session prescription per date | DONE | RULES 10; all five skills |
| 1.5 | `_other` reserved; no KB key may start with `_` | DONE | validate_kb + selftest; RULES 18.4 |
| 1.6 | Protected replace/remove -> `PROTECTED_BY_OTHER_SKILL` note; restriction removals exempt; notes not counted in cap | DONE | RULES 13/18.7; merge_03, 04, 09 |
| 1.7 | Load metrics not allowed on duration exercises | DONE | metric_contract; validate_kb; selftest |
| 1.8 | Epley, reps 1..12, one rep = weight, reps > 12 no estimate, 2 decimals, weighted only | DONE | metric_contract; RULES 18.2; synth_18-19, 25-28; selftest |
| 1.9 | `confidence_high_min_sessions` counts distinct dates | DONE | RULES 9 |
| 1.10 | Additive fields accepted | DONE | RULES 8/14 |
| 1.11 | Synthetic KBs only in `shared/test_vectors/skills/synthetic_kb/` | DONE | validate_kb; selftest; RULES 18.5 |
| 2.1 | E1RM vectors for reps 12, 13, 1 and validator rule | DONE | synth_25-28; selftest |
| 2.2 | Weighted holds not trackable; removed from the synthetic KB and docs | DONE | metric_contract notes; skill limitations |
| 2.3 | Stage `advance_when.min_sessions`: definition, `partially_verified`, `dates_current`/`dates_required`, invalid on attested-only groups, unilateral and any_of vectors | DONE | RULES 18.6; stage schema; validate_kb; synth_31-37 |
| 2.4 | `dismissal_key`, contextual validity, `dismissal_days: 30` proposed | DONE | RULES 18.7; recommendation_rules.json `merge`; merge_10-17 |
| 2.5 | Activation-based notification identity, baseline silence, pause/resume, maintenance lapse, Android ids | SPEC | RULES 18.8 |
| 5 (a-e) | No load on durations; variants separate keys; approved equipment keys only; catalogue name-check by B; bar skills use `pull_up_bar` | DONE | exercises.json notes/`catalogue`; B_MIGRATION_NOTES.md |
