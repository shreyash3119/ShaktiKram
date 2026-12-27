# ShaktiKram — Intelligence Final Release Readiness Report

**Date:** 2026-12-27  
**Installed Phone Version:** `1.1.0+101` (`com.shaktikram.shaktikram`, SQLite `databaseVersion = 6`, Skills V7 reservation preserved)  
**Recommended Next APK Version:** **`1.1.1+102`** (preserves application ID, permanent release keystore, signing lineage, and Tailscale HTTPS; not built or installed in this execution)  
**Official ML Progress:** **20/24** (preserved; technical reconciliation alone does not close scientific milestones)  
**Persistent PostgreSQL Writes Executed:** **None** (held strictly at **OD-10 off-machine backup gate**; all SQL drafts were rehearsed cleanly on an isolated scratch PostgreSQL 17 container restored from the fresh backup)

---

## Executive Separation of States

- **Completed implementation & verification:** `seed_skills_exercises.sql` single-primary bug fixed; `SKX_EXERCISE_TYPE_REVIEW.csv` (225 rows) and `SKX_MUSCLE_MAPPING_REVIEW.csv` (225 rows) finalized; D-F07 & D-F06 SQL drafts and `restriction_config_v1.3.json.draft` prepared and scratch-verified; D-F08 live inputs verified (zero raw personal values exposed); multi-primary non-inflation verified in `m3_types.dart` / `progress_math.dart`.
- **Authorized DB modifications executed:** **0** on persistent PostgreSQL (awaiting owner confirmation of off-machine copy for OD-10).
- **Prepared-but-blocked changes (ready post OD-10):**
  - [df07_confirm_exercise_types.sql.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/df07_confirm_exercise_types.sql.draft) (`214` confirmed, `11` intentionally unconfirmed)
  - [df06_reconcile_skills_multi_primary.sql.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/df06_reconcile_skills_multi_primary.sql.draft) (`133` justified primary links added across `66` seeded Skills rows; `5` native reused rows preserved per D4)
  - [restriction_config_v1.3.json.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/restriction_config_v1.3.json.draft) (SHA-256 `874d49f4c2c902b3fce0905c68bc55258a701a36f70fb9e6bb9c23f28c891106`; live `v1.2` assets untouched)
- **Unresolved restrictions:** scientific semantic review (`D-F06_AUDIT`), licensing/attribution (`M3-012`, `D-E14_PMDATA`, `D-E14_SOCCERMON`, `DM1-12`), blocked scientific sources (`M3-013`, `M1-014/M1-002`, `M2-PMD-003`, `D-F09_REDESIGN`), R2 disclosure conditions (`M4-032/M4-033`), and `11` held D-F07 exercises.

---

## 1. Exercise Classification Changes Prepared (D-F07)

All decisions are recorded in [SKX_EXERCISE_TYPE_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_EXERCISE_TYPE_REVIEW.csv) and [df07_confirm_exercise_types.sql.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/df07_confirm_exercise_types.sql.draft):

- **Owner-confirmed historical variants verified against live `sets` payloads:**
  - `Hanging knee raise`: **`weighted` → `bodyweight`** (`21` sets, `21` working, `weight_pos = 0`, `weight_zero = 21`, `reps_pos = 21`) — **payload compatible; prepared to confirm.**
  - `Chest dips`: **`weighted` → `bodyweight`** (`14` sets, `10` working, `4` warmup, `weight_pos = 0`, `weight_zero = 14`, `reps_pos = 14`) — **payload compatible; prepared to confirm.**
  - **`Back extension`**: **HELD UNCONFIRMED (`HOLD_PAYLOAD_CONFLICT`)** — owner recalled bodyweight-only, yet live PostgreSQL records **`9` of `12` sets with `weight_kg > 0`** (`3` with `weight_kg = 0`). Reclassifying to `bodyweight` causes M1 `f01_e1rm_kg` to abstain on all `12` sets (`m1_formulas.dart:81-89`). Held pending owner confirmation (`bodyweight` accepting abstention vs `weighted_bodyweight` vs fixing historical sets).
