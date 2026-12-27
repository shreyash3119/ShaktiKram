# ShaktiKram — Intelligence Activation Readiness & Validation Preparation

**Date:** 2026-12-27  
**App Version Installed on Phone:** `1.1.0+101` (`com.shaktikram.shaktikram`, SQLite `databaseVersion = 6`, Skills V7 reservation preserved)  
**Official ML Progress:** **20/24** (unchanged; no unresolved Phase F milestones closed)  
**Live PostgreSQL Snapshot:** Read-only inspection only (zero writes, zero confirmations, zero flag changes).  
**Registry Baseline:** `skx_method_registry_v1.2` (`19` outputs, all `active: false`, `recommendation_eligible: false`), `restriction_config_v1.2.json` (`13` gates), `disclosures_v1.0.json` (`12` disclosures).

## Deliverables

1. [SKX_EXERCISE_TYPE_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_EXERCISE_TYPE_REVIEW.csv) — D-F07 review sheet for all **225** live exercises (`P1_HISTORICAL` first, sorted by set count descending).
2. [SKX_MUSCLE_MAPPING_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_MUSCLE_MAPPING_REVIEW.csv) — D-F06 extended structural + semantic review sheet for all **225** live exercises and **853** live `exercise_muscles` links.
3. [SKX_INTELLIGENCE_ACTIVATION_READINESS.md](file:///f:/Projects/ShaktiKram/SKX_INTELLIGENCE_ACTIVATION_READINESS.md) — this document.

---

## 1. Reconciled Sync-Fix Status

The stale `SyncEngine._complete()` note in [SKX_INTELLIGENCE_INTEGRATION_FINAL_REPORT.md](file:///f:/Projects/ShaktiKram/SKX_INTELLIGENCE_INTEGRATION_FINAL_REPORT.md) has been updated to match the actual current source:

- [sync_engine.dart](file:///f:/Projects/ShaktiKram/application/lib/core/sync/sync_engine.dart#L102-L123): `_complete()` inspects later `schedule_entries` upsert ops for the same record and keeps `session_id` / `status` on the later op that authored them, preventing mutual-FK inflation on retried partial creates.
- [store_logic.dart](file:///f:/Projects/ShaktiKram/application/lib/core/db/store_logic.dart#L270-L282): `sessionsAwaitingBacklink` defers `session_exercises` until the linked `schedule_entries` backlink finishes.
- **Status:** Already implemented by Codex (54 targeted sync tests passing) and included in the installed `v1.1.0+101` APK. No reimplementation performed.

---

## 2. D-F07 — Exercise Classification Review (`SKX_EXERCISE_TYPE_REVIEW.csv`)

### Current live catalogue state (PostgreSQL, read-only)

- **Live exercises:** **225** (`0` soft-deleted) = `139` `native_original` + `5` `native_reused_by_skills_kb` + `7` `custom` + `74` `skills_kb_seeded`.
- **Confirmed (`type_confirmed_at IS NOT NULL`):** **0 / 225** (note: `restriction_config_v1.2.json` still carries the legacy text `"Legacy 151/151 rows lack explicit confirmation"`).
- **Existing type distribution:** `weighted: 150`, `bodyweight: 46`, `duration: 26`, `assisted: 2`, `weighted_bodyweight: 1`.
- **Historical usage:** **36** exercises used in workouts (`329` live working sets); **189** catalogue-only (`0` sets).

### Review summary (approved vocabulary: `weighted`, `bodyweight`, `weighted_bodyweight`, `assisted`, `duration`)

| Priority | Bucket | Count | Notes |
|---|---|---:|---|
| `P1_HISTORICAL` (36) | `STRAIGHTFORWARD` | **33** | High-confidence match to existing type |
| `P1_HISTORICAL` (36) | `AMBIGUOUS_MANUAL_REVIEW` | **3** | `Hanging knee raise`, `Chest dips`, `Back extension` |
| `P2_CATALOGUE_ONLY` (189) | `STRAIGHTFORWARD` | **151** | High-confidence match (incl. 3 qualitative `Assisted pistol squat` rows kept `bodyweight` per Skills KB/seed SQL) |
| `P2_CATALOGUE_ONLY` (189) | `AMBIGUOUS_MANUAL_REVIEW` | **38** | Includes 10 `LOW`-confidence rows (`8` `resistance_bands`, `Farmer's carry`, `Walking lunges`) |

- **Match vs existing DB:** `196` `MATCHES_EXISTING`, **`29` `DIFFERS_FROM_EXISTING`** (3 in `P1_HISTORICAL`, 26 in `P2_CATALOGUE_ONLY`).
- **Confidence:** `HIGH: 184`, `MEDIUM: 31`, `LOW: 10`.
- **All 3 `P1_HISTORICAL` mismatches (review first):**
  1. `Hanging knee raise` (`pull_up_bar`, 21 working sets): DB `weighted` → proposed **`bodyweight`** (matches Skills KB).
  2. `Chest dips` (`dip_station`, 10 working sets): DB `weighted` → proposed **`bodyweight`** (confirm no belt-weighted sets are mixed in).
  3. `Back extension` (`bodyweight`, 12 working sets): DB `weighted` → proposed **`bodyweight`** (confirm no plates/external load used).
- **Near-match pairs preserved distinctly:** `Pike push-up` ↔ `Pike push-ups`, `Pull-up` ↔ `Pull-ups`, `Push-up` ↔ `Push-ups`.

### Practical bulk-review & approval procedure (NOT executed)

1. Open [SKX_EXERCISE_TYPE_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_EXERCISE_TYPE_REVIEW.csv) and filter `priority = P1_HISTORICAL` (**36** rows) first.
2. Review the **3** `P1_HISTORICAL` + `AMBIGUOUS_MANUAL_REVIEW` rows first, then skim the **33** `STRAIGHTFORWARD` rows. Fill `owner_decision` with `CONFIRM_PROPOSED`, `KEEP_EXISTING`, or `OVERRIDE:<type>`.
3. Decide the remaining **189** `P2_CATALOGUE_ONLY` rows (pay special attention to the 26 mismatches, the 8 `resistance_bands` rows, `Farmer's carry`, `Walking lunges`, and near-match pairs).
4. **Before any DB write:** satisfy `OD-10_BACKUP` (verify off-machine backup checksum), then run a reviewed, owner-approved transaction (or use the app's sync-safe editor once available) updating `exercise_type`, setting `type_confirmed_at = now()`, incrementing `revision`/audit per sync conventions, and never modifying historical `sets`.
5. **Do not auto-confirm.** Only after the 36 historical exercises (and desired catalogue rows) are confirmed should `D-F07_TYPE_CONFIRM` be marked satisfied in the next registry version.

---

## 3. D-F06 — Muscle Mapping Extended Audit (`SKX_MUSCLE_MAPPING_REVIEW.csv`)

> **Important:** Structural validation passes across all 225 exercises, but **semantic validation is NOT complete**. `D-F06_AUDIT` remains `CONDITIONAL`. `M3-012` and `M3-013` remain separate, unresolved gates.

### Extended structural audit (225 live exercises vs earlier 151-exercise v1.0 baseline)

| Check | v1.0 Baseline (`151` ex) | Extended Live DB (`225` ex) | Status |
|---|---:|---:|---|
| Live exercises / deleted | `151` / `0` | **`225`** / `0` (`+74` Skills seeded) | PASS |
| Vocabulary `muscles` rows | `29` | **`29`** | PASS |
| Total `exercise_muscles` links | `437` (`154`P / `283`S) | **`853`** (`228`P / `625`S / `0` indirect) | PASS_WITH_NOTES |
| Missing primary / missing any link | `0` / `0` | **`0`** / **`0`** | PASS |
| Exact duplicate links / role conflicts | `0` / `0` | **`0`** / **`0`** | PASS |
| Working sets mapped | `219 / 219` (`0` unmapped) | **`329 / 329`** (`0` unmapped) | PASS_STRUCTURAL |
| Unreferenced deleted exercises | `0` | **`0`** | PASS |
| Multi-primary exercises | not itemized | **`2`** (both `custom`) | REVIEW |
| `adductors` links / working sets | `11` / `8` | **`28`** / **`11`** (no body-map shape) | PASS_PER_OD06 |
| `abductors` links | `2` | **`16`** (`legs` vocab vs `glutes` body-map) | SEMANTIC_REVIEW |

- **CSV structural status split:** `PASS: 152`, `PASS_WITH_NOTES: 73` (`0` `FAIL`).
- **Two `MULTI_PRIMARY` exercises (both custom; check M01 direct-set counting):**
  - `Barbell bent over rows` (`16` working sets): primary = `lats`, `middle_traps`, `rhomboids`; secondary = `forearms`, `rear_delts`, `spinal_erectors`.
  - `Dumbbell shrugs` (`3` working sets; spelling already normalized in DB from legacy `Dumbell shrugs`): primary = `middle_traps`, `upper_traps`; secondary = *(none)*.
- **Major new D-F06 finding — `KB_MULTI_PRIMARY_TRUNCATED` (`71` exercises):**
  - `66` `skills_kb_seeded` + `5` `native_reused_by_skills_kb` list multiple `primary` muscles in [exercises.json](file:///f:/Projects/ShaktiKram/application/assets/skills/exercises.json), but PostgreSQL `exercise_muscles` stores only **1** `primary` muscle per seeded/reused row.
  - Examples: `Foot-supported L-sit` (KB primary `lower_abs, upper_abs` → DB keeps `lower_abs` only, omits `upper_abs`); `Pistol squat` (KB primary `glutes, quadriceps` → DB keeps `quadriceps` only, omits `glutes`); `Strict bar muscle-up` (KB primary `lats, lower_chest, 3× triceps` → DB keeps `lats` only, omits `lower_chest` and all 3 triceps heads).
  - Additionally, **5** rows have `KB_SECONDARY_DIFF`: `Hanging knee raise`, `Bodyweight squat`, `Dead hang`, `Hanging leg raise`, `Lying leg raise`.
- **Taxonomy / physiological assumptions requiring human review:**
  - `primary → direct (M01)` and `secondary → indirect (M02)` equivalence is **unverified** for all **225** rows (`indirect` role count is `0`).
  - `abductors` is grouped under `legs` in PostgreSQL `muscles` vs `glutes` (`gluteus-medius`) in [muscle_mapping.dart](file:///f:/Projects/ShaktiKram/application/lib/core/anatomy/muscle_mapping.dart#L32).
  - `adductors` (`28` links, `11` working sets) remains exposure-only per OD-06 with no SVG body-map shape (`DIS_M3_ADDUCTORS_NO_SHAPE`).
  - `76` Skills KB rows carry `independent_proposal` mappings where missing vocabulary keys (`hip flexors`, `serratus anterior`, `ankle dorsiflexors`) use nearest substitutes (documented in `exercises.json` notes).
  - `2` `ISOLATION_MULTI_SECONDARY_REVIEW` rows: `Bench tuck raise` (`4` secondary), `Wall plank` (`5` secondary).
  - `7` `CUSTOM_PROVENANCE_REVIEW` rows (note `Forearm dumbell curl` spelling; `Dumbbell shrugs` already corrected).
  - `6` `NEAR_MATCH_CATALOGUE_PAIR` rows (`Pike push-up`/`s`, `Pull-up`/`s`, `Push-up`/`s`).
- **Separate restrictions preserved:** `M3-012` (MIT notice/provenance if external catalogue used) and `M3-013` (M16 optimal-volume bands blocked; Pelland source absent) are **not** cleared by D-F06.

---

## 4. D-F08 — Real-Input Validation & M4 Disclosures

### Live input presence/validity check (NO raw personal health values recorded)

| Required / Optional Input | Source | Live State | Valid Range / Contract | Ready for RFM? |
|---|---|---|---|---|
| `date_of_birth` (age) | `profile_versions` (v2) | Present (`latest_profile_age_in_18_59 = true`) | Age `18–59` (`profile.dart`: `10–110`) | YES |
| `height_cm` | `profile_versions` (v2) | Present (`100–250` cm valid; `OD-08_HEIGHT_CONFIRMED_174CM`) | M4: `[50, 260]` cm; `profile.dart`: `80–250` cm; stale `>365d` | YES |
| `preferences.sex` | `profile_versions.preferences` | **MISSING** (`latest_profile_pref_keys = ["name"]`) | `M` or `F` (exact) | **NO (`MISSING_SEX`)** |
| `weight` | `body_measurements` | Present (`3` rows, basic range OK, latest `2026-12-12`, `manual`) | `> 0` kg (required for FM/FFM only) | YES (for FM/FFM) |
| `waist` | `body_measurements` | **MISSING** (`0` rows) | M4: `[20, 250]` cm | **NO (`MISSING_WAIST`)** |
| `muscle_targets` (M3 M08) | `personal_targets` | Absent (`live_muscle_targets_present = false`) | Stored 4-week target `/ 4.0` | Optional (M08 only) |

### Insufficient-data behavior verified

- Missing `sex` → abstains with `MISSING_SEX`; missing `waist` → abstains with `MISSING_WAIST`; missing `height` → `MISSING_HEIGHT`; age outside `18–59` → `AGE_OUT_OF_RANGE_18_59`; missing BF → `FM_FFM_UNAVAILABLE_NO_BF`. No zero-substitution or automatic fallback to U.S. Navy body fat.
- RFM parameter artifact checksum verified (`f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3`).

### Locked M4-032 / M4-033 disclosures (verbatim from `disclosures_v1.0.json`)

- `DIS_M4_ESTIMATED`: *"Estimated from your measurements with a formula. It is not a measurement of your body fat."*
- `DIS_M4_RFM`: *"Provisional estimate from height, waist and sex using a recalibrated Relative Fat Mass formula built on US adults aged 18–59 measured by DXA. Not validated for Indian/South Asian populations; no correction applied. Personal tracking only."*
- `DIS_M4_RANGE`: *"Nominal 90% range (~±5.7 percentage points) on US DXA calibration data. Actual accuracy may be lower for your body and population; this is not a guarantee."*
- `DIS_M4_FFM`: *"Fat-free mass includes muscle, bone, organs and water. It is not skeletal muscle."*
- `DIS_M4_SCALE_VS_DXA`: *"Scale weight is not identical to DXA total mass."*
- `DIS_M4_LEGACY_BF`: *"Entered by you / Navy method (historical). Do not compare across different methods in one trend."*

No South Asian correction factor may be applied.

### Exact owner instructions to supply inputs via existing app UI (already in `v1.1.0+101`)

1. **Set optional sex (`preferences.sex`):** Open **Settings** → tap **Edit profile** (`profile_dialog.dart`) → under **Sex (optional)** select **Male** (`M`) or **Female** (`F`) → tap **Save**. (Creates a new `profile_versions` row while preserving `name`, `dob`, `height`, `level`, and unknown preference keys.)
2. **Log standalone waist (`cm`):** Open **Progress → Body** → inside **BODY COMPOSITION** tap **Log waist (cm)** (`Key('log-waist-standalone')`, `_WaistDialog` in `progress_body.dart`) → enter waist circumference (`20–250` cm, horizontal at navel/narrowest consistent landmark per your tracking habit) → tap **Save waist**. (Does **not** require using the Navy body-fat calculator.)
3. **Sync:** Wait for sync to complete (`Settings → Data & sync`, `0` pending) so PostgreSQL reflects both inputs before re-running D-F08 verification.
4. *(Note: weight, DOB, and height are already present and valid; update height in Edit profile if >365 days old to avoid `HEIGHT_STALE`.)*

---

## 5. Scientific, Licensing & Operational Gate Status (`restriction_config_v1.2.json`)

| Gate ID | Component | Status (`eng_ok`/`active`/`redist`) | Category | Resolution Path |
|---|---|---|---|---|
| `DM1-12` | M1 O3 HGBT research `.joblib` | `OPEN` (`F`/`F`/`F`) | External permission + legal | Legal review; keep excluded from APK (`research_only` in `ShaktiKram_ML`) |
| `M1-014/M1-002` | M1 Jukic O2 formula eval | `OPEN` (`F`/`F`/`F`) | Further scientific work | Preserved exclusion; do not implement |
| `D-E14_PMDATA` | M2 PMData CC BY-NC 4.0 artifacts | `BLOCKED_COMMERCIAL` (`F`/`F`/`F`) | External permission / legal | Commercial-use licence review or replacement dataset; stub-only |
| `D-E14_SOCCERMON` | M2 SoccerMon artifacts | `OPEN` (`F`/`F`/`F`) | External permission / verification | Confirm reported CC BY 4.0 terms before redistribution |
| `M2-PMD-003` | M2 PMData zero-value semantics | `OPEN` (`F`/`F`/`F`) | Further scientific work | Unresolved; no app crosswalk permitted |
| `D-F09_REDESIGN` | M2 active B1/B2 baselines | `OPEN` (`F`/`F`/`F`) | Scientific + product redesign | Future compatible questionnaire redesign (OD-04) |
| `M3-012` | M3 external catalogue / MIT notice | `OPEN` (`T`/`F`/`F`) | Licensing / attribution | Resolvable with existing artifact rules: retain MIT notice & provenance whenever external catalogue is referenced |
| `M3-013` | M3 M16 optimal-volume bands | `BLOCKED` (`F`/`F`/`F`) | External source + scientific | Pelland source absent; keep `m3/r1_r6_muscle_rules` non-recommendable |
| `D-F06_AUDIT` | M3 native `exercise_muscles` | `CONDITIONAL` (`T`/`F`/`F`) | Scientific review | Structural audit extended to 225/225; human semantic review open (incl. 71 KB multi-primary truncations & `abductors`→`glutes`) |
| `M4-032/M4-033` | M4 RFM_recal DXA / FFM≠muscle | `CONDITIONAL_DISCLOSURE` (`T`/`F`/`T`) | Owner acceptance + UI disclosure | Resolvable with existing artifacts: locked R2 disclosures already bundled; no South Asian correction |
| `D-F08_REAL_INPUTS` | M4 real-data RFM inputs | `OPEN` (`T`/`F`/`F`) | Owner action (app UI) | Resolvable by owner entering `sex` + `waist` in existing app UI |
| `D-F07_TYPE_CONFIRM` | M1 confirmed `exercise_type` | `OPEN` (`T`/`F`/`F`) | Owner action (review CSV) | Resolvable by owner confirming rows in `SKX_EXERCISE_TYPE_REVIEW.csv` (`0/225` confirmed; update legacy `151/151` text in next register) |
| `OD-10_BACKUP` | All future Supabase/schema migrations | `OPEN` (`F`/`F`/`F`) | Operational / owner action | Verify off-machine backup copy + SHA-256 checksum before any future migration |

---

## 6. Activation Matrix — All 19 Registered Outputs (`skx_method_registry_v1.2`)

All 19 outputs currently have `active: false` and `recommendation_eligible: false`. **Recommendations are permitted for 0 / 19 outputs.**

| # | Model / Output ID | Current Eligibility | Mandatory Remaining Gates | Required Owner Action | Required Tech Action | Display-Only Permitted Now? | Recs Permitted? | Rebuild Needed? |
|---:|---|---|---|---|---|---|---|---|
| 1 | `m1/f01_e1rm_kg` | `personal_deterministic` (`impl/elig/lic=T`) | `D-F07_TYPE_CONFIRM` | Review & confirm types (`SKX_EXERCISE_TYPE_REVIEW.csv`) | Apply approved DB confirmation; promote registry later | No (gated) | No | Yes (IST `asOf` fix) |
| 2 | `m1/f02_session_best_e1rm_kg` | Same | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 3 | `m1/f03_f05_f06_f10_personal_records` | Same | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 4 | `m1/f04_rel_strength` | Same | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 5 | `m1/f07_session_volume_load_kg` | Same | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 6 | `m1/f08_relative_intensity` | Same | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 7 | `m1/f09_exposure_frequency` | Same | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 8 | `m1/f07_volume_f08_intensity_f09_freq` | Same (grouped alias) | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 9 | `m1/f11_theil_sen_trend` | Same | `D-F07_TYPE_CONFIRM` | Same | Same | No (gated) | No | Yes (IST `asOf` fix) |
| 10 | `m1/f14_plateau_and_o3_hgbt` | `research_only` (`impl/elig/lic=F`) | `DM1-12`, `M1-014/M1-002` | None (keep disabled) | None (hard-blocked) | **No** | **No** | N/A |
| 11 | **`m2/checkin_descriptive_summary`** | `descriptive_only` (`impl/elig/lic=T`) | **None (0 gates)** | Toggle Stage 1 flag if desired | None (keep `active: false` in registry until promotion) | **Yes (Stage 1 opt-in)** | No | **Recommended** (IST `asOf` fix for exact daily causality) |
| 12 | `m2/b1_b2_recovery_baselines` | `personal_baseline` (`impl/elig/lic=F`) | `D-E14_PMDATA`, `D-E14_SOCCERMON`, `M2-PMD-003`, `D-F09_REDESIGN` | Legal/dataset decision (keep disabled) | None (stub-only) | **No** | **No** | N/A |
| 13 | `m3/m01_direct_m02_indirect_exposure` | `personal_deterministic` (`impl=T, elig=F, lic=T`) | `D-F06_AUDIT`, `M3-012` | Human semantic review (`SKX_MUSCLE_MAPPING_REVIEW.csv`) + MIT notice policy | Reconcile 71 KB multi-primary truncations if approved; wire `personal_targets` fix | No (gated) | No | Yes (`personal_targets` + IST `asOf` fix) |
| 14 | `m3/m05_m06_frequency_diversity` | Same | `D-F06_AUDIT`, `M3-012` | Same | Same | No (gated) | No | Yes |
| 15 | `m3/m07_m08_delta_consistency` | Same | `D-F06_AUDIT`, `M3-012` | Same (+ optional `personal_targets` for M08) | Same | No (gated) | No | Yes |
| 16 | `m3/m13_m14_context_sufficiency` | `descriptive_only` (`impl=T, elig=F, lic=T`) | `D-F06_AUDIT`, `M3-012` | Same | Same | No (gated) | No | Yes |
| 17 | `m3/r1_r6_muscle_rules` | `descriptive_only` (`impl=T, elig=F, lic=T`) | `D-F06_AUDIT`, `M3-012`, `M3-013` | Above + source/decision for Pelland bands | Keep `recommendation_eligible: false` | No (gated) | **No (BLOCKED)** | Yes |
| 18 | **`m4/bmi_whtr_weight_trends`** | `personal_deterministic` (`impl/elig/lic=T`) | **None (0 gates; `OD-08` ref)** | Toggle Stage 2 flag if desired | None (keep `active: false` in registry until promotion) | **Yes (Stage 2 opt-in)** | No | **Recommended** (IST `asOf` fix) |
| 19 | `m4/rfm_recal_bf_fm_ffm` | `personal_provisional_restricted` (`impl/elig/lic=T`) | `M4-032/M4-033`, `D-F08_REAL_INPUTS` | Enter `sex` + `waist` in app; acknowledge R2 disclosures | Verify live RFM abstention→output after inputs arrive | No (gated until D-F08/M4-032 ack) | No | Yes (IST `asOf` fix) |

---

## 7. Controlled Activation Procedures

> **Note:** On the currently installed `v1.1.0+101` APK, `23:59:59Z` `asOf` anchoring can cause IST (`UTC+05:30`) to treat same-day day-resolution check-ins as prior-day and include `today` in Reports end dates. For casual smoke checks the installed APK works; **for regular daily IST use, build & install an updated APK with `currentIntelligenceAsOfUtc()` and the `personal_targets` version-selection fix first.**

### Stage 0 — Optional silent shadow check (zero UI change)

1. Open **Settings → Data & sync → Intelligence flags** → expand card.
2. Turn **Stage 0 · Shadow mode** ON (`shadowModeEnabled = true`).
3. Browse Home, Progress, Lifestyle; confirm no crashes, no visible Intelligence cards, and normal offline performance.

### Stage 1 — M2 descriptive wellness (`m2/checkin_descriptive_summary`, gate-clear)

1. Confirm `DIS_M2_DESCRIPTIVE_ONLY` is understood (logged 1–5 values only; no readiness score or medical/injury claim).
2. Open **Settings → Data & sync → Intelligence flags** → enable **Stage 1 · M2 descriptive wellness** (`m2DescriptiveWellness = true`).
3. Verify **Lifestyle → Recovery** shows `DescriptiveWellnessCard` with native 1–5 values and explicit polarity (`energy/sleep/motivation` higher=better; `soreness/fatigue/stress` higher=worse).
4. Optional: in **Reports → Export**, verify `Include Intelligence snapshot` returns a valid export over Tailscale HTTPS when eligible.
5. **Rollback:** toggle **Stage 1 · M2 descriptive wellness** OFF (persists immediately; zero DB mutation).

### Stage 2 — M4 body metrics (`m4/bmi_whtr_weight_trends`, gate-clear)

1. Keep Stage 1 active only if desired (switches are independent).
2. Open **Settings → Data & sync → Intelligence flags** → enable **Stage 2 · M4 body metrics** (`m4BodyMetrics = true`).
3. Verify **Progress → Body** shows `BMI` (`—` if height missing) and `WHtR` (`—` until waist is logged), kept strictly separate from historical Navy body-fat records, with `DIS_M4_SCALE_VS_DXA` visible.
4. **Rollback:** toggle **Stage 2 · M4 body metrics** OFF (persists immediately; zero DB mutation).

### Conditional later stages (DO NOT enable until mandatory gates clear)

- **Stage 3 — M1 strength (`m1StrengthAnalytics`):** Wait until `D-F07_TYPE_CONFIRM` is approved & applied (`OD-10_BACKUP` first if migrating/batch-updating DB) and updated APK is installed. `f14_plateau_and_o3_hgbt` stays permanently disabled.
- **Stage 4 — M4 RFM (`m4RfmEstimates`):** Wait until owner sets `sex` + `waist` (`D-F08_REAL_INPUTS`), verifies all 6 R2 disclosures display (`M4-032/M4-033`), and acknowledges no South Asian correction.
- **Stage 5 — M3 exposure (`m3ExposureAnalytics`):** Wait until human semantic review of `SKX_MUSCLE_MAPPING_REVIEW.csv` completes (`D-F06_AUDIT`, including decision on 71 KB multi-primary truncations & `abductors`→`glutes`), `M3-012` notice policy is recorded, and updated APK is installed.
- **Stage 6 — M3 recommendations (`m3Recommendations`):** Remains **blocked** until `D-F06_AUDIT`, `M3-012`, **and** `M3-013` (Pelland source / approved replacement) are formally closed and registry promotes `recommendation_eligible: true`.

*(Global registry promotion changing `active: false` → `true` requires a separate owner sign-off and new versioned registry artifact + checksum; toggling local switches never mutates `method_registry_v1.2.json`.)*

---

## 8. Consolidated Action List

### Owner decisions required
1. Decide whether to opt in locally to **Stage 1** (`m2DescriptiveWellness`) and/or **Stage 2** (`m4BodyMetrics`) now (smoke check) or after the next APK build (IST `asOf` fix).
2. Decide policy for the **71** `KB_MULTI_PRIMARY_TRUNCATED` exercises (keep single DB primary vs seed additional KB primaries into `exercise_muscles` after `OD-10_BACKUP`).
3. Confirm whether to retain `abductors` in `glutes` body-map group vs `legs` vocab group (semantic mapping note).
4. Record MIT notice/provenance decision for `M3-012` and commercial licence stance for `D-E14_PMDATA` / `D-E14_SOCCERMON` / `DM1-12`.
5. Approve whether to schedule a future maintenance APK build to ship `currentIntelligenceAsOfUtc()` and causal `personal_targets` selection (plus optional `IntelligenceCache` / M1 Reports export contract if desired).

### Manual owner actions
1. **D-F08:** Enter **Sex** (`Settings → Edit profile`) and **Waist (cm)** (`Progress → Body → Log waist (cm)`), then sync.
2. **D-F07:** Complete `owner_decision` in [SKX_EXERCISE_TYPE_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_EXERCISE_TYPE_REVIEW.csv), starting with the **36** `P1_HISTORICAL` rows (especially `Hanging knee raise`, `Chest dips`, `Back extension`).
3. **D-F06:** Arrange human anatomical/semantic review of [SKX_MUSCLE_MAPPING_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_MUSCLE_MAPPING_REVIEW.csv) (prioritizing the 36 historical rows, 2 custom multi-primary rows, 71 KB multi-primary truncations, 16 `abductors` rows, and 28 `adductors` rows).
4. **OD-10_BACKUP:** Confirm off-machine backup copy and SHA-256 verification before any future DB migration or bulk `type_confirmed_at` write.

### Unresolved scientific & licensing restrictions (must stay enforced)
- `DM1-12`, `M1-014/M1-002` (M1 O3/Jukic excluded)
- `D-E14_PMDATA` (`BLOCKED_COMMERCIAL`), `D-E14_SOCCERMON`, `M2-PMD-003`, `D-F09_REDESIGN` (M2 baselines stub-only)
- `M3-012` (attribution), `M3-013` (`BLOCKED`, Pelland absent — M3 recommendations blocked)
- `D-F06_AUDIT` (`CONDITIONAL` — structural passed, semantic open)
- `M4-032/M4-033` (locked R2 disclosures required; no South Asian correction)
- **Official ML progress:** remains **20/24**.
