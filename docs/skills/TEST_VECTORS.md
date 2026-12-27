# Test vector index (C2.2)

Machine-checked by `validate_vectors.py` (schema, references, checkpoint arithmetic for nine metrics, `mastered`, stage `dates_current`, extension scalars, ids and `dismissal_key`, recommend/merge invariants). Hand-derived and UNEXECUTED: estimated stage, confidence, stage statuses, skips, `stages[].basis`, recommendation and merge selection/order.

| File | Function | Cases |
|---|---|---|
| `assess_skill.dragon_flag.extension_v1.json` | assessSkill+extension_v1 | 10 |
| `assess_skill.dragon_flag.json` | assessSkill | 10 |
| `assess_skill.freestanding_handstand.extension_v1.json` | assessSkill+extension_v1 | 14 |
| `assess_skill.freestanding_handstand.json` | assessSkill | 14 |
| `assess_skill.front_lever.extension_v1.json` | assessSkill+extension_v1 | 16 |
| `assess_skill.front_lever.json` | assessSkill | 16 |
| `assess_skill.full_planche.extension_v1.json` | assessSkill+extension_v1 | 10 |
| `assess_skill.full_planche.json` | assessSkill | 10 |
| `assess_skill.handstand_push_up.extension_v1.json` | assessSkill+extension_v1 | 10 |
| `assess_skill.handstand_push_up.json` | assessSkill | 10 |
| `assess_skill.l_sit.extension_v1.json` | assessSkill+extension_v1 | 22 |
| `assess_skill.l_sit.json` | assessSkill | 22 |
| `assess_skill.pistol_squat.extension_v1.json` | assessSkill+extension_v1 | 19 |
| `assess_skill.pistol_squat.json` | assessSkill | 19 |
| `assess_skill.strict_bar_muscle_up.extension_v1.json` | assessSkill+extension_v1 | 15 |
| `assess_skill.strict_bar_muscle_up.json` | assessSkill | 15 |
| `assess_skill.synth_metrics.extension_v1.json` | assessSkill+extension_v1 | 14 |
| `assess_skill.synth_metrics.json` | assessSkill | 36 |
| `merge_recommendations.json` | mergeRecommendations | 19 |
| `recommend.dragon_flag.context_v1.json` | recommend+context_v1 | 2 |
| `recommend.freestanding_handstand.context_v1.json` | recommend+context_v1 | 3 |
| `recommend.front_lever.context_v1.json` | recommend+context_v1 | 4 |
| `recommend.full_planche.context_v1.json` | recommend+context_v1 | 2 |
| `recommend.handstand_push_up.context_v1.json` | recommend+context_v1 | 2 |
| `recommend.l_sit.context_v1.json` | recommend+context_v1 | 9 |
| `recommend.pistol_squat.context_v1.json` | recommend+context_v1 | 7 |
| `recommend.strict_bar_muscle_up.context_v1.json` | recommend+context_v1 | 4 |

C2.2 adds full_planche, dragon_flag and handstand_push_up (10 assessment + 10 extension + 2 recommendation cases each) and merge_18/19 (shared hollow_body_hold, shared wrist_prep). Earlier mappings (C1.1, C2.1) still hold. Not covered for the three new skills: regression-after-break and shared-exercise merge beyond merge_18/19 (essential vectors only).