- **Other `P1_HISTORICAL` (`33` rows):** `Pull-ups` (`9` sets, `weight_null = 3`, `weight_zero = 6`, `weight_pos = 0`, `reps_pos = 9`) → `bodyweight`; all `32` remaining `weighted` exercises have `weight_pos == total_sets`, `reps_pos == total_sets`, `dur_pos = 0` → `weighted`.
- **`P2_CATALOGUE_ONLY` (`179` prepared to confirm, `10` held):**
  - `151` high-confidence matches (incl. `3` qualitative `Assisted pistol squat` rows kept `bodyweight` per Skills KB).
  - `22` unweighted bodyweight exercises → `bodyweight`.
  - `3` static holds (`Dead hang`, `Plank`, `Side plank`) → `duration`.
  - `1` quantifiable assisted (`Assisted pull-ups`) → `assisted`; `1` loaded bodyweight (`Weighted pull-up`) → `weighted_bodyweight`.
  - `2` band-assisted Skills progressions (`Band-assisted pull-up`, `Band-assisted bar muscle-up`) → `assisted` (per Skills KB `weight_kg = assistance`, `null = not recorded`, excluded from Epley e1RM).
  - `1` Skills mobility routine (`Wrist preparation`) → `bodyweight` (per Skills KB `reps = completed circuits`).
- **Sync & history safety:** Uses `UPDATE exercises SET exercise_type = ..., type_confirmed_at = coalesce(type_confirmed_at, now())`, triggering `pfs_before_write()` (`rev` bump + `updated_at`) and `z_pfs_audit` (`214` audit rows confirmed on scratch). Zero edits to exercise IDs, names, historical `sets`, sessions, or near-duplicate pairs.

---

## 2. Confirmed & Remaining Unconfirmed Exercise Counts (D-F07)

| Status | Live DB Now (pre-OD-10) | Projected Post-Draft | Working Sets |
|---|---:|---:|---:|
| Confirmed (`type_confirmed_at IS NOT NULL`) | `0` / `225` | **`214` / `225`** (`35/36` P1, `179/189` P2) | **`317` / `329` (`96.4%`)** |
| Intentionally Unconfirmed | `225` / `225` | **`11` / `225`** (`1` P1, `10` P2) | **`12` / `329` (`3.6%`)** |

**All 11 intentionally unconfirmed exercises:**
1. `Back extension` (`P1_HISTORICAL`, `12` sets) — `HOLD_PAYLOAD_CONFLICT` (`9/12` sets have `weight_kg > 0`).
2. `8` `weighted` `resistance_bands` exercises (`P2_CATALOGUE_ONLY`, `0` sets): `Band pull-apart`, `Banded lateral walk`, `Resistance band chest press`, `Resistance band curl`, `Resistance band face pull`, `Resistance band lateral raise`, `Resistance band row`, `Resistance band triceps pushdown` — `HOLD_UNRESOLVED_BAND_LOGGING` (no band-tension/colour field in `sets`).
3. `Farmer's carry` (`P2_CATALOGUE_ONLY`, `0` sets) — `HOLD_UNRESOLVED_CARRY_LOGGING` (no `distance_m` column).
4. `Walking lunges` (`P2_CATALOGUE_ONLY`, `0` sets) — `HOLD_UNRESOLVED_UNILATERAL_CONVENTION` (ambiguous per-hand load / per-leg reps).

**Effect on M1:** Once OD-10 clears and `df07_confirm_exercise_types.sql.draft` executes, **35/36 historical exercises (`96.4%` working sets)** clear D-F07. Only `Back extension` (`12` sets) abstains with `UNKNOWN_EXERCISE_TYPE`. `D-F07_TYPE_CONFIRM` stays **OPEN** until live execution + `Back extension` resolution (stale `"Legacy 151/151"` text updated in `restriction_config_v1.3.json.draft`).

---

## 3. Muscle Mapping Corrections & Link Counts (D-F06)

