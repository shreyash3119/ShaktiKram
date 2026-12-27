# D-F06 Native Muscle Mapping Audit (v1.0)

**Overall Status:** `CONDITIONAL_STRUCTURAL_PASS_SEMANTIC_REVIEW_REQUIRED`  
**Generated:** `2026-12-23T10:32:02.058673+00:00`  

> Structural completeness (`151/151` mapped, `0` conflicts, `219/219` working sets covered) **does NOT automatically prove physiological validity** of `primary → direct` / `secondary → indirect` equivalence. `D-F06` remains **conditional** until semantic sign-off.

| # | Check | Status | Key Evidence |
|---|---|---|---|
| 1 | Primary coverage | `PASS` | `144/144` non-custom & `7/7` custom have `≥1` primary |
| 2 | Taxonomy & groups | `PASS_WITH_NOTE` | `29` vocab muscles (`0` unknown), `6` coarse vocab groups vs `13` Dart body-map groups, `no_body_map_shape=['adductors']` |
| 3 | Role semantics | **`SEMANTIC_REVIEW_REQUIRED`** | `154` primary, `283` secondary, `0` indirect; `abductors` (`2` links) mapped to `glutes` in Dart map vs `legs` in `muscles.json` |
| 4 | Duplicates / conflicts | `PASS` | `0` exact duplicates, `0` conflicting role pairs |
| 5 | Sub-head consistency | `PASS` | `28/28` shaped muscles have sub-head entries (`0` missing/extra) |
| 6 | Custom exercises | `REVIEW_PROVENANCE` | `7` custom exercises (`Barbell bent over rows, Cable pullover, Forearm dumbell curl, Reverse Forearm curl, Dumbbell lateral raise, Machine Hamstring curl, Dumbell shrugs`) |
| 7 | Adductors (`OD-06`) | `PASS_PER_OD06` | `11` links (`8` working sets) tracked as `exposure_only` (not drawn) |
| 8 | Real workout coverage | `PASS_STRUCTURAL` | `219/219` native-mapped (`0` unmapped) vs `13/225` exact external catalogue match |
| 9 | 4w → weekly target | `PASS_CONTRACT` | `stored_4w / 4.0` (`12 → 3.0`); live `muscle_targets` absent (`0` rows) |
