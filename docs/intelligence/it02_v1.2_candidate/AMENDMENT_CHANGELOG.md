# IT-02 v1.2 Candidate Configuration Amendment

**Status:** `CANDIDATE_NOT_ACTIVATED` (stored under `docs/intelligence/it02_v1.2_candidate/`; **NOT** integrated into `application/assets/intelligence/`).
**Frozen IT-02 v1.1:** Preserved untouched byte-for-byte.
**Unchanged:** All scientific formulas, coefficients, RFM parameters, thresholds, parity expected outputs, `eligible`, `licence_ok`, `active` (all `false`), `personal_active` (all `false`), `recommendation_eligible` (all `false`), `restriction_codes`, `disclosure_ids`.

## Field-Level Before/After Ledger

| Output | Field | Before (v1.1) | After (v1.2 candidate) | Evidence |
|---|---|---|---|---|
| `m1/f01_e1rm_kg` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f02_session_best_e1rm_kg` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f03_f05_f06_f10_personal_records` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f04_rel_strength` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f07_session_volume_load_kg` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f08_relative_intensity` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f09_exposure_frequency` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f07_volume_f08_intensity_f09_freq` | `deployment_flags.implemented` | `false` | `true` | IT-04 grouped alias + M1 parity 41/41 |
| `m1/f11_theil_sen_trend` | `deployment_flags.implemented` | `false` | `true` | IT-04 + Batch 6.3 M1 parity 41/41 |
| `m1/f14_plateau_and_o3_hgbt` | `gate_ids` | `['DM1-12', 'M1-014', 'M1-002']` | `['DM1-12', 'M1-014/M1-002']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |
| `m2/checkin_descriptive_summary` | `deployment_flags.implemented` | `false` | `true` | IT-08 + Batch 6.3 M2 parity 13/13 (zero blocking gates) |
| `m2/b1_b2_recovery_baselines` | `gate_ids` | `['D-E14', 'M2-PMD-003', 'D-F09_FUTURE_REDESIGN']` | `['D-E14_PMDATA', 'D-E14_SOCCERMON', 'M2-PMD-003', 'D-F09_REDESIGN']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |
| `m3/m01_direct_m02_indirect_exposure` | `deployment_flags.implemented` | `false` | `true` | IT-07 + Batch 6.3 M3 parity 15/15 |
| `m3/m01_direct_m02_indirect_exposure` | `gate_ids` | `['D-F06_SEMANTIC_AUDIT', 'M3-012']` | `['D-F06_AUDIT', 'M3-012']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |
| `m3/m05_m06_frequency_diversity` | `deployment_flags.implemented` | `false` | `true` | IT-07 + Batch 6.3 M3 parity 15/15 |
| `m3/m05_m06_frequency_diversity` | `gate_ids` | `['D-F06_SEMANTIC_AUDIT', 'M3-012']` | `['D-F06_AUDIT', 'M3-012']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |
| `m3/m07_m08_delta_consistency` | `deployment_flags.implemented` | `false` | `true` | IT-07 + Batch 6.3 M3 parity 15/15 |
| `m3/m07_m08_delta_consistency` | `gate_ids` | `['D-F06_SEMANTIC_AUDIT', 'M3-012']` | `['D-F06_AUDIT', 'M3-012']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |
| `m3/m13_m14_context_sufficiency` | `deployment_flags.implemented` | `false` | `true` | IT-07 + Batch 6.3 M3 parity 15/15 |
| `m3/m13_m14_context_sufficiency` | `gate_ids` | `['D-F06_SEMANTIC_AUDIT', 'M3-012']` | `['D-F06_AUDIT', 'M3-012']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |
| `m3/r1_r6_muscle_rules` | `deployment_flags.implemented` | `false` | `true` | IT-07 + Batch 6.3 M3 parity 15/15 |
| `m3/r1_r6_muscle_rules` | `gate_ids` | `['D-F06_SEMANTIC_AUDIT', 'M3-012', 'M3-013']` | `['D-F06_AUDIT', 'M3-012', 'M3-013']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |
| `m4/bmi_whtr_weight_trends` | `deployment_flags.implemented` | `false` | `true` | IT-05 + Batch 6.3 M4 parity 19/19 |
| `m4/bmi_whtr_weight_trends` | `gate_ids` | `['OD-08_HEIGHT_CONFIRMED_174CM']` | `[]` | Moved owner ref ['OD-08_HEIGHT_CONFIRMED_174CM'] to `owner_decision_refs` |
| `m4/rfm_recal_bf_fm_ffm` | `deployment_flags.implemented` | `false` | `true` | IT-05 + Batch 6.3 M4 parity 19/19 |
| `m4/rfm_recal_bf_fm_ffm` | `gate_ids` | `['M4-032', 'M4-033', 'D-F08_REAL_SEX_WAIST']` | `['M4-032/M4-033', 'D-F08_REAL_INPUTS']` | Canonical alias reconciliation (restriction semantics preserved/tightened) |

## Compatibility & Intake Notes
- `method_registry_v1.2.json` uses schema prefix `skx_method_registry_v1.`, already accepted by Dart `MethodRegistry.parse(...)`.
- `OD-08_HEIGHT_CONFIRMED_174CM` moved from `gate_ids` to `owner_decision_refs` on `m4/bmi_whtr_weight_trends` (zero raw cross-reference mismatches).
- `D-E14` expanded to **both** `D-E14_PMDATA` and `D-E14_SOCCERMON` (preserves strict licensing semantics).
- `m2/checkin_descriptive_summary` now reflects `implemented: true` with zero blocking gates while keeping `active: false`.
- Future authorized production intake must update `application/assets/intelligence/`, `artifact_checksum_test.dart`, and `backend/fastapi/app/reports/intelligence.py` together.
