# SKX — Intelligence/ML Integration & Validation Final Report

**Date:** 2026-12-27  
**App Version Installed on Phone:** `1.1.0+101` (`com.shaktikram.shaktikram`, SQLite `databaseVersion = 6`, Skills V7 reservation preserved)  
**Official ML Progress:** **20/24** (unchanged; no unresolved Phase F milestones closed)  
**Authoritative Assets:** Promoted `method_registry_v1.2.json` (`skx_method_registry_v1.2`, 19 outputs), `restriction_config_v1.2.json` (13 gates), `disclosures_v1.0.json` (12 disclosures), `rfm_recal_inference_params_v1.0.json` (SHA-256 `f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3` — exact match with `ShaktiKram_ML/artifacts/model4_phase_e/run_v1.0/`). Frozen IT-02 v1.1 files remain archived byte-for-byte side-by-side (`docs/intelligence/it02/`, 44 manifest entries, `SKX_Phase_F_IT02_Scientific_Reference_v1.1.zip`).

---

## A. Model and Output Status (`skx_method_registry_v1.2`, 19 outputs)

Every output keeps `active: false` and `recommendation_eligible: false` in the registry and defaults to off in `IntelligenceFeatureFlags.allInactive`.

| Model / Output ID | Class / Method Type | Artifact / Calc | App Integration | Tech Validation | Scientific / Gate Status | UI / Report Wiring | Activation Eligibility | Remaining Blockers |
|---|---|---|---|---|---|---|---|---|
| `m1/f01_e1rm_kg` | `deterministic_calc` | Pure Dart formula | Full (adapter, repo, provider, composer) | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Progress > Strength, Home/Reports composer | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f02_session_best_e1rm_kg` | `deterministic_calc` | Pure Dart formula | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Progress > Strength direct card + composer | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f03_f05_f06_f10_personal_records` | `deterministic_calc` | Pure Dart causal PRs | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Composer (read-only; stored PRs untouched) | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f04_rel_strength` | `deterministic_calc` | Pure Dart ratio | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Composer | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f07_session_volume_load_kg` | `deterministic_calc` | Pure Dart sum | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Composer (dedupes grouped alias) | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f08_relative_intensity` | `deterministic_calc` | Pure Dart ratio | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Composer | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f09_exposure_frequency` | `deterministic_calc` | Pure Dart count | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Composer | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f07_volume_f08_intensity_f09_freq` | `deterministic_calc` | Grouped alias | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Deduplicated when explicit members present | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f11_theil_sen_trend` | `deterministic_calc` | Pure Dart Theil–Sen | Full | PASS (parity 41/41) | `impl/elig/lic=True`, `active=False` | Progress > Overview direct card + composer | Gate-blocked | `D-F07_TYPE_CONFIRM` (OPEN) |
| `m1/f14_plateau_and_o3_hgbt` | `research_prediction` (trained ML `.joblib` in `ShaktiKram_ML` only, excluded from app) | Excluded research binary | Disabled stub only | Contract PASS | `impl/elig/lic/act=False` (`research_only`) | Hard-blocked in flags, composer & FastAPI | **Blocked / Not eligible** | `DM1-12`, `M1-014/M1-002` (OPEN) |
| `m2/checkin_descriptive_summary` | `measured` (descriptive 1–5 log) | Pure Dart | Full | PASS (parity 13/13) | `impl/elig/lic=True`, `active=False`, 0 gates | Lifestyle > Recovery (`DescriptiveWellnessCard`), composer, Reports POST | **Eligible for Stage 1 owner activation** (flag off by default) | Owner opt-in (`active` stays `false` in registry) |
| `m2/b1_b2_recovery_baselines` | `statistical_baseline` | Disabled stub | Disabled stub only | Contract PASS (13/13) | `impl/elig/lic/act=False` | Hard-blocked in flags, composer & FastAPI | **Blocked / Not eligible** | `D-E14_PMDATA` (`BLOCKED_COMMERCIAL`), `D-E14_SOCCERMON`, `M2-PMD-003`, `D-F09_REDESIGN` |
| `m3/m01_direct_m02_indirect_exposure` | `deterministic_calc` | Pure Dart | Full | PASS (parity 15/15) | `impl=True`, `elig=False`, `lic=True`, `act=False` | Progress > Muscles note + composer | Gate-blocked | `D-F06_AUDIT` (`CONDITIONAL`), `M3-012` (OPEN) |
| `m3/m05_m06_frequency_diversity` | `deterministic_calc` | Pure Dart | Full | PASS (parity 15/15) | `impl=True`, `elig=False`, `lic=True`, `act=False` | Composer | Gate-blocked | `D-F06_AUDIT`, `M3-012` |
| `m3/m07_m08_delta_consistency` | `deterministic_calc` | Pure Dart | Full | PASS (parity 15/15) | `impl=True`, `elig=False`, `lic=True`, `act=False` | Composer | Gate-blocked | `D-F06_AUDIT`, `M3-012` |
| `m3/m13_m14_context_sufficiency` | `deterministic_calc` | Pure Dart | Full | PASS (parity 15/15) | `impl=True`, `elig=False`, `lic=True`, `act=False` | Composer | Gate-blocked | `D-F06_AUDIT`, `M3-012` |
| `m3/r1_r6_muscle_rules` | `rule_observation` (heuristic rules) | Pure Dart | Full | PASS (parity 15/15) | `impl=True`, `elig=False`, `lic=True`, `act=False`, `rec=False` | Composer (no recommendation eligibility) | **Blocked for recommendations** | `D-F06_AUDIT`, `M3-012`, `M3-013` (`BLOCKED`) |
| `m4/bmi_whtr_weight_trends` | `deterministic_calc` | Pure Dart | Full | PASS (parity 19/19) | `impl/elig/lic=True`, `active=False`, 0 gates (`OD-08` owner ref) | Progress > Body direct card, composer, Reports POST | **Eligible for Stage 2 owner activation** (flag off by default) | Owner opt-in (`active` stays `false` in registry) |
| `m4/rfm_recal_bf_fm_ffm` | `formula_estimate` | Bundled JSON params (`rfm_recal_inference_params_v1.0.json`) | Full (checksum verified) | PASS (parity 19/19) | `impl/elig/lic=True`, `active=False` | Progress > Body direct card, composer, Reports POST | Gate-blocked | `M4-032/M4-033` (`CONDITIONAL_DISCLOSURE`), `D-F08_REAL_INPUTS` (OPEN) |

