# Intelligence module: conventions, interface integration and Batch 1 handoff (IT-01)

Status: IT-01 foundation, revision R2-aligned (2026-12-23). Documentation only: no code, no migration executed, no UI or Insights change. Authority: `docs/TECHNICAL_CONTRACT.md` 11.A, `docs/DECISIONS.md` D46, the Phase F reconciliation and the scientific contracts supplied by Antigravity. Where this file and a frozen scientific contract disagree, the scientific contract wins and the difference goes to the owner.
Patch baseline: commit `f513464` (P10) in Claude A's worktree only. Claude A cannot inspect the owner's live repository; nothing here claims compatibility with it. Section 9 gives the commands the owner runs to check HEAD, Skills V7, the Supabase sequence and patch applicability.

## 1. Module layout and ownership
```
application/lib/features/intelligence/
  engine/{common,config,m1_strength,m2_recovery,m3_muscle,m4_body}/   pure Dart
  adapters/   data/   insights/   presentation/
application/assets/intelligence/      frozen artifacts + registry (IT-02, Antigravity)
shared/ml_parity/                     fixtures + manifests (IT-02, Antigravity)
application/test/intelligence/        tests (see ownership)
```
| Path | Owner task | Notes |
|---|---|---|
| `engine/common/**`, `engine/config/**` (interfaces, result types, math, windows, artifact loading and integrity) | IT-03a | shared contracts, frozen before any model engine |
| `engine/m1_strength/**`, `m4_body/**`, `m3_muscle/**`, `m2_recovery/**` | one bounded Claude B task per model | one model per assignment; no cross-model imports |
| `adapters/**`, `data/**` | IT-03 (Claude A) | record -> normalized input; Riverpod; cache |
| `insights/**`, `presentation/**` | IT-10 (Claude A) | composer, cards, disclosure widgets |
| `assets/intelligence/**`, `shared/ml_parity/**` | IT-02 (Antigravity) | nobody else edits; Claude A only intakes |
| `test/intelligence/support/**`, parity runner, `engine_purity_test`, `artifact_checksum_test` | IT-06 (Codex) | mechanical harness |
| `test/intelligence/engine/**` | the engine task's author | unit tests next to the engine |
| `test/intelligence/{adapters,data,insights}/**` | Claude A | |
| `core/db/schema.dart`, `entities.dart`, Supabase migrations, `pubspec.yaml` asset entries, router, sync | Claude A only (coordinated with Skills) | |
IT-01 creates no Dart files. The folders appear when their owning task adds real files.

## 2. Import boundaries (enforced later by IT-06's purity test)
| From | May import | Must not import |
|---|---|---|
| `engine/**` | `dart:core`, `dart:math`, `dart:convert`, `dart:typed_data`, `package:crypto`, other files inside the same engine tree under the rules below | `flutter`, `dart:ui`, `dart:io`, `dart:async` state, `riverpod`, `sqflite`, `shared_preferences`, anything under `lib/core`, other `features/**`, `assets`, network or clock access (time is an input) |
| `engine/mN_*` | `engine/common`, `engine/config` | any other `engine/mM_*` (models are independent); `adapters`, `insights`, `data`, `presentation` |
| `engine/common`, `engine/config` | each other only through `config` -> `common` direction | any model folder |
| `adapters/**` | `engine/common` types, `core/db`, repositories and enums in `features/training/data`, `features/settings/data/profile.dart`, lifestyle record readers | `insights`, `presentation`, legacy outputs (below) |
| `insights/**` | `engine/common` result types | repositories, adapters, Flutter widgets |
| `data/**` | engine, adapters, insights, `flutter_riverpod`, `core/db` | `presentation` |
| `presentation/**` | `data`, `insights` models, `core/widgets`, theme | `engine/mN_*` internals |
| other features | `intelligence/data` providers and `insights` cards only | `intelligence/engine/**` directly |
**Legacy firewall:** nothing under `intelligence/` may import `features/progress/data/progress_math.dart` (`groupSets`, `tierOf`, `navyBodyFat`, `liftChange`), `features/lifestyle/data/lifestyle_readiness.dart`, `core/insights/**`, `features/progress/data/progress_insights.dart` or any server briefing model. The engine's own enums (exercise type etc.) are distinct from the app's; adapters map between them.
Naming: files `snake_case.dart`; model prefixes `m1_`..`m4_`; method ids and output ids are exactly the registry strings (never retyped); assets `assets/intelligence/<name>_v<semver>.json`; tests `<unit>_test.dart` under the mirrored path.

## 3. Shared interface integration specification (expectations for IT-03a and IT-03; not implemented here)
Authority: Reconciliation document section 12 (R2 contract freeze, T01-T08; verified present) and the IT-02 registry `assets/intelligence/method_registry_v1.0.json` (`contract_authority` points to R2 section 12). IT-03a takes enum values verbatim from the registry `unified_envelope_axes`; this file never redefines them.

**`AnalyticResult` (R2 T02, five orthogonal axes, never collapsed):**
| Axis / field | Definition (verbatim from R2) |
|---|---|
| `availability_status` | `available`, `limited`, `insufficient`, `abstained`, `disabled`, `unavailable`. `unavailable` = checksum/runtime/NaN-Inf; `disabled` = policy off; `abstained` = missing mandatory input or out-of-range; `insufficient` = below history support; `limited` = valid with caveats (e.g. `f01_low_conf`, aging, `pending_changes`) |
| `output_class` | `measured`, `deterministic_calc`, `statistical_baseline`, `formula_estimate`, `rule_observation`, `research_prediction` |
| `scientific_eligibility` | `personal_deterministic`, `personal_provisional_restricted`, `personal_baseline`, `descriptive_only`, `research_only` |
| `evidence_tier`, `recommendation_eligible` | tier string where the model defines one (M3 rules: `OBSERVED`); boolean, `false` outside eligible M3 R5 |
| `deployment_flags` | `{implemented, eligible, licence_ok, active}`, four separate booleans; the UI renders a value only when all required flags pass |
| also carried | `uncertainty` (model-native, never one score), `reason_codes[]`, `restriction_codes[]`, `disclosure_ids[]`, `method_id`, `method_version`, `config_version`, `provenance {inputs_hash, pending_changes, last_full_sync, artifact_sha256}` plus `model_id`, `output_id`, `value`, `unit`, `observation_timestamp`, `calculated_at_utc`, `history_window`, `data_sufficiency` (readiness handoff section 3) |
Scientific eligibility, engineering availability, licence permission and feature activation stay separate fields.

Registered output ids (11): `f01_e1rm_kg`, `f04_rel_strength`, `f07_volume_f08_intensity_f09_freq` (grouped), `f11_theil_sen_trend`, `f14_plateau_and_o3_hgbt` (disabled/research-only), `checkin_descriptive_summary`, `b1_b2_recovery_baselines` (disabled/abstained), `m01_direct_m02_indirect_exposure`, `r1_r6_muscle_rules`, `bmi_whtr_weight_trends`, `rfm_recal_bf_fm_ffm`. Disclosure ids (12) are in `disclosures_v1.0.json`; the engine emits ids, the UI shows the registry copy.
| Topic | Application-side expectation | Owner |
|---|---|---|
| Normalized inputs | Plain immutable value types in `engine/common`, no app classes: `SetInput`, `ExerciseInput` (effective type + `type_source` explicit/unknown), `BodyMeasurementInput`, `ProfileInput` (height, date of birth, optional sex), `CheckinInput`, `MuscleContextInput`. Missing is `null`, never 0 or a default | types: IT-03a; filling them: IT-03 |
| Engine boundary | Each engine exposes pure functions: (normalized inputs, config, `asOf`) -> list of results. No I/O, no clock, no globals. Errors become `unavailable` results, not exceptions across the boundary | IT-03a interface, model tasks |
| Registry/config | Method ids, versions, thresholds, restrictions and activation flags come from the IT-02 registry JSON passed in as parsed data. No scientific constant is a Dart literal | IT-02 files, IT-03a loader interface |
| Artifact loading | `data/` reads bytes from the asset bundle and hands bytes to the engine-side checker; checksum mismatch makes the dependent output `unavailable` (never silently falls back). The RFM file must hash to `f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3` | IT-03a (check), IT-03 (loading) |
| Result envelope | One type for all models with exactly the fields above | IT-03a |
| Reason codes and disclosures | Codes (`reason_codes`, `restriction_codes`) and `disclosure_ids` are strings from the registry; the engine emits ids only, the UI maps ids to approved copy (`presentation`). Unknown id renders a generic "details unavailable" and is logged in debug | engine ids, IT-10 copy |
| Provenance / `inputs_hash` | Hash over the canonical serialization of the normalized inputs actually used plus method and config versions (algorithm named in the registry; SHA-256). Provenance lists source entities, counts, first/last observation date, and `pending_changes` | IT-03a defines, IT-03 supplies |
| Causal windows | Every computation takes an explicit `asOf`. A record counts only if its observation instant is at or before `asOf`; windows are measured in the record's own stored `local_date`, not the phone's current date or zone. Records with `occurred_at` count when `occurred_at <= asOf`. **Day-resolution records** (`occurred_at` null, e.g. all historical check-ins): R2 and the IT-02 fixture `historical_day_resolution_no_invented_timestamp` fix only the observation *date* (`local_date`), never a time, and forbid using `created_at` as observation time. Application rule (not stored anywhere, not a timestamp): such a record is eligible only when `asOf`'s local date is strictly later than the record's `local_date`; for an `asOf` on the same local day it is excluded, so no future or same-day-later observation leaks into a historical calculation. IT-02 has no fixture for this boundary; reported to Antigravity (section 7) and conditional until confirmed | IT-03a semantics |
| Profile selection (height, sex, age) | Causal: the profile version whose `effective_from <= observation instant < effective_to`. Effective dates are always read from the live profile-version rows, never hard-coded. Evidence: the Phase D export (`shared/ml_parity/real_data/real_profile_versions.csv`, from `reconciled.db` of 2026-12-10) shows version `pv_01` height 172.0 effective 2026-09-01 and `pv_02` height 174.0 effective 2026-12-09T09:59:13Z. The owner confirmed 174 cm as current height; that confirmation does not create or change any historical date, and the live profile may have newer versions than the export. Nothing is overwritten. Age comes from `date_of_birth` at the observation date | IT-03 |
| Edit/delete invalidation | Providers watch a data-revision signal per source entity. Any create, edit, soft delete, pull or merge of `sets`, `session_exercises`, `workout_sessions`, `exercises`, `exercise_muscles`, `body_measurements`, `profile_versions`, `daily_checkins`, `muscle_assessments`, `personal_targets`, `injuries`, `planned_breaks` invalidates results that read them, and downstream windows (4w/8w/90d) are recomputed lazily when next watched | IT-03 |
| Offline / partial sync | Computation uses local records (including unsynced edits). Provenance records `pending_changes` and whether the last pull completed. A result is shown with pending changes only if its sufficiency and eligibility gates pass on the data present; incomplete history never counts as sufficient | IT-03 |
| Cache keys | `insight_cache` key `intel:v1:<model_id>:<output_id>:<subject>`; payload JSON includes `inputs_hash`, `method_version`, `config_version`, `calculated_at`. Mismatch means ignore. The table has no `inputs_hash` column (shipped schema: key, payload, fetched_at) and none is added. Note `clearInsights()` and the reset path delete every row of `insight_cache`: acceptable because the cache is disposable | IT-03 |
| Exercise type and bodyweight (shared with Skills) | One adapter helper resolves an exercise's effective type and a dated bodyweight series. Claude A owns the file; Skills code must call it, not copy it. Legacy exercises without a confirmation marker resolve to `unknown` for Intelligence even though the app displays them as weighted | IT-03 (Claude A), Skills B reuse |
| Recovery check-ins | All six current fields are descriptive-only inputs; `pain_flag` goes to the M3 injury guard only. New rows may carry `occurred_at` + `tz_offset_minutes`; old rows are day-resolution forever | IT-03 |

## 4. Descriptive-only rules already decided (carried into every task)
Epley is the default displayed formula only; the engine always carries the formula id. Reps above 10 are shown with the low-confidence label, no 12-rep cap. Adductors count in authoritative exposure and coverage with an exposure-only, no-shape marker, never "unmapped". Sex lives in `profile_versions.preferences.sex` as `M`, `F` or absent. **WHtR needs eligible waist and height only; missing sex alone never suppresses WHtR.** RFM_recal additionally needs sex (`M`/`F`) and age 18-59; missing waist makes both abstain, missing sex makes RFM abstain only. D-F06 stays **conditional**: the IT-02 audit is a structural pass only (`CONDITIONAL_STRUCTURAL_PASS_SEMANTIC_REVIEW_REQUIRED`); M3 outputs remain `eligible=false`/`active=false` in the registry, and structural coverage never activates M3.