- **Root cause found and fixed in [seed_skills_exercises.sql](file:///f:/Projects/ShaktiKram/backend/supabase/seed_skills_exercises.sql#L695-L700):** Lines 697–699 silently skipped every `primary` row after the first (`if r.role = 'primary' and exists (...) then continue; end if;`). PostgreSQL's schema (`uq_exercise_muscles_alive` on `(exercise_id, muscle_id)` and `ck_exercise_muscles_role_values`) already supports multiple `primary` rows natively.
- **Exact discrepancy accounting (matching all 71 KB multi-primary discrepancies):**
  - **Seeded Skills (`66` exercises):** `133` missing justified `primary` links across 15 reviewed patterns (all verified against `_sk_mu` / [exercises.json](file:///f:/Projects/ShaktiKram/application/assets/skills/exercises.json)). Prepared in [df06_reconcile_skills_multi_primary.sql.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/df06_reconcile_skills_multi_primary.sql.draft) (`0` deletions, deterministic IDs matching seed).
  - **Pre-existing native reused (`5` exercises — preserved untouched per D4):** `1` missing KB primary (`Lying leg raise`: `upper_abs`), `4` KB primaries stored as `secondary` (`Bodyweight squat`: `glutes`, `Dead hang`: `lats`, `Hanging knee raise`: `upper_abs`, `Hanging leg raise`: `upper_abs`), and `5` secondary diffs (`17` omitted KB secondary links). Documented as `PRESERVE_NATIVE_MAPPING_PER_D4` in [SKX_MUSCLE_MAPPING_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_MUSCLE_MAPPING_REVIEW.csv).
  - **Custom multi-primary (`2` exercises):** `Barbell bent over rows` (`3` primary) and `Dumbbell shrugs` (`2` primary) retained unchanged.
- **Resulting link counts (rehearsed in scratch PG):**

| Metric | Live DB Now (pre-OD-10) | Projected Post-Draft |
|---|---:|---:|
| Live `exercises` | `225` | `225` |
| Live `exercise_muscles` | `853` | **`986` (`+133`)** |
| `primary` links | `228` | **`361` (`+133`)** |
| `secondary` links | `625` | `625` |
| Duplicate / role-conflict links | `0` / `0` | **`0` / `0`** |
| Total `sets` / working sets | `342` / `329` | **`342` / `329` (unchanged)** |

- **Zero set/volume inflation confirmed:** `indexExerciseMappings` ([m3_types.dart](file:///f:/Projects/ShaktiKram/application/lib/features/intelligence/engine/m3_muscle/m3_types.dart#L118-L137)) deduplicates per `(exerciseId, regionId)` with `direct > indirect`; `groupSets` ([progress_math.dart](file:///f:/Projects/ShaktiKram/application/lib/features/progress/data/progress_math.dart#L362-L389)) uses `Set<String>` per body-map group (`roles.secondary.difference(roles.primary)`). Subheads sharing one group (e.g., 3× triceps heads → `triceps`, upper+lower abs → `abs`) count once per set.
- **Preserved vocabulary & presentation rules (D3 / OD-06):** Canonical `29`-muscle vocabulary retained. `abductors` (`16` links) stays in DB group `legs` and renders under `glutes` (`gluteus-medius`) in [muscle_mapping.dart](file:///f:/Projects/ShaktiKram/application/lib/core/anatomy/muscle_mapping.dart#L32). `adductors` (`28` links, `11` working sets) stays exposure-only with no SVG body-map shape (`DIS_M3_ADDUCTORS_NO_SHAPE`).

---

## 4. Scientific Semantic Decisions Still Outstanding

Technical reconciliation does **not** validate physiological equivalence. `D-F06_AUDIT` stays **`CONDITIONAL`**:

1. `primary → direct (M01)` and `secondary → indirect (M02)` equivalence remains scientifically unverified for all `225` exercises (`0` rows use DB role `indirect`).
2. `10` straight-arm / isometric handstand & planche holds include all 3 triceps heads as `primary` for KB consistency; isometric lockout is **not** equivalent to dynamic elbow-extension hypertrophy sets.
3. `5` native reused exercises retain legacy native mappings vs KB proposals (notably `Bodyweight squat` `glutes`, `Dead hang` `lats`, `Hanging knee raise`/`Hanging leg raise`/`Lying leg raise` `upper_abs`).
4. `band_assisted_bar_muscle_up` lacks `lower_chest` in Skills KB compared with other muscle-ups (left as-is; no unapproved anatomy invention).
5. Skills KB uses nearest substitutes for missing vocabulary keys (`hip flexors`, `serratus anterior`, `ankle dorsiflexors`).
6. `abductors` coarse-group rollup (`legs` in DB vs `glutes` on body map).
7. Separate restrictions `M3-012` (external MIT notice absent) and `M3-013` (Pelland optimal-volume source absent).

---

## 5. Backup Location, Checksum & OD-10 Status

- **Fresh local pre-change backup:** `D:\ShaktiKram_Backups\pfs_pre_df06_df07_20261227T062144Z.dump`
- **Size:** `1,030,890` bytes
- **TOC entries (`pg_restore --list`):** `1,400` lines
- **SHA-256:** `896948E0984044756AF32B958FB8CF814FA1EC0AD8F92993818BF82CCA1C4F1B`
- **Isolated restore verification:** **PASS** on disposable `postgres:17-alpine` container (5 expected Supabase-only warnings: pre-created `auth`/`extensions` schemas + unavailable `supabase_vault`); container deleted immediately afterward.
- **OD-10 off-machine status:** **OPEN (awaiting owner action).** `D:\ShaktiKram_Backups\` is on the same laptop and is **not** an independent off-machine backup.
- **Exact owner copy & verify steps:**
  1. Copy `D:\ShaktiKram_Backups\pfs_pre_df06_df07_20261227T062144Z.dump` to an external drive, NAS, or encrypted cloud storage outside this laptop.
  2. Recompute SHA-256 on the off-machine copy (Windows: `Get-FileHash <dest> -Algorithm SHA256`; macOS/Linux: `sha256sum <dest>`) and confirm it equals **`896948E0984044756AF32B958FB8CF814FA1EC0AD8F92993818BF82CCA1C4F1B`**.
  3. Confirm completion to authorize running `df07_confirm_exercise_types.sql.draft` and `df06_reconcile_skills_multi_primary.sql.draft` against persistent PostgreSQL.

---

## 6. Database Changes Executed vs Prepared

- **Executed on persistent PostgreSQL:** **None.** Baseline verified read-only (`exercises=225`, `confirmed=0`, `exercise_muscles=853`, `workout_sessions=21`, `session_exercises=138`, `sets=342`, `working_sets=329`, `personal_records=90`, `schedule_entries=55`, `profile_versions=3`, `body_measurements=6`, `daily_checkins=4`, `max exercise rev=4653`, `max em rev=4642`, `max profile rev=5689`, `max bm rev=5692`).
- **Prepared (rehearsed twice each on scratch PG, 100% idempotent):**
  - `df07_confirm_exercise_types.sql.draft` — Run 1: `214` updated/confirmed; Run 2: `0`. `AUDIT_EX=214`, `EX_REV_MAX=5906`.
  - `df06_reconcile_skills_multi_primary.sql.draft` — Run 1: `133` inserted; Run 2: `0`. `EM_LIVE=986`, `EM_PRIM=361`, `EM_SEC=625`, `EM_DUPS=0`, `EM_REV_MAX=6039`.
  - Updated `backend/supabase/seed_skills_exercises.sql` — Run post-draft: `0 inserted, 74 skipped, 0 links added`.
  - Zero new schema migration required (no column/table/constraint changes needed); `backend/supabase/migrations/` history untouched.

---

## 7. D-F07 and D-F08 Final Verification Results

- **D-F07:** **214/225** ready (`35/36` historical, `96.4%` working sets), **`11/225`** held (`Back extension` payload conflict + `8` `weighted` `resistance_bands` + `Farmer's carry` + `Walking lunges`). Status: **OPEN** pending OD-10 persistent execution + `Back extension` resolution.
- **D-F08 (verified live on PostgreSQL, zero raw personal values logged):**
  - `profile_versions` latest `version = 3` (`rev 5689`): `has_dob = true` (`age_in_18_59 = true`), `has_height_cm = true` (`height_within_365d = true`), `has_sex_mf = true` (`preferences` keys: `["name", "sex"]`).
  - `body_measurements` (`rev 5692`): `weight` (`3` rows, in valid range, latest `2026-12-12`, `manual`), `waist` (`2` rows, in valid range, latest `2026-12-27`, `manual`), `body_fat` (`1` row, in valid range, latest `2026-12-27`, `manual`, `circumference_estimate`).
  - **All D-F08 input requirements are satisfied.**
  - **M4-032 / M4-033 disclosures verified intact** in `disclosures_v1.0.json`: estimate (not measurement), US-adult DXA calibration / not validated for Indian/South Asian populations, no population correction applied, nominal 90% range (~±5.7 pp), FFM ≠ skeletal muscle, scale weight ≠ DXA mass, and legacy Navy/circumference readings kept strictly separate from RFM trends (critical because a `circumference_estimate` reading exists on `2026-12-27`).
  - RFM activation remains **conditional** on explicit Stage 4 owner acceptance + disclosure acknowledgement + updated APK.

---

## 8. Final Status of All 19 Registered Outputs (`skx_method_registry_v1.2`)

All 19 outputs retain `active: false` and `recommendation_eligible: false` in `method_registry_v1.2.json` (unchanged; SHA-256 sidecars verified). **Recommendations permitted: `0 / 19`.**

| # | Model / Output ID | Eligibility | Rollout Disposition | Remaining Gate / Blocker |
|---:|---|---|---|---|
| 1 | `m1/f01_e1rm_kg` | `personal_deterministic` | Conditional (Stage 3) | `D-F07_TYPE_CONFIRM` (apply post OD-10; `Back extension` held) |
| 2 | `m1/f02_session_best_e1rm_kg` | Same | Conditional (Stage 3) | Same |
| 3 | `m1/f03_f05_f06_f10_personal_records` | Same | Conditional (Stage 3) | Same |
| 4 | `m1/f04_rel_strength` | Same | Conditional (Stage 3) | Same |
| 5 | `m1/f07_session_volume_load_kg` | Same | Conditional (Stage 3) | Same |
| 6 | `m1/f08_relative_intensity` | Same | Conditional (Stage 3) | Same |
| 7 | `m1/f09_exposure_frequency` | Same | Conditional (Stage 3) | Same |
| 8 | `m1/f07_volume_f08_intensity_f09_freq` | Same (alias) | Conditional (Stage 3) | Same |
| 9 | `m1/f11_theil_sen_trend` | Same | Conditional (Stage 3) | Same |
| 10 | `m1/f14_plateau_and_o3_hgbt` | `research_only` | **Disabled permanently** | `DM1-12`, `M1-014/M1-002` |
| 11 | **`m2/checkin_descriptive_summary`** | `descriptive_only` | **Approved local Stage 1 (post-rebuild)** | None (owner opt-in after `1.1.1+102`) |
| 12 | `m2/b1_b2_recovery_baselines` | `personal_baseline` | **Disabled (stub-only)** | `D-E14_PMDATA` (`BLOCKED_COMMERCIAL`), `D-E14_SOCCERMON`, `M2-PMD-003`, `D-F09_REDESIGN` |
| 13 | `m3/m01_direct_m02_indirect_exposure` | `personal_deterministic` | Conditional (Stage 5) | `D-F06_AUDIT` (semantic review), `M3-012` |
| 14 | `m3/m05_m06_frequency_diversity` | Same | Conditional (Stage 5) | Same |
| 15 | `m3/m07_m08_delta_consistency` | Same | Conditional (Stage 5) | Same |
| 16 | `m3/m13_m14_context_sufficiency` | `descriptive_only` | Conditional (Stage 5) | Same |
| 17 | `m3/r1_r6_muscle_rules` | `descriptive_only` | **Disabled / no recommendations** | `D-F06_AUDIT`, `M3-012`, `M3-013` (`BLOCKED`) |
| 18 | **`m4/bmi_whtr_weight_trends`** | `personal_deterministic` | **Approved local Stage 2 (post-rebuild)** | None (`OD-08` owner ref; owner opt-in after `1.1.1+102`) |
| 19 | `m4/rfm_recal_bf_fm_ffm` | `personal_provisional_restricted` | Conditional (Stage 4) | D-F08 inputs verified; `M4-032/M4-033` disclosure ack + owner opt-in |

---

## 9. Exact Local Activation Instructions (After Rebuilding `1.1.1+102`)

1. Install the signed `1.1.1+102` update (preserves `com.shaktikram.shaktikram` and existing data; includes `currentIntelligenceAsOfUtc()` IST causality fix and causal `personal_targets` selection).
2. Open **Settings → Data & sync → Intelligence flags** and expand the card.
3. Enable **Stage 1 · M2 descriptive wellness** (`m2DescriptiveWellness = true`) and verify **Lifestyle → Recovery** shows logged 1–5 values with explicit polarity and `DIS_M2_DESCRIPTIVE_ONLY`.
4. Enable **Stage 2 · M4 body metrics** (`m4BodyMetrics = true`) and verify **Progress → Body** shows `BMI` and `WHtR` separately from the `2026-12-27` Navy/circumference reading with `DIS_M4_SCALE_VS_DXA`.
5. Keep **Stage 3 (`m1StrengthAnalytics`)**, **Stage 4 (`m4RfmEstimates`)**, **Stage 5 (`m3ExposureAnalytics`)**, and **Stage 6 (`m3Recommendations`)** OFF until their gates clear.
6. **Rollback:** toggle any switch OFF immediately (local-only preference; zero DB mutation).

---

## 10. Remaining Scientific & Licensing Restrictions

- `DM1-12` (`OPEN`), `M1-014/M1-002` (`OPEN`) — M1 O3 HGBT & Jukic excluded.
- `D-E14_PMDATA` (`BLOCKED_COMMERCIAL`), `D-E14_SOCCERMON` (`OPEN`), `M2-PMD-003` (`OPEN`), `D-F09_REDESIGN` (`OPEN`) — M2 B1/B2 baselines stub-only.
- `M3-012` (`OPEN`) — no external-catalogue MIT notice currently bundled (only needed if external catalogue data is used). Note: `assets/anatomy/NOTICE.md` records `vulovix/body-muscles` **Apache 2.0** attribution; copying the upstream Apache 2.0 `LICENSE` text remains a noted ship-item there.
- `M3-013` (`BLOCKED`) — Pelland source absent; M3 recommendations blocked.
- `D-F06_AUDIT` (`CONDITIONAL`) — technical reconciliation prepared; semantic review open.
- `M4-032/M4-033` (`CONDITIONAL_DISCLOSURE`) — locked R2 disclosures enforced; no South Asian correction.
- `OD-10_BACKUP` (`OPEN`) — off-machine copy + SHA-256 verification required before persistent DB writes.

---

## 11. Files Changed / Added in This Assignment

- **Modified:**
  - [seed_skills_exercises.sql](file:///f:/Projects/ShaktiKram/backend/supabase/seed_skills_exercises.sql) (removed single-primary truncation guard at lines 697–699)
  - [SKX_EXERCISE_TYPE_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_EXERCISE_TYPE_REVIEW.csv) (`225` rows updated with final decisions & payload verification)
  - [SKX_MUSCLE_MAPPING_REVIEW.csv](file:///f:/Projects/ShaktiKram/SKX_MUSCLE_MAPPING_REVIEW.csv) (`225` rows updated with D-F06 reconciliation decisions)
- **Added:**
  - [df07_confirm_exercise_types.sql.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/df07_confirm_exercise_types.sql.draft)
  - [df06_reconcile_skills_multi_primary.sql.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/df06_reconcile_skills_multi_primary.sql.draft)
  - [restriction_config_v1.3.json.draft](file:///f:/Projects/ShaktiKram/docs/drafts/phase_f/restriction_config_v1.3.json.draft) + `.sha256`
  - [SKX_INTELLIGENCE_FINAL_RELEASE_READINESS.md](file:///f:/Projects/ShaktiKram/SKX_INTELLIGENCE_FINAL_RELEASE_READINESS.md)
- *(Preserved from earlier step, uncommitted: 7 Dart files for IST `asOf` / `personal_targets` fixes + `intelligence_integration_fixes_test.dart` + prior reports. Zero `v1.2` JSON assets or `databaseVersion` modified.)*

---

## 12. Focused Verification Results

- **Fresh backup + isolated PG 17 restore:** **PASS** (`1,030,890` bytes, `1,400` TOC lines, SHA-256 verified).
- **Scratch rehearsal (`df07` ×2, `df06` ×2, `seed_skills_exercises.sql`):** **PASS** (100% idempotent, `214` confirmed, `11` unconfirmed, `986` total links, `0` duplicates, `214` audit updates on `exercises`, all user table counts preserved).
- **Live `v1.2` asset SHA-256 verification:** **PASS** (`method_registry_v1.2.json`, `restriction_config_v1.2.json`, `disclosures_v1.0.json`, `rfm_recal_inference_params_v1.0.json` all match sidecars identically).
- **D-F08 live read-only verification:** **PASS** (all required inputs present & in range; no raw personal values exposed).
- **Reused prior verified results (no Dart/Python app code modified here):** `133/133` Intelligence/Progress/Reports tests passed; `88/88` M1–M4 parity vectors passed; `54/54` targeted sync tests passed; prior Skills tests and integration validation passed.

---

## 13. Readiness for Final Signed APK Build & Physical-Phone Checklist

- **Is the source ready for the signed `1.1.1+102` APK build?** **Yes** — for Stage 1 (`m2DescriptiveWellness`) and Stage 2 (`m4BodyMetrics`) local opt-in (plus existing Skills, sync, and IST `asOf` / `personal_targets` fixes). Bump `application/pubspec.yaml` to `1.1.1+102` (and `v1.1.1` label in `settings_screen.dart`) when ready to build; preserve `com.shaktikram.shaktikram` and existing release keystore.
- **Physical-phone checklist for `1.1.1+102`:**
  1. Confirm in-place upgrade over `1.1.0+101` preserves local data, `0` pending sync ops, and Tailscale HTTPS connectivity.
  2. Default fail-closed check: verify zero Intelligence cards render before toggling switches.
  3. Enable Stage 1 (`m2DescriptiveWellness`): check **Lifestyle → Recovery** (`DescriptiveWellnessCard` native 1–5 polarity + disclosure; same-day IST check-in stays strictly causal).
  4. Enable Stage 2 (`m4BodyMetrics`): check **Progress → Body** (`BMI`, `WHtR` separate from `2026-12-27` Navy/circumference reading).
  5. Optional Reports export check over Tailscale HTTPS (`Include Intelligence snapshot`).
  6. Regression smoke: check Skills tab, workout logging, offline sync round-trip, and notifications.

---

## 14. Remaining Owner Decisions

1. **OD-10 off-machine backup:** Copy `pfs_pre_df06_df07_20261227T062144Z.dump` off-machine, verify SHA-256, and authorize executing `df07_confirm_exercise_types.sql.draft` & `df06_reconcile_skills_multi_primary.sql.draft`.
2. **`Back extension` payload conflict:** Clarify whether the `9/12` historical sets with `weight_kg > 0` were weighted (`weighted_bodyweight`), erroneous kg (`bodyweight`, accepting M1 abstention), or to be edited.
3. **Optional logging policy:** Decide whether/how to support qualitative band tension (`8` `resistance_bands` rows), distance (`Farmer's carry`), and unilateral load/reps (`Walking lunges`).
4. **Stage 4 RFM acceptance:** Explicitly accept locked `M4-032/M4-033` disclosures if you want to enable `m4RfmEstimates` after `1.1.1+102`.
5. **Version bump & build go-ahead:** Confirm bumping to `1.1.1+102` and building the signed APK (plus whether to promote `restriction_config_v1.3.json.draft` after DB writes finish).