**Distinction of method types:**
- **Trained ML models in app:** **0** (M1 O3 `.joblib` files remain research-only inside `ShaktiKram_ML/artifacts/model1_phase_e/run_v1.0/openpowerlifting/` and are deliberately excluded from the APK).
- **Calibrated formula parameters in app:** **1** (`rfm_recal_inference_params_v1.0.json`, SHA-256 verified against `ShaktiKram_ML`).
- **Deterministic analytical / measured methods:** M1 `f01`–`f11`, M2 `checkin_descriptive_summary`, M3 `m01`–`m14`, M4 `bmi_whtr_weight_trends`.
- **Rule / heuristic observations:** M3 `r1_r6_muscle_rules` (gated, `recommendation_eligible: false`).

---

## B. Implementation Summary

### Existing work preserved
- Pure Dart M1–M4 engines, IT-03a R1 foundation (`ObservationStamp.historicalCheckin`, `ArtifactFailure` reason-code contract — `ARTIFACT_MALFORMED`/`ARTIFACT_INVALID_VALUE` not registered), promoted IT-02 v1.2 assets alongside frozen v1.1 archive, `IntelligenceComposer`, `IntelligenceFeatureFlags` (all `false` by default), `IntelligenceFlagsCard` (Settings > Data & sync), `ServerCapabilities.legacy` default, FastAPI snapshot validator (`backend/fastapi/app/reports/intelligence.py`), `databaseVersion = 6`, Skills V7 reservation, Skills feature, sync fixes, and release signing.