## 5. Current compatibility findings (targeted; baseline `f513464`)
| Item | Finding | Effect |
|---|---|---|
| Local DB version | `databaseVersion = 6`; migrations V1..V6 exist in `core/db/schema.dart`; no V7 in this tree | Intelligence needs no local schema version. Do not claim V7 |
| Skills V7 | only a reservation in Claude A's Skills contract; no Skills code or V7 migration in this tree. **Live state unknown to Claude A** | owner/Claude B must confirm in the live repo before anyone edits `schema.dart` |
| Supabase sequence | tree ends at `20261211000200_muscle_targets.sql`. `20261215000100_exercise_types.sql` (Claude B, P4) and a pending Skills equipment migration are outside this tree | executable timestamp must be chosen after listing the live `migrations/` directory; drafts use no real timestamp |
| `exercise_type` | app code (`features/training/data/exercise_type.dart`) reads `exercise_type`, falls back to `weighted` when missing; column comes from the P4 migration. No confirmation concept exists | add nullable `exercises.type_confirmed_at`; absent or null = unconfirmed |
| Profile preferences | `profile.dart` already reads `preferences` jsonb (the name is stored there). The column exists (`jsonb not null default '{}'`) | no migration for sex. **Risk:** every profile edit creates a new version via `pfs_new_version`; IT-09 must copy all existing preference keys forward so `sex` and `name` are never dropped |
| Waist | `waist` is an allowed measurement type (`lifestyle_service.dart:263`, server enum). The only UI path today saves it as a side effect of the male-only Navy calculator (`progress_body.dart:429`) | OD-09 needs a standalone optional waist entry later (IT-09). No schema change |
| `daily_checkins` | columns: `local_date` (unique per live row), six 1-5 fields, `pain_flag`, `notes`, standard sync columns. No `occurred_at`, no `tz_offset_minutes` | add the two nullable columns |
| Sync of additive fields | server write path `pfs_check_payload_keys` allows exactly the table's real columns and **rejects unknown keys** with `validation_failed`; pull returns `to_jsonb(t)` so new columns flow to the phone automatically; local `records` stores generic JSON | **Critical:** an app that sends `occurred_at` before the migration is applied will have those check-in ops refused. Refused ops must never be discarded, so the writer must not send new keys until the column exists (see 6.4) |
| Old app builds | unknown keys in pulled JSON are ignored by the models | safe |
| `insight_cache` | `key, payload, fetched_at`; local-only; wiped by clear/reset | compatible with `intel:` keys as specified |
| Skills dependencies | shared helper for effective exercise type and dated bodyweight; shared files `schema.dart`, `entities.dart`, Supabase migrations | coordinate through Claude A |
Not re-checked (outside IT-01 scope): reports, notifications, UI.

## 6. Additive migration plan (drafts only)
Drafts: `docs/drafts/phase_f/intelligence_additive_columns.sql.draft` (not in `backend/supabase/migrations/`, not executable by the migration runner).
1. **Fields**
| Table.column | Type | Null | Meaning |
|---|---|---|---|
| `exercises.type_confirmed_at` | `timestamptz` | yes, no default | when the owner explicitly confirmed `exercise_type`; null = unconfirmed (all existing rows) |
| `daily_checkins.occurred_at` | `timestamptz` | yes, no default | the instant the person was describing/filling the check-in, new rows only. Canonical name; no `observed_at` |
| `daily_checkins.tz_offset_minutes` | `smallint` | yes | minutes east of UTC at `occurred_at` (matches injuries); required together with `occurred_at` |
Check: both null or both set; offset between -840 and 840. `questionnaire_version` is deferred. `created_at` stays the first-sync server time and is never reinterpreted as observation or reporting time.
2. **Existing records:** untouched, null/null forever; no backfill.
3. **Old app compatibility:** old builds never send the new keys and ignore them on pull.
4. **Allowlist / serialization:** no allowlist edit (dynamic from `pg_attribute`). Later (IT-09, not now): Dart entity JSON gains the keys; the check-in writer sets them only when the server capability is known (probe the column through a read, or an owner-set flag after the migration is confirmed); `shared/api_contracts` entity docs updated.
5. **Safe order:** (a) off-machine backup verified by the owner; (b) list the live migration directory and choose the timestamp; (c) apply to a scratch copy and run `backend/tests/run.sh`; (d) apply to the real database; (e) only then ship an app build that writes the keys.
6. **Rollback:** nothing is dropped. If the app side must be reverted, leave the columns unused. A `drop column` is a separate owner-approved step, only after confirming no non-null data, and is commented in the draft.
7. **Backup prerequisite: OPEN.** Off-machine backup is unverified; no migration may run.
8. **Tests to add with the real migration (IT-09):** columns exist and are nullable; pair check accepts null/null and set/set and rejects half-set; old rows unchanged; `api_apply_operations` accepts the new keys after the migration and rejects them before; backup/restore round trip includes the columns.

## 7. IT-02 intake checklist (package `SKX_Phase_F_IT02_Scientific_Reference_v1.0.zip`)
Claude A does not generate or edit any of these files.
1. Extract into an empty directory; `sha256sum -c` the supplied manifest; every file listed, none extra, none missing.
2. Layout: the ZIP holds `shared/ml_parity/**`, `assets/intelligence/**`, `reports/**`, `README.md`, `package_manifest.json`. No Dart, no migrations, no `.joblib`. Destination mapping is in section 7.1.
3. JSON/YAML parse cleanly; each file declares a schema version; registry method ids unique; every output id used in fixtures exists in the registry.
4. RFM file byte-identical, SHA-256 `f8520f92...0c9e3`; registry reads intercept, slope and half-width from it.
5. Fixtures follow `{function, cases[{name, input, expect}]}` with a sibling manifest holding versions and tolerances; tolerances match IT-02/R2 T05: arithmetic `|actual-expected| <= max(1e-6, 1e-6*|expected|)`; `FM+FFM == weight_kg` within 1e-9; M3 weekly target conversion 1e-9; M3 set counts exact integers; Theil-Sen (`slope_pct_per_month`) abs 1e-4. Stricter output-specific tolerances in a fixture manifest override these. Exact comparison for rule ids, `evidence_tier`, `recommendation_eligible`, reason/restriction codes, `availability_status`, `output_class`, `scientific_eligibility`, `f01_low_conf`, `disclosure_ids`, integers, booleans, dates and SHA-256; no NaN/Infinity.
6. Coverage cases present: warm-up/working order, sequential `set_order`, same-date sessions, unknown exercise type, `>10` reps with low-confidence flag and Brzycki at 37+, missing waist/sex abstention, age outside 18-59, weekly target = four-week / 4, adductors exposure-only, global break `""`, confirmed rest vs unlogged, causal ordering, edit/delete, offline, partial sync, M2 descriptive-only/abstained.
7. Registry carries the four separate flags (engineered, eligible, licence, active) per output, M2 baselines disabled/abstained, S1/S2 inactive, S3 disabled, M03 disabled, M04/M12 deferred, M16 blocked, O3 research-only.
8. Mapping audit lists adductors as exposure-only counted in coverage; native role semantics (primary = direct, secondary = indirect) stated with evidence or marked unverified; no catalogue mapping changed.
9. No competing file for anything Claude A owns (no adapter, no schema, no registry copy outside `assets/intelligence`).
10. Asset size is acceptable (JSON only) and `pubspec.yaml` needs `assets/intelligence/` added (Claude A, IT-03).
### 7.1 Destination mapping (ZIP unchanged)
| In the ZIP | Destination in the main repository | Owner after intake |
|---|---|---|
| `shared/ml_parity/**` | `shared/ml_parity/**` (repository root) | Antigravity |
| `assets/intelligence/*.json` and `.sha256` | `application/assets/intelligence/` | Antigravity (Claude A only adds the `pubspec.yaml` asset line in IT-03) |
| `reports/d_f06_native_muscle_mapping_audit_v1.0.{json,md,sha256}` | `docs/intelligence/it02/reports/` | Antigravity |
| `README.md`, `package_manifest.json(+.sha256)` | `docs/intelligence/it02/` | Antigravity |
Paths inside `package_manifest.json` are ZIP-relative; after copying, `assets/intelligence/` becomes `application/assets/intelligence/` and checksums are unchanged (files are copied byte for byte).

### 7.2 Intake result (actual package inspected 2026-12-23)
ZIP SHA-256 `72ba19ae...2a21` matches. 43/43 manifest entries and all sidecars verify; no unlisted or binary files; RFM artifact `f8520f92...0c9e3` byte-identical. Counts match Antigravity's report: cases M1 35, M2 7, M3 9, M4 16 (67); 11 registry outputs; 13 restriction gates; 12 disclosures; 11 real-data files. Envelope enums in the registry equal R2 T02. Disclosure wording equals R2 T07. M2 baselines are `disabled`/`abstained`, S1/S2 inactive, S3 disabled; M1 plateau/O3 disabled and research-only; M3 outputs `eligible=false`.
**Genuine contract-coverage defects for Antigravity (files not modified by Claude A):**
1. M1 personal records (f03/f05/f06): no registry output and no fixture case.
2. M1 intensity (f08) and frequency (f09): listed in the grouped registry output but no fixture case; volume (f07) appears only inside `session_and_contract_cases.json` (`warmup_excluded_and_zero_wt_bw_excluded`, one delete case); no equipment-isolation case. f02 session-best is covered only inside session cases and has no registry output id of its own.
3. M3 rules: only R1 has a branch case (`r1_injury_beats_break_and_insufficiency`); R2-R6 appear only in the precedence list, so R2, R3, R4, R5, R6 selection is untested. M3 frequency/consistency outputs (M05-M08, M13-M14) have no registry entry.
4. Theil-Sen: unit (`slope_pct_per_month`) and 4/21/90 minimums are present, but there is no case for the 90-day window excluding older points and none for a negative slope.
5. M4 WHtR: no case showing WHtR `available` with `sex_code` null, and no WHtR abstention on missing waist/height; `missing_sex_abstains` and `missing_waist_abstains` cover RFM only.
6. M2/day-resolution: no fixture defines whether a same-local-day day-resolution check-in may enter a calculation as of that day (section 3 causal rule).
7. Minor: `real_profile_versions.csv` gives age 21 at 2026-12-09 (column `age_years_at_2026_12_09`) while Phase D text and several M4 fixtures use age 22; eligibility (18-59) is unaffected, but one should be corrected.
Conditional, not defects: D-F06 semantic review; M3 eligibility; all `OD-10`, licence and M4-032/033 gates.

## 8. Handoff for IT-03a (Claude B) and IT-06 (Codex)
Baseline: `f513464` plus the IT-01 patch. Dependency order: IT-02 package accepted -> IT-03a (interfaces, result types, math, windows, artifact check; no model logic) -> in parallel one bounded task each for M1, M4, and the harness IT-06 -> M3 after its mapping audit gate -> M2 contracts last (disabled/abstention paths only).
| Task | Writes only | Needs | Acceptance |
|---|---|---|---|
| IT-03a (sole owner of `engine/common/**` and `engine/config/**`; Claude B per R2 T08) | `engine/common/**`, `engine/config/**`, `test/intelligence/engine/common/**` | IT-02 registry + R2 T02 envelope (section 3), `package:crypto` already in `pubspec.yaml` | no forbidden imports; unit tests for windows, medians, Theil-Sen interface, hash, checksum; interfaces documented; no model code |
| IT-06 | `test/intelligence/support/**`, parity runner, purity and checksum tests | IT-02 fixture format and manifests (`{function, cases[{name,input,expect}]}` + sibling `manifest.json` with per-file `tolerance`), section 2, tolerances in 7 | runs on a sample fixture; compares with the exact rules in 7; import rule check matches section 2; **may build independent fixture parsing/comparison utilities, but only in `test/intelligence/support/**`, written against the frozen IT-03a interfaces; it never edits `engine/**`, and integration with engine code waits for the IT-03a freeze** |
| M1 / M4 tasks | their own `engine/mN_*/**` + tests | IT-03a frozen, fixtures | parity green per tolerance rules |
Known compatibility issues for the tasks: legacy `weighted` default must not read as verified; Dart `e1rm()` has no cap and the old SQL used 1-12, neither is reused; `groupSets` and the readiness percentage are forbidden inputs; `daily_checkins` has no timestamp for history.
Outstanding migration prerequisites: backup confirmation, live migration listing, IT-09 authorisation. Continuation point if interrupted: all seven IT-01 deliverables are in this file, the contract amendment, `docs/drafts/phase_f/`, and the module README.

