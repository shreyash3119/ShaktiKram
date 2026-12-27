# SKX Skills Feature — Final Frontend Handoff (Claude A)

The Skills backend is **fully implemented and integrated** in `F:\Projects\ShaktiKram`. All temporary placeholders and unbound provider fallbacks have been removed: assessment, recommendation generation, cross-skill merging, contextual dismissal, milestone event dedupe, notification planning, offline sync wiring, and Training split approval are all live and tested.

All existing committed and uncommitted work—including the ongoing Intelligence/ML module—remains untouched.

---

## 1. Navigation & Notification Hook (A1 §7)

- **Navigation:** 7 tabs with **Skills** between **Training** and **Progress** (selected-only labels, expanding pill, swipe paging via `BranchPager`, dark theme tokens via `context.pal`).
- **Notification tap routing:** Milestone notifications use channel `skills_reminders`, ids `8000–8999`, and payload `skills:<skill_key>`. Hook `onDidReceiveNotificationResponse` on `LocalNotificationGateway` ([notification_gateway.dart](file:///F:/Projects/ShaktiKram/application/lib/core/notifications/notification_gateway.dart)) to open the Skills tab (and optionally `<skill_key>`).
- **Scheduled practice nudges:** `ReminderChannel.skills`, ids `7000–7999`, default **off** (`ReminderSettings.skills == false`). Settings UI wires directly to `ReminderSettingsNotifier.setSkills / setSkillsDays / setSkillsMinutes`.

---

## 2. Database Prerequisites & Execution Order (**Pending PostgreSQL Execution**)

Do **not** apply to the persistent database without owner approval/backup. Local SQLite `schema.dart` remains at **`databaseVersion = 6`** (no new local-only tables).

Apply in strict forward order after `20261215000100_exercise_types.sql` and `20261224000100_intelligence_additive_columns.sql`:

1. `backend/supabase/migrations/20261224000200_skills_tables.sql`
   - Adds 5 **O5**-approved equipment rows (`parallettes`, `rings`, `wall`, `box_step`, `suspension_trainer`) with `on conflict (key) do nothing`.
   - Creates `skill_activations` (`editable`), `skill_events` (`append_only`, `pfs_check_local_date` trigger), and `skill_exercise_links` (`editable`).
   - Registers all 3 via `pfs_attach(...)` (automatic sync pull + full backups) and calls `pfs_grant_reader()`.
2. `backend/supabase/seed_skills_exercises.sql` (idempotent; skips 5 exact catalogue matches: `bodyweight_squat`, `dead_hang`, `hanging_knee_raise`, `hanging_leg_raise`, `lying_leg_raise`, plus any case-insensitive live name clash with a `NOTICE`).
   - **74 new exercises, 550 muscle links.**
   - **Near-matches to surface in mapping UI (never silently merged):** `pull_up` ↔ `pull_ups`, `pike_push_up` ↔ `pike_push_ups`, `push_up` ↔ `push_ups`.
3. Optional verification (rolls back): `backend/supabase/tests/100_skills_tables.test.sql`

```powershell
# Example verification against a scratch/target Postgres URL (replace $env:DB_URL)
psql $env:DB_URL -v ON_ERROR_STOP=1 -f backend/supabase/migrations/20261224000200_skills_tables.sql
psql $env:DB_URL -v ON_ERROR_STOP=1 -f backend/supabase/seed_skills_exercises.sql
psql $env:DB_URL -v ON_ERROR_STOP=1 -f backend/supabase/tests/100_skills_tables.test.sql
```

- **Status:** Actual PostgreSQL execution has **not** been performed in this task (marked pending).
- **Equipment grouping (O5):** Add the 5 new equipment keys to your UI equipment grouping if one exists.
- **API contract:** [skills_entities.md](file:///F:/Projects/ShaktiKram/shared/api_contracts/skills_entities.md).

---

## 3. Public Providers & Services (`application/lib/features/skills/data/skills_providers.dart`)

All read providers watch `dataRevisionProvider` and refresh automatically after local writes or sync pulls.

| Provider | Type | Bound To / Notes |
|---|---|---|
| `skillsKnowledgeBaseProvider` | `FutureProvider<KnowledgeBase>` | Loads & validates C2.2 KB from `assets/skills/` via `AssetManifest.loadFromAssetBundle` (8 skills, 79 exercises) |
| `availableSkillsProvider` | `FutureProvider<List<SkillDef>>` | Sorted list of all KB skills (zero hardcoded skill keys) |
| `skillActivationsProvider` | `FutureProvider<List<SkillActivation>>` | Live non-stopped activations |
| `skillActivationHistoryProvider` | `FutureProvider<List<SkillActivation>>` | All activations including stopped history |
| `skillSnapshotProvider(skillKey)` | `FutureProvider.family<SkillSnapshot?, String>` | Live assessment, mappings, `unmappedKeys`, `typeMismatches`, `events`, `lastMaintenanceLogDate`, `kbVersionChanged` (`null` if inactive/stopped) |
| `trackedSkillSnapshotsProvider` | `FutureProvider<List<SkillSnapshot>>` | Snapshots for all `active` / `mastered` skills |
| `skillRecommendationsProvider` | `FutureProvider<SkillMergedRecommendations>` | Live `recommend()` + `mergeRecommendations()` using KB `merge` policy (`max_actionable_cards`, `dismissal_days`) and contextual dismissals |
| `skillRecommendationEngineProvider` | `Provider<SkillRecommendationEnginePort>` | Bound to `EngineRecommendationAdapter` (no placeholders) |
| `skillMilestonePlannerProvider` | `Provider<SkillMilestonePlannerPort>` | Bound to `EngineMilestonePlannerAdapter` (no placeholders) |
| `skillsServiceProvider` | `FutureProvider<SkillsService>` | Lifecycle, attestations, overrides, exercise mapping, decision logging, recalculation |
| `skillSplitServiceProvider` | `Provider<SkillSplitService>` | Split review preview & approved template modification |
| `skillsRepositoryProvider` | `Provider<SkillsRepository>` | Read-only local store queries |
| `skillsInputAdapterProvider` | `Provider<SkillsInputAdapter>` | History / dated bodyweight / split / equipment / restriction adapter |

---

## 4. Provider Usage by Required Skills Screen

| Screen / Section | Read Providers | Actions |
|---|---|---|
| **Skills Overview / Catalog** | `availableSkillsProvider`, `skillActivationsProvider`, `trackedSkillSnapshotsProvider` | `startSkill(skillKey)`, open detail |
| **Skill Detail (Active / Paused)** | `skillSnapshotProvider(skillKey)` | `pauseSkill`, `resumeSkill`, `stopSkill`, `restartSkill`, `attestCheckpoint`, `addOverride` |
| **Recommendations Inbox** | `skillRecommendationsProvider` | Actionable `cards` → `SkillSplitService.preview` / `applyApproved` + `recordRecommendationDecision('approved')`; Dismiss → `recordRecommendationDecision('dismissed')`; `informational` (`continue` / notes; collapsed "Why not" for `PROTECTED_BY_OTHER_SKILL`); `deferred` count |
| **Exercise Mapping / Type Fix Sheet** | `snapshot.unmappedKeys`, `snapshot.typeMismatches`, `snapshot.mappings`, `ExerciseMapper.suggestedCandidates(key)` | `linkExercise`, `unlinkExercise`, `createAndLinkExercise`, `fixExerciseType` (**O6**) |
| **Progress / Exercise Charts** | `snapshot.mappings[key].exerciseId` | Reuse existing Progress exercise charts & navigation (engine outputs no chart data) |
| **Notification Settings** | `reminderSettingsProvider` | `setSkills`, `setSkillsDays`, `setSkillsMinutes` |

---

## 5. Key Data Models & Accepted Contracts

- **Assessment distinctions (NEVER merge into one badge or "higher of"):**
  - `"Practising: <stage>"` → `assessment.estimatedStageKey`, `assessment.placementBasis`, `assessment.confidence`
  - `"Verified: <stage>"` → `assessment.highestVerifiedStageKey`
  - `"Self-confirmed: <stage>"` → `assessment.highestAttestedStageKey`
  - `"Reached before: <stage>"` → `assessment.highestHistoricalStageKey`
  - Hint only (never moves estimate) when `assessment.historicalExceedsCurrent == true`
- **First achievement ≠ mastery:** Mastery requires repeatability (`datesCurrent`/`datesRequired`) plus technique `self_report` confirmation (**O10**).
- **Dismissal hash contract (final ruling):**
  - Actionable cards: `dismissalKey = shortHash16('$kind|$exerciseKey|${replacesExerciseKey ?? ''}')` (no `skill_key`, no `reason_code`).
  - Notes: emits the canonical C2.2 vector-compatible 4-field `dismissalKey = id = shortHash16('note|$exerciseKey|$reasonCode|')`. When reading stored decisions, the merger also recognizes legacy 3-field `shortHash16('note|$exerciseKey|$reasonCode')` with identical context checks (`decision == 'dismissed'`, `0 <= age < dismissalDays`, matching `stageContext` & `activationIds`). Collision risk is negligible ($2^{-64}$ per pair) and both encode the exact same `(kind, exercise_key, reason_code)` tuple.
- **Cross-skill protection contract:**
  - `SkillsInputAdapter.ownProtectedExercises(...)` feeds `SkillRecommendationBundle.protectedExerciseKeys` in `mergeRecommendations(...)`.
  - `SkillsInputAdapter.protectedExercisesFor(...)` feeds `RecommendContext.protectedExerciseKeys` in `recommend(...)`.
  - `RESTRICTED_EXERCISE_IN_SPLIT` (RR12) removals are safety-driven and exempt from protection.
- **Split approval contract:**
  - `SkillSplitService.preview(...)` returns `SplitChangePreview` (`affectedDayLabels`, `isSharedAcrossDays`, `proposedExercises`, `hasUnmappedExercise`, `unmappedKeys`, `hasActiveSession`, `canApplyDirectly`, `warning`).
  - Hold targets stay in `notes` (**O4**; `repMin`/`repMax` remain `null`).
  - Unilateral parent keys expand to both `*_left` and `*_right` rows (A1 Q1).
  - `applyApproved(..., duplicateForDayId: ...)` creates a copy and updates only that split day when a template is shared.
- **Milestone event payload (`skill_events`):** Includes `milestone_kind`, `milestone_key`, `skill_key`, optional `stage_key`, `silent`, `title`, `body`, and `route: 'skills'`.
- **Expected error states to handle in UI:**
  - `ManagementError` (blank/invalid template, workout in progress, missing template/split) — show `e.message` directly.
  - `StateError` / `ArgumentError` (already started, unknown checkpoint/stage/skill, missing muscle refs on `createAndLinkExercise`).
  - `KbValidationException` (invalid asset JSON — fail visibly).
  - `snapshot.kbVersionChanged == true` — gentle banner showing `activation.kbVersion` vs `skill.kbVersion`.

---

## 6. UI Copy & Safety Rules
1. Treat numeric thresholds as provisional coaching conventions (`status: proposed`, **O2**).
2. No medical or safety clearance claims; readiness is advisory ("stop if it hurts").
3. Inactive skills stay passive (no recommendations, notifications, or mastery claims).
4. `continue` cards (`ALREADY_IN_SPLIT`) are informational only (no Approve button; show `dayLabel` and `nextCheckpointKey`).
5. Display `PROTECTED_BY_OTHER_SKILL` notes in a collapsed "Why not" section (excluded from the 3-card cap, **O7**).
6. Do not auto-apply recommendations or silently link/create exercises.

---

## 7. Verification Status

| Check | Result |
|---|---|
| `python shared/skills_tools/validate_vectors.py` | **PASS** (27 files, 334 cases, incl. fixed `hs_07`) |
| `flutter analyze` (Skills, core `entities.dart`, `notifications`, `workout_session_service.dart`, `main.dart`, `test/skills`) | **0 issues** |
| `skills_engine_test.dart` (282 assess + 33 recommend + 19 merge vectors + Epley + no-synthetic check) | **PASS (334/334 vectors)** |
| `notification_planner_test.dart` | **PASS (7/7)** |
| `kb_assets_test.dart` | **PASS (1/1)** |
| `skills_notifications_test.dart` | **PASS (3/3)** |
| `skills_service_test.dart` | **PASS (8/8)** |
| `skills_integration_test.dart` (live bound providers, cross-skill merge, protection, contextual dismissal + legacy note hash, split approval, outbox FK ordering) | **PASS (5/5)** |
| `sync_engine_test.dart` (shared sync core regression) | **PASS (32/32)** |
| PostgreSQL migration/seed execution | **Pending** (not executed without approval) |
| Emulator / APK build | **Skipped** (per instructions) |