### Genuine defects discovered & corrected in this execution
1. **Future / tomorrow-local-date `asOf` causality defect (5 files):**
   - `intelligence_widgets.dart`, `progress_body.dart`, `progress_overview.dart`, and `progress_strength.dart` computed `DateTime.utc(now.year, now.month, now.day, 23, 59, 59)`. When `_asOfFromUtc` called `.toLocal()` in UTC+ time zones (e.g., IST `UTC+05:30`), `23:59:59Z` became **`05:29:59` the next local day**, allowing today's day-resolution check-in to slip past `PriorDaysOnlyPolicy` and future-dating `asOf`.
   - `reports_screen.dart` similarly constructed `DateTime.utc(range.$2.year, range.$2.month, range.$2.day, 23, 59, 59)` instead of the end of the selected **local** day in UTC (previously flagged in `BATCH9_BACKEND_RUNBOOK.md`).
   - **Fix:** Added minute-stable `currentIntelligenceAsOfUtc([nowUtc])` in [intelligence_providers.dart](file:///f:/Projects/ShaktiKram/application/lib/features/intelligence/data/intelligence_providers.dart) (never future-dated; `.toLocal()` always matches today's local calendar date), adopted it in all 4 presentation files, and fixed `reports_screen.dart` to use `DateTime(range.$2.year, range.$2.month, range.$2.day, 23, 59, 59).toUtc()` clamped to `nowUtc`.
2. **Stale `personal_targets.muscle_targets` version selection bug:**
   - [intelligence_repository.dart](file:///f:/Projects/ShaktiKram/application/lib/features/intelligence/data/intelligence_repository.dart) used `targetsRows.first['muscle_targets']` on a **versioned** table (`personal_targets`), risking stale targets after edits.
   - **Fix:** Added `IntelligenceRepository.selectEffectiveMuscleTargets(targetsRows, asOf: asOf)` filtering `effective_from <= asOf.instantUtc` and sorting by `version` descending (matching `lifestyle_repository.dart`), and passed `asOf` from `evaluateM3`.

### Files added / modified
- Modified:
  - [intelligence_providers.dart](file:///f:/Projects/ShaktiKram/application/lib/features/intelligence/data/intelligence_providers.dart)
  - [intelligence_repository.dart](file:///f:/Projects/ShaktiKram/application/lib/features/intelligence/data/intelligence_repository.dart)
  - [intelligence_widgets.dart](file:///f:/Projects/ShaktiKram/application/lib/features/intelligence/presentation/intelligence_widgets.dart)
  - [progress_body.dart](file:///f:/Projects/ShaktiKram/application/lib/features/progress/presentation/progress_body.dart)
  - [progress_overview.dart](file:///f:/Projects/ShaktiKram/application/lib/features/progress/presentation/progress_overview.dart)
  - [progress_strength.dart](file:///f:/Projects/ShaktiKram/application/lib/features/progress/presentation/progress_strength.dart)
  - [reports_screen.dart](file:///f:/Projects/ShaktiKram/application/lib/features/reports/presentation/reports_screen.dart)
- Added:
  - [intelligence_integration_fixes_test.dart](file:///f:/Projects/ShaktiKram/application/test/intelligence/intelligence_integration_fixes_test.dart)
  - [SKX_INTELLIGENCE_INTEGRATION_FINAL_REPORT.md](file:///f:/Projects/ShaktiKram/SKX_INTELLIGENCE_INTEGRATION_FINAL_REPORT.md)

### Deliberate non-changes / decisions noted
- **`IntelligenceCache`:** implemented and tested, currently not wired into `IntelligenceRepository` (engines run fast, pure, and offline directly over local SQLite; wiring disposable caching is an optional optimization, not a blocker).
- **Reports M1 export:** `reports_screen.dart` intentionally exports M2/M3/M4 only (`buildIntelligenceReportSnapshot` deduplicates by `(modelId, outputId, subject)` defaulting to `'owner'`). Per-exercise M1 export requires an explicit exercise/formula selection contract (Claude A / owner decision if desired).
- **`DescriptiveWellnessCard` on Lifestyle:** displays `recentCheckinsProvider.firstOrNull` (the user's live logged check-in summary on a 1–5 scale, no readiness score), while `IntelligenceObservationsCard` evaluates `M2RecoveryEngine` strictly causally via `PriorDaysOnlyPolicy`.
- **Previously identified `SyncEngine._complete()` circular-FK note (reconciled):** Codex already implemented the offline workout circular-FK fix in [sync_engine.dart](file:///f:/Projects/ShaktiKram/application/lib/core/sync/sync_engine.dart#L102-L123) (`_complete` keeps `session_id`/`status` on the later op that authored them) and [store_logic.dart](file:///f:/Projects/ShaktiKram/application/lib/core/db/store_logic.dart#L270-L282) (`sessionsAwaitingBacklink` defers `session_exercises` until the linked `schedule_entries` backlink finishes), and it is included in the installed `v1.1.0+101` APK (54 targeted sync tests passed).

---

## C. Verification Results

- **`flutter analyze --no-pub`** (all 8 modified/added files): **0 issues found** (3.1 s).
- **`flutter test --no-pub test/intelligence test/progress_screen_test.dart test/reports_screen_test.dart`:** **133/133 passed** (52 s), including:
  - `intelligence_integration_fixes_test.dart` (3/3: minute-stable `asOf`, causal `personal_targets` latest version, cleared `muscle_targets`)
  - `artifact_checksum_test.dart` (IT-02 v1.1 + promoted v1.2 + sidecars + RFM SHA-256 + `package_manifest.json` 44 entries)
  - `parity_runner_test.dart` / `parity_test.dart` (M1 41/41, M2 13/13, M3 15/15, M4 19/19)
  - `engine_purity_test.dart`, `gate_resolution_test.dart`, `intelligence_composer_test.dart`, `intelligence_flags_card_test.dart`, `report_snapshot_test.dart`, `it09_persistence_test.dart`, `sqlite_it09_restart_test.dart`, `real_data_execution_test.dart`, `batch9b_catalogue_corrections_test.dart`
  - `progress_screen_test.dart`, `reports_screen_test.dart`
- **RFM SHA-256 cross-check (`ShaktiKram_ML` vs app asset):** exact match (`F8520F924B88B6A39AFD9B5124AC61DE8AB9E8DEF4444B568D4425356BA0C9E3`).
- **IT-02 ZIP verification in `ShaktiKram_ML/handoff/`:** `v1.0` (`72ba19ae...`) and `v1.1` (`b0cef294...`) present; app `docs/intelligence/it02/` matches v1.1 (`2026-12-23T10:32:02.058673+00:00`, 44 entries).
- **Intentionally skipped:** full-repo re-analysis, unrelated feature tests, emulator/screenshot testing, APK build, live DB writes, `pytest` (no backend Python files modified; prior run 5/5 passed).

---

## D. Outstanding Work

- **Technical implementation blockers:** None for authorized source-level M1–M4 integration. (Optional future enhancements: wire `IntelligenceCache`, add explicit per-exercise M1 export contract if wanted.) *(Codex's offline workout circular-FK fix in `sync_engine.dart:102-123` and `store_logic.dart:270-282` is already implemented and installed in `v1.1.0+101`.)*
- **Scientific validation & semantic review:**
  - `D-F06_AUDIT`: `CONDITIONAL_STRUCTURAL_PASS_SEMANTIC_REVIEW_REQUIRED` (structural 151/151 mapping passed; physiological primary/secondary → direct/indirect equivalence remains unreviewed).
  - `D-F07_TYPE_CONFIRM`: owner confirmation of exercise types (`exercises.type_confirmed_at`) before M1 analytical activation.
  - `D-F08_REAL_INPUTS`: optional `preferences.sex` (`M`/`F`) and standalone waist (`cm`) measurements for RFM.
  - `DM1-12`, `M1-014/M1-002` (M1 plateau/O3), `M2-PMD-003`, `D-F09_REDESIGN` (M2 baselines), `M3-012`, `M3-013` (M3 rules/recommendations), `M4-032/M4-033` (RFM disclosure conditions).
- **Licensing / authorization:** `D-E14_PMDATA` (`BLOCKED_COMMERCIAL`), `D-E14_SOCCERMON` (OPEN), `OD-10_BACKUP` off-machine checksum verification.
- **Claude A frontend work (only if requested later):** per-exercise M1 export selector on Reports; optional explicit `type_confirmed_at` bulk-review UI (never auto-confirm historical exercises).
- **Owner approvals required:** any stage activation in `Settings > Data & sync > Intelligence flags`, any future promotion changing `active: false` in `method_registry`, and any future `SKX_SYNC_IT09_ADDITIVE` build-flag enablement.

---

## E. Physical-Phone Testing Checklist

### E.1 Testable right now on the currently installed `v1.1.0+101` APK

| Feature | Screen / Path | Required Data | Flags | Expected Behavior | Insufficient Data | Offline? | Backend Needed? |
|---|---|---|---|---|---|---|---|
| Default fail-closed state | Home, Training, Progress, Lifestyle, Reports | Any | All off (default) | Zero Intelligence cards rendered; legacy screens unchanged | Same | Yes | No |
| Runtime flags persistence | Settings > Data & sync > Intelligence flags | None | Toggle & restart app | Switches expand, persist across restart; copy notes gates stay enforced | Same | Yes | No |
| Stage 0 shadow mode | Settings > Intelligence flags (`Shadow mode`) → browse Home/Progress/Lifestyle | Existing workouts/check-ins | `shadowModeEnabled=true` | Zero visible UI change; engines run silently without crashes | Same | Yes | No |
| Stage 1 M2 descriptive wellness | Lifestyle > Recovery | ≥1 `daily_checkins` row | `m2DescriptiveWellness=true` | Shows `DescriptiveWellnessCard` (native 1–5, explicit polarity, no readiness % score) + M2 context card | `—` values / `MISSING_CHECKIN` notice | Yes | No |
| Stage 2 M4 body metrics | Progress > Body | Height (`profile_versions`) + weight (+ optional waist) | `m4BodyMetrics=true` | Shows `BMI` (+ `WHtR` if waist present) separately from Navy body fat | `—` / abstained copy, no 0 substituted | Yes | No |
| Stage 3 M1 (gated) | Progress > Overview & Strength | Confirmed-type working sets | `m1StrengthAnalytics=true` | Remains gated by `D-F07_TYPE_CONFIRM` / unconfirmed exercises show `UNKNOWN_EXERCISE_TYPE` abstention | Abstains cleanly | Yes | No |
| Stage 4 M4 RFM (gated) | Progress > Body | Sex (`M`/`F`), waist, age 18–59, height, weight | `m4RfmEstimates=true` | Gated by `M4-032/M4-033` + `D-F08_REAL_INPUTS`; abstains when missing sex/waist | Explicit abstention message | Yes | No |
| Stage 5/6 M3 (gated) | Progress > Muscles | Workouts + muscle mappings | `m3ExposureAnalytics` / `m3Recommendations` | Recommendations stay strictly blocked (`D-F06_AUDIT`, `M3-012`, `M3-013`) | Descriptive note only | Yes | No |
| Reports Intelligence snapshot toggle | Reports > Export (`Include Intelligence snapshot`) | Any bounded period | Any family switch on | Calls `POST /api/v1/reports/export`; returns `422` for policy-blocked outputs; clean message when no eligible outputs exist | Error message shown, no bad file saved | No | Yes (FastAPI via Tailscale HTTPS) |

*(Caveat on the installed `v1.1.0+101` APK: when testing Stage 0/1/2/3/4 **on IST**, the old `23:59:59Z` `asOf` anchor can treat same-day day-resolution check-ins as prior-day and include `today` in historical Reports end dates. The fix is now in source and requires a future rebuild to reach the phone.)*

### E.2 Requires a new APK build

- Exact local-day `asOf` causality fix (`currentIntelligenceAsOfUtc()` across `intelligence_widgets.dart`, `progress_body.dart`, `progress_overview.dart`, `progress_strength.dart`) and Reports local-day `endLocalUtc` fix (`reports_screen.dart`).
- Causal `personal_targets.muscle_targets` version selection fix (`intelligence_repository.dart`).

---

## F. Release Readiness Summary

- **Source-level ML/Intelligence integration complete?** **Yes** (within approved scientific, licensing, and `active: false` boundaries).
- **Can existing outputs be tested on installed `v1.1.0+101` APK?** **Yes** (read-only verification using Settings > Data & sync > Intelligence flags; keep all switches off after testing unless owner approves Stage 1/2).
- **Is another APK build required immediately?** **No** for basic read-only smoke checks; **Yes** before activating Stage 1–4 for regular IST daily use (to pick up the `asOf` local-day causality fix and `personal_targets` latest-version fix).
- **Is a database migration required?** **No** (SQLite stays `databaseVersion = 6`; PostgreSQL already has `20261215000100`, `20261224000100`, and `20261224000200`).
- **Any outputs approved for global activation?** **No.** All 19 registry outputs keep `active: false`; Stage 1 (`m2/checkin_descriptive_summary`) and Stage 2 (`m4/bmi_whtr_weight_trends`) are gate-clear for owner-controlled local flag opt-in.
- **Any recommendations restricted?** **Yes.** `m3/r1_r6_muscle_rules` remains `recommendation_eligible: false` (blocked by `D-F06_AUDIT`, `M3-012`, `M3-013`).
- **Official ML progress:** **20/24** (preserved).