### 8.1 Final IT-03a and IT-06 input requirements
- IT-03a needs: accepted IT-02 files at the destinations in 7.1 (registry, restriction config, disclosures, RFM artifact); section 3 envelope and window rules; section 2 import rules; no model logic; the open coverage defects in 7.2 do not block IT-03a (they affect model fixtures, not shared interfaces).
- IT-06 needs: `shared/ml_parity/**` at the repository root; the tolerance table in 7; IT-03a's frozen result/config interfaces before any engine-facing harness code; M1 items 1, 2, 4, 5 and M3 item 3 above wait for Antigravity's fixture additions before those branches can be checked.

## 9. Live-repository check (owner runs; Claude A cannot inspect the live repository)
```
git status --short && git log --oneline -3
grep -n "databaseVersion" application/lib/core/db/schema.dart
grep -n "migrationV7" application/lib/core/db/schema.dart || echo "no V7"
ls backend/supabase/migrations | tail -5
git apply --check IT01-intelligence-foundation-R2.patch
```
Expected on an unchanged P10 tree: clean status, `databaseVersion = 6`, "no V7", last migration `20261211000200` or later (P4's `20261215000100` and any Skills migration should appear if applied). If HEAD differs from `f513464`, `git apply --check` may report conflicts in `docs/DECISIONS.md` (the new D46 row) or `docs/TECHNICAL_CONTRACT.md`; report the output rather than forcing it. Skills work is untouched by this patch.

## 10. Batch 3 implementation status (2026-12-24, runtime-unverified)

Implementation completed (compilation, analyzer, Flutter tests, scientific parity execution, and live migrations remain deferred; official milestones stay 20/24):
- **IT-04 (`engine/m1_strength/`):** Pure Dart `m1_formulas.dart`, `m1_session_analytics.dart`, `m1_engine.dart`. Supports all 10 registered M1 outputs (`f01_e1rm_kg`, `f02_session_best_e1rm_kg`, `f03_f05_f06_f10_personal_records`, `f04_rel_strength`, `f07_session_volume_load_kg`, `f08_relative_intensity`, `f09_exposure_frequency`, grouped alias `f07_volume_f08_intensity_f09_freq`, `f11_theil_sen_trend`, and disabled/research-only `f14_plateau_and_o3_hgbt`).
- **IT-05 (`engine/m4_body/`):** Pure Dart `m4_params.dart`, `m4_formulas.dart`, `m4_engine.dart`. Loads RFM coefficients strictly from SHA-256-verified artifact bytes (`f8520f92...0c9e3`); keeps WHtR independent of sex and RFM failures; preserves disclosures and legacy Navy separation.
- **IT-03 (`adapters/`, `data/`):** `intelligence_input_adapter.dart` (shared effective exercise-type and dated bodyweight helpers for Skills reuse, canonical set ordering, paired-null check-ins without `created_at` substitution, muscle context preserving null vs empty), `intelligence_cache.dart` (`intel:v1:<model_id>:<output_id>:<subject>`), offline-first `intelligence_repository.dart`, and lazy Riverpod `intelligence_providers.dart`.
- **IT-09 (input & gating prep):** Optional `preferences.sex` (`M`/`F`/null) in profile & dialog; standalone waist logging (cm) in `progress_body.dart`; explicit `type_confirmed_at` support on `Exercise` and exercise service/form; paired `occurred_at`/`tz_offset_minutes` on `DailyCheckin` and `saveCheckin`; fail-safe `core/sync/server_capabilities.dart` defaulting to `false`. No local `databaseVersion` bump (Skills V7 preserved) and no live migration executed (`docs/drafts/phase_f/intelligence_additive_columns.sql.draft` remains unapplied).
- **Parity handlers:** `test/intelligence/support/m1_m4_parity_handlers.dart` registers all 60 M1 (41) and M4 (19) cases; M2 (13) and M3 (15) remain explicitly `pendingImplementation`.

## 11. Batch 4 implementation status (2026-12-24, runtime-unverified)

Implementation completed (compilation, analyzer, Flutter tests, scientific parity execution, and live migrations remain deferred; official milestones stay 20/24):
- **ML reference access resolved via `read_file`:** Direct read access confirmed for `engineer_model3_rules.py`, `engineer_model3_app.py`, `model3_common.py`, `engineer_model1_app.py`, `model1_common.py`, `phase_f_handoff_contracts.json`, and Phase D/E/F handoff specs (sandboxed shell `Get-ChildItem` remains denied on `F:\Projects\ShaktiKram_ML`). Both carried-forward M1 reconciliations confirmed verbatim (`engineer_model1_app.py`: standard-confidence `<=10` reps preferred for `f02_session_best_e1rm_kg`, and `30.4375` days/month in `_theil_sen_pct_per_month`).
- **IT-07 (`engine/m3_muscle/`):** Pure Dart `m3_types.dart`, `m3_exposure.dart`, `m3_rules.dart`, `m3_engine.dart`. Supports all 5 registered M3 outputs (`m01_direct_m02_indirect_exposure`, `m05_m06_frequency_diversity`, `m07_m08_delta_consistency`, `m13_m14_context_sufficiency`, `r1_r6_muscle_rules`) with separate M01/M02, quarantined `groupSets`, `direct > indirect` dedupe, regional worst-case coverage `reg_mapped/(reg_mapped+glob_unmapped)`, `target_4w/4.0`, global break `""`, adductors exposure-only (`no_body_map_shape: true`), `R1->R2->R4->R5->R6` primary rule selection, and `R3` independent `BREAK_CONTEXT_ACTIVE`/`UNLOGGED_GAP_OBSERVED` reason annotations. D-F06 remains conditional (`eligible=false`, `active=false`).
- **IT-08 (`engine/m2_recovery/`):** Pure Dart `m2_contracts.dart`, `m2_engine.dart`. Supports `checkin_descriptive_summary` (native 1-5 polarity metadata, no readiness score, strict `occurred_at <= as_of_utc` / `as_of_local_date > local_date` causality without `created_at` substitution) and disabled stub `b1_b2_recovery_baselines` (`S0` abstain, `S1`/`S2` inactive, `S3` disabled, `eligible=false`, `licence_ok=false`, `active=false`).
- **Repository/providers:** Minimally extended `intelligence_repository.dart` and `intelligence_providers.dart` with `evaluateM3`/`evaluateM2` and lazy Riverpod providers (no UI or legacy readiness changes).
- **Parity handlers:** `test/intelligence/support/m2_m3_parity_handlers.dart` registers all 28 M3 (15) and M2 (13) cases. Combined registered coverage across all 4 models: **88/88** (M1: 41, M2: 13, M3: 15, M4: 19).
- **Carried-forward dependencies:** Local persistence/sync verification for IT-09 fields, `OD10` off-machine backup verification, additive backend migration execution, `ServerCapabilities` activation post-migration, `D-F06`/`DM1-12`/`D-E14`/`M3-012`/`M4-032`/`M4-033`/`M2-PMD-003` gates, and `ShaktiKram_ML_Master_Tracker.xlsx` update (binary `.xlsx` outside sandboxed write scope).

## 12. Batch 5 implementation status (2026-12-24, runtime-unverified)

Implementation completed (compilation, analyzer, Flutter tests, shadow comparison, parity execution, and live migrations remain deferred; official milestones stay 20/24; all production output-family switches remain **inactive by default**):
- **IT-10 (`insights/`, `presentation/`, `data/`):**
  - `insights/intelligence_feature_flags.dart`: Independent switches (`shadowModeEnabled`, `m1StrengthAnalytics`, `m2DescriptiveWellness`, `m3ExposureAnalytics`, `m3Recommendations`, `m4BodyMetrics`, `m4RfmEstimates`), all defaulting to `false`. Hard-blocks `f14_plateau_and_o3_hgbt` and `b1_b2_recovery_baselines`; never overrides engine `DeploymentFlags`.
  - `insights/intelligence_composer.dart`: Pure Dart closed-template composer enforcing priority `injuryRestriction -> dataSufficiency -> scientificRestriction -> observation`, stable-key deduplication (suppresses grouped alias `f07_volume_f08_intensity_f09_freq` when explicit `f07`/`f08`/`f09` exist), failure isolation, safe unknown-disclosure fallback (`"Details unavailable."`), M2 descriptive-only guard, and M3 `recommendationEligible` gate.
  - `data/intelligence_composer_providers.dart`: Lazy screen-scoped Riverpod orchestration watching `dataRevisionProvider`; zero engines execute when both active switch and shadow mode are off.
  - `presentation/intelligence_widgets.dart`: Design-preserving `DataSufficiencyBadge`, `showObservationDisclosuresDialog`, `IntelligenceObservationsCard` (silent shadow hook when inactive), and `DescriptiveWellnessCard` (native 1–5 polarity, zero readiness score). Uses `formulaId` string to keep `presentation/` strictly free of `engine/mN_*` imports.
- **IT-11 (Screen integration — all switches default off, existing approved UI preserved):**
  - **Home** (`home_screen.dart`), **Progress Overview/Strength/Body/Muscles/Goals** (`progress_*.dart`), **Training** (`training_exercise_screens.dart`), **Lifestyle** (`lifestyle_screen.dart` swaps legacy `_ReadinessCard` for `DescriptiveWellnessCard` when `m2DescriptiveWellness == true`; legacy `_ReadinessCard` stays default while inactive), and **Reports** (`reports_screen.dart` adds local offline summary separately from server-calculated Excel/PDF exports — server report endpoints stay untouched).
- **Integration tests:** `test/intelligence/insights/intelligence_composer_test.dart` covers default-off flags, gate enforcement, priority ordering, deduplication/alias suppression, failure isolation, disclosure fallback, and shadow-mode isolation.
- **Legacy paths retained for future IT-13 retirement (not deleted):** `features/progress/data/progress_math.dart`, `features/lifestyle/data/lifestyle_readiness.dart`, `core/insights/*`, server briefing/readiness endpoints, legacy Navy estimator, and server-side report summaries.
- **Carried-forward dependencies:** IT-09 persistence/sync checks, `OD10` off-machine backup, backend additive migration execution, `ServerCapabilities` activation, `D-F06`/`DM1-12`/`D-E14`/`M3-012`/`M4-032`/`M4-033`/`M2-PMD-003`, server-side PDF/Excel local-Intelligence attachment boundary, compilation/analyzer/tests/88-case parity execution, and binary `ShaktiKram_ML_Master_Tracker.xlsx` update.

## 13. Batch 6 / IT-12 verification record (2026-12-24)

Commands executed inside `F:\Projects\ShaktiKram\application` (`BypassSandbox: true`, existing SDK, `--no-pub`):
- **V1/V6 `flutter analyze --no-pub`:** **0 errors, 0 warnings, 8 pre-existing `info` lints** (`analytic_enums.dart`, `numeric.dart`, `math_and_dates_test.dart`, `parity.dart`). Fixed 1 unused import (`m2_m3_parity_handlers.dart`) and 2 `prefer_null_aware_operators` lints (`intelligence_input_adapter.dart`, `m1_session_analytics.dart`).
- **V2/V3/V6 `flutter test --no-pub test/intelligence`:** **87/87 passed** (after fixing the 3 bugs below). **Scientific parity: 88/88 passed** (M1: 41/41, M2: 13/13, M3: 15/15, M4: 19/19; 0 failed, 0 pending, 0 unexecuted).
  - **Engine bug fixed:** `m1_session_analytics.dart` called `exposuresInDays` *after* `priorBestByDate.add(...)`, inflating `f09_exposures_7d`/`28d` by +1 (caught by M1 parity tests; moved computation before append).
  - **Test bugs fixed:** `engine_purity_test.dart` relative URI resolution (`file.absolute.parent.uri.resolve(uri)` + lowercase path compare), `intelligence_composer_test.dart` expected `modelId`-sorted order, `parity_runner_test.dart` `slope_pct_per_month` field name for `abs(1e-4)` test.
  - **Genuine IT-02 v1.1 asset finding (assets untouched):** `IntelligenceConfig.crossReferenceProblems()` reports 13 registry `gate_ids` lacking exact matching `gate_id` entries in `restriction_config_v1.0.json` (`M1-014`, `M1-002`, `D-E14`, `D-F09_FUTURE_REDESIGN`, `D-F06_SEMANTIC_AUDIT`, `OD-08_HEIGHT_CONFIRMED_174CM`, `M4-032`, `M4-033`, `D-F08_REAL_SEX_WAIST`); pinned explicitly in `artifact_checksum_test.dart`.
- **V4 Progress controlled provider routing:** Added inactive-by-default routing in `progress_overview.dart` (`m1/f11_theil_sen_trend`), `progress_strength.dart` (`m1/f02_session_best_e1rm_kg`), `progress_body.dart` (`m4/bmi_whtr_weight_trends` & separate `m4/rfm_recal_bf_fm_ffm`), and `progress_muscles.dart` (explicit legacy blended-map notice; M01/M02 never blended into legacy `groupSets`).
- **V4.5 Reports boundary assessment:** `ReportingGateway.downloadReport` is currently read-only `GET /api/v1/reports/export` (query params only). Recommended path (not implemented here): additive `POST /api/v1/reports/export` accepting a temporary validated client `AnalyticResult` snapshot with disclosures and method IDs (zero DB persistence, zero Python/PostgreSQL engine duplication).
- **V5 IT-09 persistence & sync:** `SqfliteLocalStore` stores records as generic JSON, so `profile_versions.preferences.sex` and standalone `waist` persist locally without a schema bump (Skills V7 untouched). `exercises.type_confirmed_at` and `daily_checkins.{occurred_at, tz_offset_minutes}` are intentionally stripped by `ServerCapabilities.legacy` before persistence/sync so unmigrated servers do not reject ops; they will not persist across restarts until the additive migration runs and capability flags are enabled.
- **App regression tests (`8` existing files):** **150 passed, 13 failed** (pre-existing/non-Intelligence UI/scroll/store test failures in `home_screen_test`, `lifestyle_screen_test`, `progress_screen_test`, `reports_screen_test`, `training_screens_test`, `memory_store_contract_test`, `sync_engine_test` — not yet triaged individually; `REGR_EXIT=1`).
- **Production defaults:** All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` remains default; no migrations, production activation, or IT-13 retirement performed. Official milestones stay **20/24 (83.3%)**.

## 14. Batch 6.1 / IT-12 targeted corrective continuation (2026-12-24)

- **C1 Regression triage (all 13 Batch 6 failures accounted for — 0 caused by Intelligence):**
  - 9 outdated UI/test expectations: `home_screen_test` (2: pre-redesign `"Sleep quality"`, `"Offline"`), `reports_screen_test` (3: duplicate `"30 Days"`, missing button in `_tap`, `"never made"` wording), `progress_screen_test` (2: `Dialog` after `measure-body-fat` tap, `"78.0 kg"` descendant), `lifestyle_screen_test` (2: `_tapVisible` Steps, supplement `List.single`), `training_screens_test` (1: `"Activate one to plan your week."` — 10 total UI/test expectations).
  - 3 pre-existing app/store issues (untouched outside Batch 6.1 scope): `memory_store_contract_test` (`pendingOps` returned 3 ops instead of 1), `sync_engine_test` (`MemoryLocalStore.resubmitIssue` threw `Bad state`), `training_screens_test` (`workout_session_screen.dart:260` `ref` used after dispose).
- **C2 & C3 Gate-ID reconciliation & fail-closed enforcement (`engine/config/gate_resolution.dart`):**
  - Added explicit compatibility map (frozen IT-02 v1.1 assets untouched): `M1-014`/`M1-002` → `M1-014/M1-002`; `D-E14` → **both** `D-E14_PMDATA` & `D-E14_SOCCERMON`; `D-F09_FUTURE_REDESIGN` → `D-F09_REDESIGN`; `D-F06_SEMANTIC_AUDIT` (×5) → `D-F06_AUDIT`; `M4-032`/`M4-033` → `M4-032/M4-033`; `D-F08_REAL_SEX_WAIST` → `D-F08_REAL_INPUTS`. `OD-08_HEIGHT_CONFIRMED_174CM` recorded as owner-decision reference (no blocking gate row).
  - Wired `resolveOutputGates` into `IntelligenceComposer.compose` and `intelligence_composer_providers.dart` — unknown/malformed/inactive gates fail closed (`canActivate=false`, `recommendationEligible=false`, `scientificRestriction` priority) without blocking unrelated valid outputs. Raw frozen assets still carry 13 naming mismatches until an authorized IT-02 v1.2 amendment.
- **C4 IT-09 local persistence vs wire filtering:**
  - `SyncEngine` now accepts `capabilities = ServerCapabilities.legacy` and strips `exercises.type_confirmed_at` and `daily_checkins.{occurred_at, tz_offset_minutes}` **only on the outbound wire copy** without mutating local records.
  - `SqfliteLocalStore.applyPulled` preserves local-only IT-09 keys across clean pulls when the server row omits them (server values win once migrated).
  - `training_management_service.dart` and `lifestyle_service.dart` now persist valid `type_confirmed_at` and paired `occurred_at`/`tz_offset_minutes` locally in generic `records.data` JSON (zero schema bump; Skills V7 untouched).
- **C5 Real-data & offline execution (`test/intelligence/real_data_execution_test.dart`):**
  - Executed real de-identified CSVs offline through `IntelligenceInputAdapter` + `M2`/`M3`/`M4` engines: 151/151 legacy exercises → `ExerciseKind.unknown`; causal profile `172 cm` (`2026-11-17`) → `174 cm` (`2026-12-09`); BMI = `24.6755` on `73 kg / 172 cm` while WHtR & RFM abstain cleanly (missing waist/sex); sparse check-ins descriptive-only with baselines disabled; 225 real sets loaded; M3 stays `eligible=false`, `active=false`.
- **C6 Newly executed checks:** `flutter analyze --no-pub` on 10 modified/new files → **0 errors, 0 warnings**; `flutter test --no-pub` on `gate_resolution_test`, `it09_persistence_test`, `real_data_execution_test`, `intelligence_composer_test`, `artifact_checksum_test`, `engine_purity_test` → **all passed** (`gate_resolution`, `it09_persistence`, `real_data_execution`: **4/4 passed**). Reused Batch 6 passing evidence: **88/88 scientific parity** and unchanged common/model tests (`M1`–`M4` untouched).
- **Production defaults:** All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` remains default; reporting `POST /api/v1/reports/export` remains unimplemented; no migrations or IT-13 retirement performed. Official milestones stay **20/24 (83.3%)**.

## 15. Batch 6.2 / IT-12 final bounded corrective continuation (2026-12-24)

- **R1 — All 10 UI test failures resolved (no approved UI redesigned):**
  - `home_screen_test.dart` (2): resized test viewport (`800×1400`), `ensureVisible` on `readiness-dial` (floating bottom nav overlapped y=573), scrolled to `insight-status` before asserting `Offline`.
  - `reports_screen_test.dart` (3): scoped period pill checks to `PillTabs` (added missing `controls.dart` import) plus separate readiness-badge check; overrode `syncNow` as no-op in `_FixedSync` so `Sync now` keeps `SyncPhase.attention` to exercise `Sync issues`; moved `never made automatically` check after opening `Data & sync` (where `BackupBanner` lives in `settings_pages.dart:438`).
  - `progress_screen_test.dart` (2): resized test viewport (`800×1400`) so `measure-body-fat` clears bottom nav; checked `Text.data == '78.0 kg'` directly on `Key('body-weight-value')` (key sits on the `Text` itself).
  - `lifestyle_screen_test.dart` (2): resized test viewport (`800×1400`), added `ensureVisible` in `_pill` (`tab-Activity` sat at x=809), and used `_tapVisible` for `supplement-save`.
  - `training_screens_test.dart` (1): updated `'Activate one to plan your week.'` → `'Activate one to plan your weeks.'` to match `schedule_header.dart:204`.
- **R2 — All 3 store/sync/lifecycle defects resolved (plus 1 real retry data-loss bug caught & fixed):**
  - `store_logic.dart` (`splitPendingOps`): deferred `delete` operations behind any earlier pending operation for the same record so set deletes wait for their create and `stuckDeletes` properly holds replacement same-number sets (`pendingOps` → `['op-1']`, then `['op-2', 'op-3']`).
  - `sync_engine_test.dart:497`: switched simulated server refusal from `validation_failed` (non-retryable unedited under `resubmitProblem`) to `internal_error`. That exposed a **real stale-payload overwrite bug** in `MemoryLocalStore._replace`, `SqfliteLocalStore._replaceIn`, and `SyncEngine._complete`: retrying an earlier refused create without user edits overwrote newer pending local edits (`79.0` → `78.0`). Fixed in all three locations without weakening `resubmitProblem`.
  - `workout_session_screen.dart`: cached `late final LiveWorkoutService _liveService = ref.read(liveWorkoutServiceProvider)` in `initState()` so `_persistDraftNow()` in `dispose()` never calls `ref.read(...)` after disposal (no exception swallowing).
- **R3 — Isolated disk-backed SQLite restart verification (BLOCKED on host):**
  - `sqflite_common_ffi` is **not** declared in `application/pubspec.yaml` (`dev_dependencies`); left untouched per scope. Disk-backed SQLite restart across `profile_versions.preferences.sex`, standalone `waist`, `exercises.type_confirmed_at`, and `daily_checkins.{occurred_at, tz_offset_minutes}` must be run on an Android device/emulator or after authorizing `sqflite_common_ffi`. Memory-store tests are **not** claimed as SQLite restart evidence.
- **R4 — Pending-field acknowledgement, pull preservation & future capability sync:**
  - Added shared `mergePulledLocalOnlyFields` in `store_logic.dart` called by both `SqfliteLocalStore.applyPulled` and `MemoryLocalStore.applyPulled`: preserves local-only IT-09 fields only when server row is not deleted and omits the key; **explicit server `null` and deletions always win**.
  - Added `LocalStore.serverCopy` (1-row lookup in `SqfliteLocalStore` & `MemoryLocalStore`), `ServerCapabilities.hasAnyAdditiveSupport` / `unsentAdditivePatch`, and `SyncEngine._queueUnsentAdditiveFields` (no-op under `ServerCapabilities.legacy` — zero retry loops; when future flags enable, queues minimal patches once for clean rows whose `server_data` still omits those keys and converges cleanly after pull).
  - Verified full R4 lifecycle in `test/intelligence/it09_persistence_test.dart`.
- **R5 — Fail-closed gate enforcement on ALL direct presentation paths:**
  - Added `evaluateDirectOutputGate` and `intelligenceDirectOutputAllowedProvider` in `intelligence_composer_providers.dart` enforcing registry existence, `implemented && eligible && licenceOk`, and `resolveOutputGates` (`engOk && personalActive`, zero unresolved IDs).
  - Routed `progress_overview.dart` (`m1/f11_theil_sen_trend`), `progress_strength.dart` (`m1/f02_session_best_e1rm_kg`), `progress_body.dart` (`m4/bmi_whtr_weight_trends`, `m4/rfm_recal_bf_fm_ffm`), `progress_muscles.dart` (`m3/m01_direct_m02_indirect_exposure`), and `lifestyle_screen.dart` (`m2/checkin_descriptive_summary`) through it — no direct widget bypasses `gate_resolution.dart`. Verified in `gate_resolution_test.dart` (including frozen `m2/checkin_descriptive_summary` staying `false` because IT-02 v1.1 sets `implemented: false`).
- **R6 — Verification evidence (exact, non-overlapping):**
  - `task-553` (`BypassSandbox: true`): 7 compiled regression files **147 passed, 1 failed** (`sync_engine_test`), plus `reports_screen_test.dart` load error (`PillTabs` import); `test/intelligence` **92 passed, 1 failed** (`gate_resolution_test` frozen `implemented: false` expectation), including **88/88 scientific parity cases** passing (separate counting unit).
  - `task-572` targeted rerun (`reports_screen_test`, `sync_engine_test`, `memory_store_contract_test`, `gate_resolution_test`, `it09_persistence_test`): **93/93 passed (`TEST_EXIT=0`)**.
  - App-wide `flutter analyze --no-pub` (`task-572`): **0 errors, 0 warnings, 8 pre-existing `info` lints** (`ANALYZE_EXIT=1` solely from `info` hints).
- **Remaining owner verification checklist (IT-12 still open):**
  1. Disk-backed SQLite restart on Android device/emulator (or authorize `sqflite_common_ffi` in `dev_dependencies`) for all 5 IT-09 fields.
  2. Physical-device smoke test: workout pause/exit/reopen draft save, Progress Body `Log waist (cm)` & Navy dialog, Profile optional `sex`, Lifestyle check-in paired timestamps, Reports exports.
  3. Off-machine backup verification (`OD-10`) before any Supabase additive migration execution.
  4. Apply additive migration, then verify server round-trip before flipping `ServerCapabilities`.
  5. Owner/scientific resolution of open IT-02 v1.1 gates, `D-F06` semantic muscle review, and optional IT-02 v1.2 naming amendment.
  6. Manual update of binary `F:\Projects\ShaktiKram_ML\ShaktiKram_ML_Master_Tracker.xlsx`.
- **Production defaults:** All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` remains default; `databaseVersion = 6` (Skills V7 untouched); reporting `POST /api/v1/reports/export` unimplemented; no migrations, commits, pushes, or IT-13 retirement performed. Official milestones stay **20/24 (83.3%)**.

## 16. Batch 6.3 / IT-12 final software verification continuation (2026-12-24)

- **V1 — SQLite test dependency (`dev_dependencies` only):** Added `sqflite_common_ffi: ^2.3.4` to `application/pubspec.yaml`. `flutter pub get` (`PUB_EXIT=0`) added only 2 packages: **`sqflite_common_ffi 2.3.6`** and **`sqlite3 2.9.4`**. Zero unrelated upgrades, `databaseVersion = 6` unchanged, Skills V7 untouched.
- **V2 — Disk-backed SQLite restart (`test/intelligence/sqlite_it09_restart_test.dart`):** Executed against an isolated temp DB file (`SqfliteLocalStore.open(path: tempPath)` → close → reopen → read, temp dir deleted in teardown). All 5 IT-09 fields persisted intact across restart with pending count `7` preserved:
  - `profile_versions.preferences.sex` (`'M'`, unrelated `theme`/`units` preserved; separate version without `sex` stays omitted without imputation).
  - Standalone `waist` (`82.5 cm`, `local_date: '2026-12-24'`).
  - `exercises.type_confirmed_at` (confirmed timestamp preserved; historical row stays `null`).
  - `daily_checkins.occurred_at` & `tz_offset_minutes` (paired `2026-12-24T04:00:00.000Z` / `330` preserved; historical row stays `null`/`null` without substituting `created_at`).
- **V3 — SQLite synchronization lifecycle (`test/intelligence/sqlite_it09_restart_test.dart` + `test/sqflite_store_contract_test.dart`):** Verified end-to-end against fake gateway (no live Supabase):
  1. Save IT-09 records → `ServerCapabilities.legacy` strips unsupported keys on wire, acks supported payload (`pendingCount == 0`), keeps local-only fields.
  2. Clean pull omitting unsupported keys preserves local-only values; legacy re-sync emits zero ops (no endless retries).
  3. Close & reopen SQLite DB → local-only values intact, `serverCopy` still omits them.
  4. Simulated future capability flags transmit minimal patches once, ack & reconcile, then re-sync emits zero ops (converged).
  5. High-risk checks passed on disk: explicit server `null` wins over local value; server `deleted_at` wins (does not preserve local-only fields); retry of older refused create via `resubmitIssue` preserves newer pending edit (`79.0`, not reverted to `78.0`).
  6. Shared `runStoreContract('sqlite disk', ...)` passed **40/40** (including pending-op ordering, set-delete deferral, conflict/refusal recovery, `serverCopy`, live workout state).
- **V4 — Final consolidated verification pass (`task-605`, `BypassSandbox: true`, `--no-pub`):**
  - **A. 8-file application regression group:** **163/163 passed** (`REGR_EXIT=0`).
  - **B. Complete `test/intelligence` suite:** **95/95 Flutter tests passed** (`INTEL_EXIT=0`), including **88/88 scientific parity cases** (M1: 41/41, M2: 13/13, M3: 15/15, M4: 19/19 — separate counting unit), **44/44** IT-02 manifest integrity, gate/direct-chart enforcement, R4/IT-09, real-data execution, and disk-backed SQLite IT-09 tests.
  - **C. `test/sqflite_store_contract_test.dart`:** **40/40 passed** (`SQLITE_CONTRACT_EXIT=0`).
  - **D. App-wide `flutter analyze --no-pub`:** **0 errors, 0 warnings, 8 pre-existing `info` lints** (`ANALYZE_EXIT=1` solely from `info` hints).
- **Remaining non-software prerequisites (IT-12 still open):** Physical-device smoke test, `OD-10` off-machine backup, additive Supabase migration & live round-trip before enabling `ServerCapabilities`, open IT-02 v1.1 gates / `D-F06` semantic review, and manual update of binary `ShaktiKram_ML_Master_Tracker.xlsx`.
- **Production defaults:** All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` remains default; `databaseVersion = 6`; frozen IT-02 v1.1 assets, reporting `POST /api/v1/reports/export`, live DB, IT-13 retirement, and git commits/pushes remain untouched. Official milestones stay **20/24 (83.3%)**.

## 17. Batch 7 — Intelligence reporting integration (2026-12-24)

- **Snapshot contract (`skx_intel_report_snapshot_v1.0`):** Implemented in `backend/fastapi/app/reports/intelligence.py` and `application/lib/features/reports/data/intelligence_report_snapshot.dart`. Strictly validated (`extra="forbid"`, max `256 KiB`, max `128` results, finite scalars / flat value maps only, tz-aware timestamps, `as_of_utc` inside `[period_start, period_end]` and `<= calculated_at_utc`, duplicate `(model_id, output_id, subject)` rejection, availability/value consistency, authoritative required disclosures).
- **Scientific trust boundary & fail-closed enforcement:** Server loads frozen IT-02 v1.1 JSON files read-only (`method_registry_v1.0.json`, `restriction_config_v1.0.json`, `disclosures_v1.0.json`; overridable via `SKX_INTELLIGENCE_ASSETS_DIR`) using the same canonical gate-ID alias map as `gate_resolution.dart`. Client `eligibility`, `licence_ok`, `active`, or `recommendation_eligible` claims never bypass authoritative restrictions; unknown, restricted, unimplemented (including frozen M2 `implemented: false`), or gate-blocked value exports return HTTP `422`. Labels snapshots `client_local_snapshot` (not independently server-verified).
- **Additive endpoint (`backend/fastapi/app/api/routes/reports.py`):** Added `POST /api/v1/reports/export` sharing internal `_render_export` with unchanged `GET /api/v1/reports/export`. Same `require_owner` auth (`401`/`403`), zero DB writes, zero derived tables, zero snapshot logging, `413` over `256 KiB`, safe JSON `422` errors.
- **PDF & Excel renderers:**
  - `pdf.py`: Optional `intelligence` argument appends compact *"Intelligence analytics (client snapshot)"* section with provenance/freshness, pending changes, values/units/status/window/sufficiency, and deduplicated authoritative disclosures.
  - `excel.py`: Optional `intelligence` argument appends **`Intelligence`** worksheet (frozen header, autofilter, numeric cells preserved, `None` left blank, formula-injection sanitization on untrusted text starting with `=`, `+`, `-`, `@`, `\t`, `\r`).
- **Flutter routing & UI:** Extended `ReportingGateway.downloadReport` and `ExportService.exportReport` with optional `intelligenceSnapshot`: `null` uses existing `GET`; non-null uses `POST` (explicit `serviceUnavailable` on `404`/`405`, never silently falls back). Added compact opt-in toggle in `reports_screen.dart` `_ExportCard` visible **only** when a family flag is on (zero visual change under production defaults).
- **Verification evidence (newly executed, no Docker / live DB):**
  - `pytest tests/test_intelligence_reporting.py`: **5/5 passed (`PYTEST_EXIT=0`)**.
  - Generated & verified artifacts (`pypdf` + `openpyxl`): `batch7_sample_intelligence_report.pdf` (`6,325` B) and `batch7_sample_intelligence_report.xlsx` (`17,123` B) under conversation `scratch/batch7_artifacts/`.
  - `flutter test --no-pub test/intelligence/report_snapshot_test.dart test/reports_screen_test.dart`: **19/19 passed (`FLUTTER_TEST_EXIT=0`)**.
  - `task-678` reused passing results: `reporting_gateway_test.dart` + `gate_resolution_test.dart` (**32 passed**).
  - Targeted `flutter analyze --no-pub` (7 files): **No issues found (`ANALYZE_EXIT=0`)**.
  - Reused Batch 6.3 baseline (unaffected): 163/163 regression, 95/95 `test/intelligence`, 40/40 SQLite contract, 88/88 scientific parity, 5/5 SQLite restart fields.
- **Remaining live checks (Docker stopped):** End-to-end `POST /api/v1/reports/export` against live local Supabase/FastAPI stack (owner runs when Docker is up), physical-device test, `OD-10` off-machine backup, additive migrations, open IT-02 v1.1 gates / `D-F06` review, and manual `.xlsx` tracker update.
- **Production defaults:** All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` remains default; `databaseVersion = 6`; frozen IT-02 v1.1 assets untouched; no migrations, commits, pushes, or IT-13 retirement performed. Official milestones stay **20/24 (83.3%)**.

## 18. Batch 8 — Scientific deployment preparation & registry reconciliation (2026-12-24)

### G1 — 19-output registry reconciliation (frozen IT-02 v1.1 vs actual Dart implementation)
In frozen IT-02 v1.1 (`method_registry_v1.0.json`), **all 19/19 outputs** still carry `implemented: false`. Actual implementation status: **17/19 implemented & parity-verified (88/88)**; **2/19 disabled/stub-only (`f14_plateau_and_o3_hgbt`, `b1_b2_recovery_baselines`)**. Production `active` remains **`false`** for all 19/19.

| # | Model/Output | Method | v1.1 `impl/e/lic/act` | Actual `impl` | Gates (v1.1 → v1.2 canonical) | Status |
|---|---|---|---|---|---|---|
| 1 | `m1/f01_e1rm_kg` | `explicit_e1rm_formula v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 2 | `m1/f02_session_best_e1rm_kg` | `session_max_e1rm v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 3 | `m1/f03_f05_f06_f10_personal_records` | `causal_pr_and_rolling_best v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 4 | `m1/f04_rel_strength` | `strength_to_body_mass v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 5 | `m1/f07_session_volume_load_kg` | `sum_working_weight_x_reps v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 6 | `m1/f08_relative_intensity` | `weight_over_prior_best v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 7 | `m1/f09_exposure_frequency` | `session_exposure_counts v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 8 | `m1/f07_volume_f08_intensity_f09_freq` (alias of 5–7) | `deterministic_session_aggregates v1.0.0` | `F/T/T/F` | `T` (alias) | `D-F07_TYPE_CONFIRM` | Conditional (alias) |
| 9 | `m1/f11_theil_sen_trend` | `theil_sen_pct_per_month v1.0.0` | `F/T/T/F` | `T` (41/41) | `D-F07_TYPE_CONFIRM` | Conditional (data) |
| 10 | `m1/f14_plateau_and_o3_hgbt` | `disabled_and_research_only v1.0.0` | `F/F/F/F` | `F` (stub) | `DM1-12`, `M1-014/M1-002` | Blocked (research) |
| 11 | `m2/checkin_descriptive_summary` | `native_1_5_log_summary v1.0.0` | `F/T/T/F` | `T` (13/13) | `[]` | **Candidate #1 (after v1.2 intake)** |
| 12 | `m2/b1_b2_recovery_baselines` | `s0_abstain_stub v1.0.0` | `F/F/F/F` | `F` (stub) | `D-E14_PMDATA`, `D-E14_SOCCERMON`, `M2-PMD-003`, `D-F09_REDESIGN` | Blocked (licence/redesign) |
| 13 | `m3/m01_direct_m02_indirect_exposure` | `separate_role_working_set_counts v0.1.0` | `F/F/T/F` | `T` (15/15) | `D-F06_AUDIT`, `M3-012` | Conditional (semantic/lic) |
| 14 | `m3/m05_m06_frequency_diversity` | `weekly_frequency_and_diversity v0.1.0` | `F/F/T/F` | `T` (15/15) | `D-F06_AUDIT`, `M3-012` | Conditional (semantic/lic) |
| 15 | `m3/m07_m08_delta_consistency` | `volume_delta_and_consistency v0.1.0` | `F/F/T/F` | `T` (15/15) | `D-F06_AUDIT`, `M3-012` | Conditional (semantic/lic) |
| 16 | `m3/m13_m14_context_sufficiency` | `interruption_and_sufficiency_gates v0.1.0` | `F/F/T/F` | `T` (15/15) | `D-F06_AUDIT`, `M3-012` | Conditional (semantic/lic) |
| 17 | `m3/r1_r6_muscle_rules` | `precedence_rules_engine v0.1.0` | `F/F/T/F` | `T` (15/15) | `D-F06_AUDIT`, `M3-012`, `M3-013` | Blocked (`M3-013` / `D-F06`) |
| 18 | `m4/bmi_whtr_weight_trends` | `deterministic_anthropometrics v0.1.0` | `F/T/T/F` | `T` (19/19) | `[]` (`owner_decision_refs: [OD-08_HEIGHT_CONFIRMED_174CM]`) | **Candidate #2 (after v1.2 intake)** |
| 19 | `m4/rfm_recal_bf_fm_ffm` | `RFM_recal v1.0.0` | `F/T/T/F` | `T` (19/19) | `M4-032/M4-033`, `D-F08_REAL_INPUTS` | Conditional (disclosure/data) |

### G2 — 13-gate register reconciliation
All 13 gates in `restriction_config_v1.0.json` keep `personal_active: false` (0 satisfied for activation; 0 unknown after alias resolution; 13 raw v1.1 naming mismatches reconciled to 0 in candidate v1.2):
- **BLOCKED/BLOCKED_COMMERCIAL (3):** `D-E14_PMDATA` (CC BY-NC 4.0 legal review), `M3-013` (Pelland source absent), plus `DM1-12` (`OPEN`, legal review, research `.joblib` excluded).
- **OPEN (8):** `M1-014/M1-002` (Jukic exclusion), `D-E14_SOCCERMON` (confirm CC BY 4.0), `M2-PMD-003` (zero-value semantics), `D-F09_REDESIGN` (questionnaire redesign), `M3-012` (MIT notice if external catalogue used), `D-F08_REAL_INPUTS` (real sex & waist absent), `D-F07_TYPE_CONFIRM` (151/151 legacy exercises unconfirmed), `OD-10_BACKUP` (off-machine backup unverified).
- **CONDITIONAL (2):** `D-F06_AUDIT` (semantic anomalies below), `M4-032/M4-033` (locked US DXA & `FFM ≠ muscle` disclosures required).

### G3 — D-F06 semantic muscle-mapping review (`CONDITIONAL` — NOT closed)
Reviewed actual `real_exercises.csv` + `real_exercise_muscles.csv` (151 exercises, 437 links: 154 primary, 283 secondary, 0 indirect):
- **`Machine Hamstring curl` (`custom=1`):** **Correction proposed** — `equipment_key=leg_extension_machine` (should be `leg_curl_machine`) and lists `lower_abs: secondary` (vs seeded leg curls listing `hamstrings` only).
- **`Dumbbell lateral raise` (`custom=1`):** **Correction proposed** — missing `category`; mapping (`side_delts: primary`, `front_delts: secondary`) accepted.
- **`Dumbell shrugs` (`custom=1`):** **Correction proposed** — missing `equipment_key`, typo (`Dumbell`), 2 primaries (`upper_traps`, `middle_traps`).
- **`Barbell bent over rows` (`custom=1`):** **Ambiguous** — only other multi-primary exercise (3 primaries: `middle_traps`, `lats`, `rhomboids`; plausible biomechanically).
- **`Cable pullover`, `Forearm dumbell curl`, `Reverse Forearm curl` (`custom=1`):** Mappings **accepted** (typo noted on `dumbell`).
- **`abductors` (`2` links: `Banded lateral walk`, `Cable hip abduction`):** **Conditional** — role mapping (`abductors: primary`, `glutes: secondary`) sound, but Dart body map groups `abductors` under `glutes` while `shared/vocabulary/muscles.json` groups it under `legs`.
- **`adductors` (`11` links):** **Accepted per `OD-06`** (`exposure_only`, no body-map shape).
- **Seeded non-custom spot checks:** Hip thrust, glute bridge, RDLs, deadlifts, squats, bench variants, OHP all biomechanically sound. Production catalogue **not mutated**.

### G4 & G5 — Licensing, inputs & disclosures
- **Licensing:** `PMData` (`CC BY-NC 4.0`) commercial-blocked; `SoccerMon` (`CC BY 4.0`) confirmation pending; `REST`/`WEEE` remain descriptive/research-only; `DM1-12` excludes research `.joblib`; `M3-012` MIT notice required if external catalogue used; `NHANES` PD + locked US-adult DXA disclosures (no Indian/South Asian correction claim).
- **Inputs & disclosures:** All 12 disclosures in `disclosures_v1.0.json` match across Dart composer, FastAPI validator, PDF, and Excel; owner decisions (`174 cm`, optional `sex`, standalone `waist`, explicit `type_confirmed_at`, paired check-in timestamps, `adductors` exposure-only, no readiness score) preserved.

### G6 — Controlled IT-02 v1.2 candidate amendment (`CANDIDATE_NOT_ACTIVATED`)
Generated additively under **`docs/intelligence/it02_v1.2_candidate/`** (9 files + `candidate_manifest.json`, SHA-256 `a548198c87ade0dfe4a37a5ae8184120df23a48ea748eb06628386c810a00d12`; see `AMENDMENT_CHANGELOG.md` for all 26 field-level before/after rows). Frozen IT-02 v1.1 under `application/assets/intelligence/` verified **byte-for-byte untouched** (`disclosures_v1.0.json` & `rfm_recal_inference_params_v1.0.json` copied identically). Zero scientific formula/coefficient/threshold/eligibility/licensing/activation changes.

### G7 — Feature-family activation readiness matrix (all production flags currently `false`)

| Feature Flag | Eligible (after v1.2 intake) | Excluded / Blocked | Order | Prerequisite |
|---|---|---|---|---|
| `shadowModeEnabled` | Internal shadow only | No UI replacement | **0** | Owner auth + device check |
| `m2DescriptiveWellness` | `checkin_descriptive_summary` | `b1_b2_recovery_baselines` | **1** | v1.2 intake + owner auth |
| `m4BodyMetrics` | `bmi_whtr_weight_trends` | RFM (separate flag) | **2** | v1.2 intake + waist log for WHtR |
| `m1StrengthAnalytics` | `f01`–`f11` (after type confirm) | `f14_plateau_and_o3_hgbt` | **3** | Explicit `type_confirmed_at` (`D-F07`) |
| `m4RfmEstimates` | `rfm_recal_bf_fm_ffm` | Learned BF% / Navy mix | **4** | `sex` + `waist_cm` (`D-F08`) + `M4-032/033` UI |
| `m3ExposureAnalytics` | `m01/02`, `m05–08`, `m13/14` | `M03`, `M04/12`, `M16` | **5** | `D-F06` fixes + `M3-012` notice |
| `m3Recommendations` | None yet | `r1_r6` rec-eligible | **Blocked** | `D-F06` + `M3-013` (Pelland) |

### G8 — Targeted verification & Batch 7 deployment source check
- **Python (`verify_v1_2_python.py`):** Candidate manifest + frozen v1.1 checksums matched; 19/19 outputs, 13/13 gates, 0 unresolved; exact alias map & `owner_decision_refs` parity with `backend/fastapi/app/reports/intelligence.py`; eligible = `['m2/checkin_descriptive_summary', 'm4/bmi_whtr_weight_trends']`.
- **Dart (`flutter test --no-pub`, `DART_TEST_EXIT=0`):** `it02_v1_2_candidate_test.dart`, `gate_resolution_test.dart`, `artifact_checksum_test.dart` → **10/10 passed** (candidate `crossReferenceProblems() == []`, v1.1 sidecars + 44/44 manifest entries untouched, unknown gates fail closed).
- **Batch 7 deploy source check (no Docker):** `SKX_INTELLIGENCE_ASSETS_DIR` defaults cleanly to `application/assets/intelligence/`; Dart & Python gate alias maps match 1:1; `as_of_utc` clamped to `[period_start, period_end]` UTC; pending-change & freshness disclosures present. (Live container path check deferred until Docker starts — set `SKX_INTELLIGENCE_ASSETS_DIR` in containerized FastAPI if repo layout differs.)
- **Production defaults:** All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` remains default; `databaseVersion = 6`; frozen IT-02 v1.1 untouched; v1.2 candidate NOT integrated into production; no catalogue mutations, migrations, commits, pushes, or IT-13 retirement. Official milestones stay **20/24 (83.3%)**.

## 19. Batch 8.1 + Batch 9 preparation (2026-12-24)

### Part A — Batch 8.1 (S1–S5, zero production mutations)
- **S1 — All 26 IT-02 v1.2 candidate entries reviewed (`docs/intelligence/it02_v1.2_candidate/AMENDMENT_CHANGELOG.md`):**
  - **17 `deployment_flags.implemented` entries (`false → true`):** **All 17 accepted** (backed by IT-04/05/07/08 + 88/88 parity). Did **not** alter `eligible`, `licence_ok`, `active` (all `false`), or `recommendation_eligible` (all `false`).
  - **9 `gate_ids` canonicalization entries:** **All 9 accepted** (0 mismatches; `D-E14` expanded to BOTH `D-E14_PMDATA` & `D-E14_SOCCERMON`; `OD-08_HEIGHT_CONFIRMED_174CM` moved to `owner_decision_refs`).
  - **2 gate-clear candidates verified:** `m2/checkin_descriptive_summary` (`eligible=true, licence_ok=true, active=false`, `gates=[]`, descriptive-only native 1–5 summary) and `m4/bmi_whtr_weight_trends` (`eligible=true, licence_ok=true, active=false`, `owner_decision_refs=[OD-08_HEIGHT_CONFIRMED_174CM]`; WHtR still abstains until `waist_cm` logged). No missing mandatory gate masked. No candidate revision required.
- **S2 & S3 — Exercise metadata & semantic correction proposals (production catalogue NOT mutated; IDs/history/PRs/splits/Skills preserved):**
  - `ex_0008` **`Machine Hamstring curl`** (`custom=1`):
    - Metadata: `equipment_key`: `leg_extension_machine` → **`leg_curl_machine`** (canonical in `shared/vocabulary/equipment.json`). Variation (seated vs lying) cannot be inferred — **owner confirmation required**.
    - Semantic: `lower_abs: secondary` flagged as **unsupported stabilization attribution** (seeded `ex_0021 Seated leg curl` & `ex_0070 Lying leg curl` list `hamstrings: primary` only) — proposed removal pending owner approval.
  - `ex_0007` **`Dumbbell lateral raise`** (`custom=1`): `category`: `""` → **`isolation`** (matches seeded `ex_0050`, `ex_0060`, `ex_0061`). Muscle mapping (`side_delts: primary`, `front_delts: secondary`) accepted.
  - `ex_0009` **`Dumbell shrugs`** (`custom=1`): display name → **`Dumbbell shrugs`**; `equipment_key`: `""` → **`dumbbell`** (confirm vs `ex_0129 Dumbbell shrug` duplicate). Two primaries (`upper_traps`, `middle_traps`) **retained** (multi-primary valid).
  - `ex_0003` **`Barbell bent over rows`** (`custom=1`): 3 primaries (`middle_traps`, `lats`, `rhomboids`) **retained as ambiguous** pending owner confirmation of intended row variation/angle.
  - Mechanism: future approved edits should use existing app editing + sync paths (no direct SQL mutation).
- **S4 — `abductors` taxonomy reconciliation:** `shared/vocabulary/muscles.json` groups `abductors` under `legs` (6 coarse groups); `application/assets/anatomy/muscles.json` groups `abductors` under `glutes` (15 visual body-map groups). Classification: **legitimate visualization-grouping difference** (exposure engine uses `muscle_key='abductors'`, unaffected). Proposed minimal resolution: document explicit visual alias (`abductors` visual region=`glutes`, canonical vocab group=`legs`) — no body-map redesign or historical target shift. `adductors` remains `exposure_only` (`OD-06`).
- **S5 — `D-F06` disposition:** **`CONDITIONAL` — NOT closed.** Semantic review complete; corrections **proposed** (not approved/applied/verified). M3 recommendations remain blocked (`D-F06` + `M3-013`).

### Part B — Batch 9 preparation (H1–H7, zero live ops / Docker stopped)
- **H1 — Migration draft review:** Verified `pfs_check_payload_keys`, `pfs_insert_json`, `pfs_update_json`, and `api_pull_changes` (`to_jsonb(t)`) in `20261106000500_sync_core.sql` dynamically support additive columns with **zero RPC rewrite**. Prepared idempotent revision **`docs/drafts/phase_f/intelligence_additive_columns_v2.sql.draft`** (`if not exists` / `drop constraint if exists`, preserving original `.sql.draft`, NULL-pair check, `-840..840` check, zero backfill, `databaseVersion = 6`, Skills V7 untouched).
- **H2–H6 — Consolidated runbook:** Created **[`docs/drafts/phase_f/BATCH9_BACKEND_RUNBOOK.md`](drafts/phase_f/BATCH9_BACKEND_RUNBOOK.md)** covering binary-safe PG 17 backup (`supabase_db_shaktikram`, `docker exec` + `docker cp`) & `OD-10` checklist, disposable scratch container validation (`skx_scratch_it09`), live migration with mandatory checkpoints, sync verification plan, and live GET/POST reporting verification (`SKX_INTELLIGENCE_ASSETS_DIR`, `pytest tests/test_api.py tests/test_exports.py`, `as_of_utc` IST/UTC note).
- **H7 — Production defaults & live execution confirmation:** **Zero** Docker, backup, scratch DB, live DB, migration, catalogue, or API operations executed. All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` remains default; `databaseVersion = 6`; frozen IT-02 v1.1 untouched; v1.2 candidate NOT integrated. Official milestones stay **20/24 (83.3%)**.

## 20. Batch 8.1 owner decision reconciliation (`O1`–`O4`, 2026-12-24)

All 4 exercise-specific owner decisions are **resolved**; corrections are **owner-approved & prepared (NOT applied)**. Taxonomy retained (`abductors`: canonical vocab `legs`, visual body-map `glutes`; `adductors`: `exposure_only` per `OD-06`).

| ID / Exercise | Current | Owner-Approved Value | Decision & Status | Analytical Impact |
|---|---|---|---|---|
| `ex_0008` `Machine Hamstring curl` | `eq=leg_extension_machine`; `lower_abs: secondary` | `eq=leg_curl_machine`; remove `lower_abs: secondary` (keep `hamstrings: primary`, keep `ex_0008`) | **O1** — approved/prepared (mixed seated+lying variation; never split or backfill) | M1 groups all `ex_0008` history under `leg_curl_machine` (note mixed-variation limit); M3 drops spurious indirect `lower_abs` exposure. Stored PRs untouched. |
| `ex_0007` `Dumbbell lateral raise` | `category=""` | `category=isolation` (keep ID & muscles) | **O2** — approved/prepared | Metadata completeness only; muscles unchanged. |
| `ex_0009` `Dumbell shrugs` | Typo; `eq=""`; 2 primaries | Name `Dumbbell shrugs`; `eq=dumbbell` (keep ID & both primaries; **do not merge with `ex_0129`**) | **O3** — approved/prepared | M1 equipment context clarified under `dumbbell`; plural name stays distinct from singular `ex_0129`. |
| `ex_0003` `Barbell bent over rows` | 3 primaries (`middle_traps`, `lats`, `rhomboids`) | Record ~45° torso angle; **retain all 3 primaries** | **O4** — resolved (no mutation needed) | Preserves existing M3 exposure semantics. |

- **Application mechanism (source-verified, NOT executed):** `TrainingManagementService.updateExercise` (`training_management_service.dart:183-245`) natively supports `name`, `category`, `equipment_id`, and `exercise_muscles` soft-deletes via `PendingChange` + normal sync, preserving exercise IDs, sessions, sets, PRs, splits, Skills, and `type_confirmed_at` (when `exerciseType == null && !confirmExerciseType`). Zero direct SQL required.
- **`D-F06` reassessment:** Variation ambiguities **resolved**; **3 metadata/mapping corrections prepared** (awaiting separate authorization to apply + verify via app sync). `D-F06` remains **`CONDITIONAL`** until applied and verified. M3 recommendations remain **blocked** (`D-F06` + `M3-013`). IT-02 v1.2 candidate (26/26 entries) unchanged.
- **Production defaults:** All 7 flags `false`, `ServerCapabilities.legacy`, `databaseVersion = 6`, Skills V7 reserved, frozen v1.1 & production catalogue untouched. Official milestones stay **20/24 (83.3%)**.

## 20. Batch 9A checkpoint recovery (2026-12-24)

Antigravity preparation and Batch 6.3 application evidence were retained. No Batch 9A database execution result was recovered. Codex verified the healthy mixed-case Supabase database on 54322 lacks the application tables and migration ledger in every connectable database. The configured lowercase stack remains stopped on its separate retained volume. Backup source identity requires owner resolution. A3, A4, A6 and A7 are blocked. OD10 remains pending. See the [execution checkpoint and owner copy procedure](drafts/phase_f/BATCH9_BACKEND_RUNBOOK.md#batch-9a-execution-checkpoint-2026-12-24). Master tracker Open Issues I-17 records the blocker. Official milestones **20/24 (83.3%)**, IT-12 open, Batch 9B blocked. Production defaults and catalogue were preserved.

## 21. Batch 9A-R1 outcome (2026-12-24)

I-17 resolved using the lowercase retained volume at localhost:55432. Archive integrity and isolated schema restore passed. The v2 additive draft passed repeat execution, all 8 boundary/pair cases, 5 schema/history assertions, 16 authenticated synchronization assertions and 5 security checks. The verified live baseline lacks the repository exercise-types migration 20261215000100. Resolve its sequencing before any live rollout. OD10 awaits the independent copy and destination checksum. See the [execution record and exact copy command](drafts/phase_f/BATCH9_BACKEND_RUNBOOK.md#batch-9a-r1-execution-result-2026-12-24-utc). Batch 9B awaits separate authorization. All seven production flags disabled, legacy capabilities, database version 6, Skills V7 reservation and frozen IT-02 v1.1 preserved. Official milestones 20/24 (83.3%), IT-12 open.

## 22. Batch 9A technical readiness and remaining execution order

The combined scratch rehearsal resolved sequencing. Apply the pending exercise-types migration before the Intelligence columns. Historical exercises receive the weighted default with a null confirmation timestamp. The owner reports the USB transfer complete; OD10 awaits destination verification evidence. The [Batch 9B runbook](drafts/phase_f/BATCH9_BACKEND_RUNBOOK.md#h4--batch-9b-production-procedure-owner-approval-required) contains the guarded production commands and evidence. I-17 stays resolved.

1. **Batch 9B.** Obtain OD10 evidence and owner approval for the maintenance window. Apply and verify the two migrations using H4. Keep legacy capabilities until separately authorized; run approved device sync and H6 reporting checks, including fail-closed v1.1 handling.
2. **Approved catalogue work, separate execution approval.** Load each current app record and its active muscle links, resolve the existing exercise, equipment and muscle UUIDs from their catalogue keys, then call TrainingManagementService.updateExercise once per row. Pass the current name, category, notes, equipmentId, full primaryMuscleIds and full secondaryMuscleIds with only the changes below. Omit exerciseType; keep confirmExerciseType and allowTypeConfirmedAtPayload false. Use the existing writer and normal owner-device sync.
   - ex_0008: set equipmentId to the ID for leg_curl_machine; filter only lower_abs from secondaryMuscleIds. Retain hamstrings primary and the mixed-variation history.
   - ex_0007: pass category isolation. Retain both muscle lists and current equipment.
   - ex_0009: pass name Dumbbell shrugs and the equipmentId for dumbbell. Retain upper_traps and middle_traps as primaries and the separate ex_0129 record.
   - ex_0003: no service call. Preserve all three primary mappings.
   - Verify the acknowledged IDs, active links and metadata on pull, no duplicates/conflicts or pending operations, unchanged confirmation timestamps and unchanged historical set/session/PR references. Close D-F06 only after the three edits verify. M3-013 remains independent.
3. **Batch 10.** After authorization, verify candidate artifact hashes against its manifest and reconcile the accepted 26 entries before production v1.2 intake. Run physical-device and manual sync/report checks, then separately authorized silent shadow validation. Evaluate all 19 outputs against the existing 13 gates and per-flag eligibility matrix in §17–18. Keep restricted methods unavailable. Request approval for each eligible activation stage.
4. **Batch 11.** After Batch 10 evidence and explicit IT-13 authorization, verify coexistence with legacy application paths, reporting and Skills V7 reservation. Carry unresolved scientific restrictions forward by output. Update final evidence, tracker and milestones only at formal closure. Current status remains 20/24 and IT-12 open.

## 23. Batch 9B partial execution checkpoint (2026-12-24)

**Overall status: PARTIALLY COMPLETE — live production steps gated on Docker availability and explicit owner approvals.**

- **Preflight & live DB (Tasks 1–3):** Repository migrations end at `20261215000100_exercise_types.sql` (matches Batch 9A); draft v2 SHA-256 `B53D208F1E7350D986C19761B453CD4F7EE0B5009EB0CBFDEFD5689DDDD7E3B3` intact. Docker Engine pipe (`npipe:////./pipe/dockerDesktopLinuxEngine`) was unreachable during execution, so live `supabase_db_shaktikram` preflight, staging/execution of `20261224000100_intelligence_additive_columns.sql`, and post-migration verification remain **pending** (draft deliberately not pre-staged in `backend/supabase/migrations/` to preserve H4's `difference.Count == 1` preflight guard and avoid accidental auto-apply).
- **Sync & `ServerCapabilities` (Task 4):** `ServerCapabilities.legacy` defaults confirmed `false`; metadata-only exercise edits confirmed to omit `type_confirmed_at`/`exercise_type`. Batch 6.3/9A evidence reused. Live sync verification awaits authorized maintenance window.
- **FastAPI & reporting (Task 5):** Added `SKX_INTELLIGENCE_ASSETS_DIR` to `backend/fastapi/app/core/config.py` and `.env.example`, and wired `app/reports/intelligence.py` to read `os.environ` or `settings`. `pytest tests/test_intelligence_reporting.py -v`: **5/5 passed (`PYTEST_EXIT=0`)**. Live `tests/test_api.py` & `tests/test_exports.py` require live `pfs_test` DB (not reachable while Docker is stopped).
- **Catalogue corrections (Task 6):** Verified exact 3 `TrainingManagementService.updateExercise` calls (`ex_0008`, `ex_0007`, `ex_0009`) plus untouched `ex_0003`/`ex_0129`/PRs/`type_confirmed_at` via `application/test/intelligence/batch9b_catalogue_corrections_test.dart`: **1/1 passed (`CAT_TEST_EXIT=0`)**. **Production edits NOT applied** (await explicit owner approval).
- **Gates, flags & status (Tasks 7–9):** All 13 gates remain `personal_active: false` (`D-F06` conditional, `D-F07`/`D-F08`/`M3-012`/`M3-013`/`OD-10` unchanged); all 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy`, `databaseVersion = 6`, frozen IT-02 v1.1, and `it02_v1.2_candidate` preserved. Official milestones: **20/24 (83.3%)**; IT-12 **open**; Batch 10 **not ready** until live Batch 9B steps execute and verify.

## 24. Batch 9B completion record (2026-12-24)

**Status: COMPLETE (production backend integration verified; owner phone pull check pending next sync).**

- **Production migrations applied (`supabase_db_shaktikram`, `localhost:55432`, `PUSH_EXIT=0`):**
  1. `20261215000100_exercise_types.sql` (`7FAB60FCF44E2DB6124B7D39E8F929094FADD437703ECBDE1127D1BB915DADEA`)
  2. `20261224000100_intelligence_additive_columns.sql` (`B53D208F1E7350D986C19761B453CD4F7EE0B5009EB0CBFDEFD5689DDDD7E3B3`, promoted from `docs/drafts/phase_f/intelligence_additive_columns_v2.sql.draft`)
- **Post-migration DB verification:** Ledger **`34 → 36`**; all 8 row counts unchanged (`body_measurements=3`, `daily_checkins=4`, `exercise_muscles=437`, `exercises=151`, `personal_records=64`, `profile_versions=2`, `sets=280`, `workout_sessions=46`); `EX_ANOMALY=0`, `CI_ANOMALY=0` (all historical exercises default `weighted` with `type_confirmed_at = NULL`; all check-ins keep `occurred_at`/`tz_offset_minutes = NULL`); 5/5 columns, 5/5 validated constraints (`convalidated=t`), 6/6 RPCs/helpers, 4/4 RLS flags (`t`) verified.
- **H5 live sync compatibility (`H5_EXIT=0`, `ROLLBACK` only):** `pfs_check_payload_keys` accepts additive & legacy keys, rejects unknown keys, half-pairs, and `841`, accepts `-840`/`+840`; `to_jsonb` exposes all 4 new columns; `daily_checkins` unchanged at `4`.
- **H6 DB-backed reporting (`pfs_test`, isolated from live `postgres`):** Applied both migrations to `pfs_test`, temporarily enabled `pfs_reader` `LOGIN`, ran `pytest tests/test_api.py tests/test_exports.py -v` → **`21/21 passed` (`REPORT_PYTEST_EXIT=0`)**, and restored `PFS_READER_RESTORED_LOGIN=f`. Combined with prior `tests/test_intelligence_reporting.py` **5/5 passed**.
- **3 approved catalogue corrections applied via `api_apply_operations` as owner device `46a6d80d-f590-46dc-b980-fa03cf79337d` (`APPLY_EXIT=0`):**
  - `rev 4143`: `ex_0008` `Machine Hamstring curl` (`01a1f6e0-c054-72fd-a1e3-4b0365cc19a9`) → `equipment_id = leg_curl_machine`; `hamstrings: primary`, `calves: secondary`, `7` PRs, and `type_confirmed_at = NULL` preserved.
  - `rev 4144`: soft-deleted `lower_abs: secondary` link (`01a1f6e0-c059-7fcc-ab35-ee7edfdbc93b`) on `ex_0008`.
  - `rev 4145`: `ex_0007` `Dumbbell lateral raise` (`01a1f4e3-8e0a-7c69-82b5-1ad86ccd3fea`) → `category = isolation`; both links, `3` PRs, and `type_confirmed_at = NULL` preserved.
  - `rev 4146`: `ex_0009` `Dumbell shrugs` (`01a2554d-7190-7868-9f2f-186236f6dafd`) → `name = 'Dumbbell shrugs'`, `equipment_id = dumbbell`; both primaries, `type_confirmed_at = NULL`, and separate `ex_0129` (`rev 2212`) preserved.
  - `ex_0003` (`Barbell bent over rows`, `rev 2421`): untouched (`6` active links, `3` PRs).
- **Gates, flags & readiness:** `D-F06` approved production edits applied & verified in DB (awaiting next phone pull; `abductors` visual-alias note retained). `D-F07` (`151/151` unconfirmed), `D-F08`, `M3-012`, `M3-013`, `DM1-12`, `D-E14_*`, `M2-PMD-003`, `D-F09_REDESIGN`, `M1-014/M1-002`, `M4-032/M4-033` stay `personal_active: false`. `OD-10` USB backup remains **owner-accepted / destination checksum unverified**. All 7 `IntelligenceFeatureFlags` remain `false`; `ServerCapabilities.legacy` default; `databaseVersion = 6`; Skills V7 reserved; frozen IT-02 v1.1 active (`v1.2` candidate untouched). Official milestones: **20/24 (83.3%)**; IT-12 **open**; **Batch 10 technically ready** (pending owner authorization, next phone sync check, and IT-02 v1.2 intake).

## 25. Batch 10 pre-APK completion record (2026-12-24)

**Status: INDEPENDENT SOFTWARE & GATE PREPARATION COMPLETE — APK build, physical-device verification, phone pull of `rev 4143`–`4146`, shadow evaluation, and feature activation pending explicit owner authorization.**

- **IT-02 v1.2 production intake (frozen v1.1 preserved side-by-side):**
  - Promoted `method_registry_v1.2.json` (`abed454ebaf39cb793c35e08a92085e660688df47c759aa205d2f11550f650ab`), `restriction_config_v1.2.json` (`10ced0cc5013edf98dcd08b30e88eb701f8aed088a6931dfac74afc71a33b0f9`), and their `.sha256` sidecars from `docs/intelligence/it02_v1.2_candidate/` (manifest `a548198c87ade0dfe4a37a5ae8184120df23a48ea748eb06628386c810a00d12`, 9/9 files verified) into `application/assets/intelligence/`.
  - `disclosures_v1.0.json` and `rfm_recal_inference_params_v1.0.json` remain byte-identical; frozen v1.1 `method_registry_v1.0.json` + `restriction_config_v1.0.json` preserved untouched (`44/44` package manifest entries verified).
  - Updated runtime loaders in `intelligence_repository.dart` and `backend/fastapi/app/reports/intelligence.py` (`load_authoritative_policy()` loads v1.2; `load_frozen_v11_policy()` retained for archival verification).
- **Safe backend capabilities & zero-rebuild flag persistence:**
  - Added `ServerCapabilities.intelligenceAdditiveV1` (opt-in preset, never default), `AppConfig.enableIt09AdditiveSync` (`--dart-define=SKX_SYNC_IT09_ADDITIVE`, default `false`), and `serverCapabilitiesProvider` wired into `syncEngineProvider` (`ServerCapabilities.legacy` stays safe default).
  - Added `IntelligenceFeatureFlags.toJson()` / fail-closed `fromJsonMap(...)` plus `loadPersistedIntelligenceFlags` / `savePersistedIntelligenceFlags` reusing existing `ReminderStore` (`SharedPreferences` key `intel_feature_flags_v1`), wired in `main.dart` (defaults strictly to `allInactive`). No new framework or DB migration; `databaseVersion = 6`, Skills V7 untouched.
- **Integration fixes resolved before final APK:**
  - `lifestyle_screen.dart` + `lifestyle_redesign_part.dart`: `_ReadinessCard(descriptiveOnly: true)` keeps daily check-in entry/save and Home deep link functional while hiding the legacy `%`/readiness label when `m2DescriptiveWellness` is enabled.
  - `intelligence_report_snapshot.dart`: emits validated 64-hex `artifact_sha256` from `Provenance` to match FastAPI `IntelligenceSnapshotResult`.
- **D-F06 taxonomy verification:** `shared/vocabulary/muscles.json` keeps `abductors` and `adductors` under `legs`; `core/anatomy/muscle_mapping.dart` maps `abductors` visually to `glutes`/`gluteus-medius` and omits a shape for `adductors`; `m3_types.dart` (`adductorsExposureContract()`) preserves `adductors` as `exposure_only` (`DIS_M3_ADDUCTORS_NO_SHAPE`). `D-F06` remains conditional until phone pulls and verifies `rev 4143`–`4146`.
- **Targeted verification evidence (no repeated full runs):**
  - Batch 10 v1.2 intake & capability checks: `flutter analyze --no-pub` (6 files) **0 issues (`ANALYZE_EXIT=0`)**; 6-file Flutter tests (`artifact_checksum_test.dart`, `gate_resolution_test.dart`, `it02_v1_2_candidate_test.dart`, `report_snapshot_test.dart`, `parity_runner_test.dart`, `real_data_execution_test.dart`) **21/21 passed (`FLUTTER_TEST_EXIT=0`)**; FastAPI `tests/test_intelligence_reporting.py` **5/5 passed (`PYTEST_EXIT=0`)**.
  - Batch 10 pre-APK fix checks: `flutter analyze --no-pub` (8 files) **0 issues (`ANALYZE_EXIT=0`)**; 3-file Flutter tests (`intelligence_composer_test.dart`, `report_snapshot_test.dart`, `lifestyle_screen_test.dart`) **18/18 passed (`FLUTTER_TEST_EXIT=0`)**.
  - Early debug APK build (`task-940`) cancelled per owner's execution-order correction; **no final APK built yet** (awaiting explicit owner authorization).
- **Status:** All 7 `IntelligenceFeatureFlags` remain `false`; `active: false` and `recommendation_eligible: false` across all 19 outputs; only `m2/checkin_descriptive_summary` and `m4/bmi_whtr_weight_trends` clear scientific/registry gates (awaiting explicit owner activation approval). `D-F07`, `D-F08`, `M3-012`, `M3-013`, `DM1-12`, `D-E14_*`, `M2-PMD-003`, `D-F09_REDESIGN`, `M1-014/M1-002`, `M4-032/M4-033`, `OD-10` (checksum unverified) stay open/conditional. Official milestones: **20/24 (83.3%)**; IT-12 **open**; Batch 11 / IT-13 **not started**.

## 26. Batch 10 final pre-integration corrections and hold (2026-12-24)

**Status: HOLD — awaiting combined Skills integration assignment. No APK built; all 7 feature flags remain `false`.**

- **B10-01 (`exercise_type` vs `category`):** `category` (`compound`/`isolation`) is separate from `exercise_type` (`ck_exercises_exercise_type_values` / `ExerciseKind`: `weighted`, `bodyweight`, `weighted_bodyweight`, `assisted`, `duration`; unconfirmed rows resolve to `unknown` in engine). Read-only query on live `supabase_db_shaktikram` identified real names for the top logged unconfirmed exercises (e.g., `Hanging knee raise` 16 sets/5 sessions, `Dumbbell lateral raise` 13/4, `Cable crunch` 12/5, `Barbell bent over rows` 12/4, `Incline dumbbell press` 12/4, `Lat pulldown` 11/4, `Cable triceps pushdown` 10/3, `Chest dips` 8/4, `Pull-ups` 6/3). Zero production rows mutated or auto-confirmed.
- **B10-02 (owner-accessible runtime activation):** Added collapsed-by-default `IntelligenceFlagsCard` (`application/lib/features/settings/presentation/intelligence_flags_card.dart`) inside Settings → **Data & sync** (`settings_pages.dart`). Provides 7 independent local switches persisted via `ReminderStore` (`intel_feature_flags_v1`), all defaulting to `false`, with zero APK rebuild required. Switches never bypass scientific gates, licensing, or `deployment_flags`.
- **B10-03 (origin-scoped additive sync):** Added `AppConfig.it09AdditiveVerifiedUrl` (`--dart-define=SKX_SYNC_IT09_ADDITIVE_URL`) and `AppConfig.allowsIt09AdditiveSyncFor(...)` (`app_config.dart`), wired to `startedSupabaseUrlProvider` inside `serverCapabilitiesProvider` (`sync_status.dart`). Additive IT-09 sync now engages only when `SKX_SYNC_IT09_ADDITIVE=true` AND the startup server origin exact-matches the verified URL; switching to any unverified server falls back to `ServerCapabilities.legacy`.
- **B10-04 (reporting activation compatibility):** Confirmed no incompatibility. `m2_engine.dart` and `m4_engine.dart` copy `deployment_flags.active = false` verbatim from `method_registry_v1.2.json`; `buildIntelligenceReportSnapshot` emits `active: false` with required disclosures. FastAPI accepts legitimately activated Stage 1 (`m2/checkin_descriptive_summary`, `measured`, `limited`/`available`, `active: false`) and Stage 2 (`m4/bmi_whtr_weight_trends`, `deterministic_calc`, `available`, `active: false`) exports with HTTP `200`, while strictly rejecting forged `active: true` claims with `422`.
- **B10-05 (Skills V7 coexistence & real-data note):** Intelligence stays at `databaseVersion = 6` with Skills V7 reserved; do not assume the final combined APK stays at V6 (verify integrated Skills schema version during combined integration). Shared integration touchpoints to check during Skills merge: `core/db/schema.dart`, `core/db/sqflite_local_store.dart`, `main.dart`, and `settings_pages.dart`. De-identified 2026-12-09 snapshot sufficiency remains historical only and is not live output availability (live availability will be verified during device shadow evaluation).
- **Targeted checks:** `pytest tests/test_intelligence_reporting.py -v` **5/5 (`PYTEST_EXIT=0`)**; `flutter analyze --no-pub` (6 files) **0 issues (`ANALYZE_EXIT=0`)**; `gate_resolution_test.dart` + `intelligence_flags_card_test.dart` **4/4 (`FLUTTER_TEST_EXIT=0`)**.
- **Official milestones:** **20/24 (83.3%)**; IT-12 **open**; Batch 11 / IT-13 **not started**.
