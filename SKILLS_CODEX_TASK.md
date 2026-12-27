# SKX Skills Backend — Consolidated Codex Task Brief

This file assigns all precision-intensive pure-Dart engine coding, edge-case hardening, vector fixing, and deterministic engine tests for the SKX Skills feature.

**Do NOT modify files outside the "Assigned Files" section.** Antigravity owns the database migrations, seeds, `entities.dart`, notification core, repository/adapter/lifecycle/split services, providers, runner hooks, and `SKILLS_FRONTEND_HANDOFF.md`. Claude A owns the frontend.

---

## Authoritative Inputs Already Staged in the Repository

- Knowledge base (C2.2, `0.4.0-pilot`, 8 skills, 79 exercises): `application/assets/skills/`
  - `exercises.json`
  - `rules/metric_contract.json`
  - `rules/inference_rules.json`
  - `rules/recommendation_rules.json`
  - `skills/*.json` (8 files)
- Rules & compliance specs: `docs/skills/RULES.md` (especially §§6–14, §18), `docs/skills/A1_COMPLIANCE.md`, `docs/skills/A2_COMPLIANCE.md`, `docs/skills/KNOWN_LIMITATIONS.md`
- Vectors (27 files, 334 cases): `shared/test_vectors/skills/`
  - `assess_skill.*.json` (18 files, contract + extension + synthetic)
  - `recommend.*.context_v1.json` (8 files, 33 cases)
  - `merge_recommendations.json` (1 file, 19 cases)
  - `synthetic_kb/` (test-only; never copy to `application/assets/skills/`)
- Existing B1 pure-Dart engine (already staged, do not rewrite working assessment logic):
  - `application/lib/features/skills/engine/kb_models.dart`
  - `application/lib/features/skills/engine/kb_loader.dart`
  - `application/lib/features/skills/engine/assessment_models.dart`
  - `application/lib/features/skills/engine/evidence.dart`
  - `application/lib/features/skills/engine/checkpoint_evaluator.dart`
  - `application/lib/features/skills/engine/skill_assessor.dart`
  - `application/lib/features/skills/engine/skills_engine.dart`
- Existing test support:
  - `application/test/skills/support/vector_matcher.dart`
  - `application/test/skills/support/vector_runner.dart`
  - `application/test/skills/support/run_vectors_main.dart`
  - `application/test/skills/skills_engine_test.dart`

**Dependency note:** `crypto: ^3.0.6` is already in `application/pubspec.yaml` (use `package:crypto/crypto.dart` for SHA-256). Keep all engine files **pure Dart** (no `package:flutter/*` imports, no DB/network I/O).

---

## Assigned Files (Codex owns these exclusively)

1. `application/lib/features/skills/engine/recommendation_models.dart` (new)
2. `application/lib/features/skills/engine/recommender.dart` (new)
3. `application/lib/features/skills/engine/recommendation_merger.dart` (new)
4. `application/lib/features/skills/engine/notification_planner.dart` (new)
5. `application/lib/features/skills/engine/skills_engine.dart` (update exports)
6. `application/test/skills/support/vector_runner.dart` (add `runRecommendVectors` + `runMergeVectors`)
7. `application/test/skills/support/run_vectors_main.dart` (run assess + recommend + merge vectors)
8. `application/test/skills/skills_engine_test.dart` (enable all 334 C2.2 vectors + synthetic-free assertion)
9. `application/test/skills/notification_planner_test.dart` (new)
10. `shared/test_vectors/skills/assess_skill.freestanding_handstand.json` (fix `hs_07` only — see Task 1)

*Only touch `evidence.dart`, `checkpoint_evaluator.dart`, or `skill_assessor.dart` if a C2.2 assess/extension vector exposes a genuine RULES bug (document any change).*

---

## Task 1 — Resolve Handstand `hs_07` Vector Discrepancy

- **File:** `shared/test_vectors/skills/assess_skill.freestanding_handstand.json`
- **Case:** `hs_07_freestanding_attempts_below_the_first_achievement_value`
- **Root cause:** `docs/skills/RULES.md` §7.5 states:
  > `evidence_ids = union (checkpoint order, then each checkpoint's evidence order, first occurrence kept) of the determining stage's placement-checkpoint evidence.`
  In `freestanding_handstand.json`, stage `freestanding_handstand` has **two** `placement: true` checkpoints: `hs_free_5s` (`sets_required: 1`, evidence `[f2]`) and `hs_free_15s_x2` (`sets_required: 2`, evidence `[f2, f1]`). Their ordered union is `[f2, f1]`. The hand-derived C2.2 vector mistakenly listed only `[f2]`.
- **Action:** Update `expect.stage_skips[0].evidence_ids` in `hs_07` to include `{ "session_id": "sA", "set_id": "f2" }` followed by `{ "session_id": "sA", "set_id": "f1" }`. **Do NOT alter the engine** to violate RULES §7.5. Re-run `python shared/skills_tools/validate_vectors.py` to confirm it passes.
- Also run `assess_skill.*.json` (including all new C2.2 skills: `full_planche`, `dragon_flag`, `handstand_push_up`) against `assessSkill()` and report if any other hand-derived vector fails (distinguish genuine engine bug vs hand-derived fixture typo; never weaken engine rules).

---

## Task 2 — `recommendation_models.dart`

Define immutable pure-Dart models with `fromJson` / `toJson` matching `RULES.md` §§12, 13, 18.7 and the vector shapes:

1. `SplitDayContext`:
   - `dayId` (`day_id`), `label`, `position` (int), `templateId` (`template_id`, nullable), `isRest` (`is_rest`, bool), `exerciseKeysInOrder` (`exercise_keys_in_order`, `List<String>` — mapped KB keys AS MAPPED, `*_left`/`*_right` stay side-specific, unmapped rows are `"_other"`), `templateUseCount` (`template_use_count`, int, default 1).
2. `RecommendContext`:
   - `splitDays` (`split_days`, `List<SplitDayContext>`),
   - `splitExerciseKeys` (`split_exercise_keys`, `List<String>` — ordered union of non-rest days; if omitted derive from `splitDays`),
   - `equipmentAvailable` (`equipment_available`, `Set<String>?` — `null` means all available),
   - `restrictedExerciseKeys` (`restricted_exercise_keys`, `Set<String>`),
   - `activeSkillKeys` (`active_skill_keys`, `Set<String>`),
   - `protectedExerciseKeys` (`protected_exercise_keys`, `Set<String>`).
3. `Recommendation`:
   - `id` (String — first 16 hex chars of SHA-256 over `skill_key|kind|exercise_key|reason_code|replaces`),
   - `skillKey` (`skill_key`),
   - `kind` (`add | modify | replace | remove | note | continue`),
   - `exerciseKey` (`exercise_key` — unsided parent key for unilateral exercises),
   - `replacesExerciseKey` (`replaces_exercise_key`, nullable),
   - `resolvedExerciseKeys` (`resolved_exercise_keys`, `List<String>` — side rows for unilateral; both sides for add/replace/continue/modify, missing side only for `ADD_MISSING_SIDE`),
   - `replacesResolvedKeys` (`replaces_resolved_keys`, `List<String>`),
   - `reasonCode` (`reason_code`),
   - `priority` (int),
   - `text` (String),
   - `dayLabel` (`day_label`, nullable),
   - `targetDayHint` (`target_day_hint`, nullable),
   - `nextCheckpointKey` (`next_checkpoint_key`, nullable — used by `continue`),
   - `prescription` (`Prescription?` — preserve `hold_s`, never encode seconds as reps),
   - `stageKey` (`stage_key`, nullable).
4. `SkillRecommendationBundle`:
   - `skillKey` (`skill_key`),
   - `activationId` (`activation_id`, nullable),
   - `estimatedStageKey` (`estimated_stage_key`, nullable),
   - `protectedExerciseKeys` (`protected_exercise_keys`, `Set<String>`),
   - `recommendations` (`List<Recommendation>`).
5. `DismissalRecord`:
   - `dismissalKey` (`dismissal_key`),
   - `decision` (`dismissed | approved`),
   - `decidedOn` (`decided_on`, ISO `YYYY-MM-DD`),
   - `activationIds` (`activation_ids`, `Set<String>`),
   - `skillKeys` (`skill_keys`, `Set<String>`),
   - `reasonCodes` (`reason_codes`, `List<String>`),
   - `stageContext` (`stage_context`, `Map<String, String>` — `skill_key -> estimated_stage_key`).
6. `MergePolicy`:
   - `maxActionableCards` (`max_actionable_cards`, default 3),
   - `dismissalDays` (`dismissal_days`, default 30),
   - `asOf` (`as_of`, ISO `YYYY-MM-DD`),
   - `dismissedIds` (`dismissed_ids`, optional legacy `Set<String>` for backwards compatibility with any pre-A2 vector).
7. `MergedRecommendation`:
   - `id` (SHA-256/16 over `kind|exercise_key|reason_code|replaces` — NO `skill_key`),
   - `dismissalKey` (`dismissal_key` — SHA-256/16 over `kind|exercise_key|replaces` for actionable cards; for notes, `kind|exercise_key|reason_code`),
   - `kind`, `exerciseKey`, `replacesExerciseKey`, `resolvedExerciseKeys`, `replacesResolvedKeys`,
   - `reasonCode` (winner's), `reasonCodes` (`reason_codes`, unique, winner first),
   - `skillKeys` (`skill_keys`, sorted unique union),
   - `priority` (winner's), `text`, `dayLabel`, `nextCheckpointKey`, `prescription`,
   - `alternativePrescriptions` (`alternative_prescriptions`, `List<Prescription>` — non-winning prescriptions that differ),
   - `deferredReason` (`deferred_reason`, nullable — `CAP_EXCEEDED | CONFLICTING_REPLACEMENT`).
8. `MergeResult`:
   - `cards` (`List<MergedRecommendation>`),
   - `informational` (`List<MergedRecommendation>`),
   - `deferred` (`List<MergedRecommendation>`),
   - `suppressedIds` (`suppressed_ids`, `List<String>`).

Provide a deterministic helper `String shortHash16(String payload)` using `sha256.convert(utf8.encode(payload)).toString().substring(0, 16)`.

---

## Task 3 — `recommender.dart`

Implement:
```dart
List<Recommendation> recommend(
  KnowledgeBase kb,
  String skillKey,
  Assessment assessment,
  AssessInput input,
  RecommendContext context,
)
```
Follow `docs/skills/RULES.md` §12 and `application/assets/skills/rules/recommendation_rules.json` strictly:

- Never modify any input or auto-apply changes. Never recommend restricted exercises (`add`/`replace`/`continue`). Never recommend exercises whose required equipment is not in `context.equipmentAvailable` (when non-null).
- Ignore `"_other"` (or any key starting with `_`) as a KB exercise key while keeping array positions intact for RR10!
- **Unilateral coverage** of `main(E)` (when `ExerciseDef` has `leftKey` & `rightKey`):
  - `both` (both left & right present in non-rest split days)
  - `partial` (only one side present -> `resolvedExerciseKeys` for `ADD_MISSING_SIDE` is ONLY the missing side!)
  - `unsided` (only parent key present -> RR13 `USE_SIDE_SPECIFIC_EXERCISES`)
  - `none`
- **All 15 rules (RR01–RR15)** with exact priority, `kind`, `reason_code`, and `text_template` interpolation:
  - RR12 (5, `remove`, `RESTRICTED_EXERCISE_IN_SPLIT`) — **exempt from protection**
  - RR01 (10, `replace`, `REPLACE_WITH_NEXT_STAGE_EXERCISE`)
  - RR13 (12, `modify`, `USE_SIDE_SPECIFIC_EXERCISES`)
  - RR02 (20, `add`, `ADD_STAGE_MAIN_EXERCISE`) — only if coverage `none`, RR01 not emitted (or downgraded to RR15), and maintenance milestone not current
  - RR14 (22, `add`, `ADD_MISSING_SIDE`)
  - RR03 (30, `add`, `FOUNDATION_AFTER_SKIP`) — capped at `skill.policy.maxFoundationRecommendations`
  - RR04 (35, `add`, `MOBILITY_FOR_UNCONFIRMED_READINESS`) — max 1 per skill
  - RR05 (40, `note`, `ESTABLISH_EVIDENCE_SIDE_MISSING`)
  - RR06 (45, `note`, `READINESS_UNCONFIRMED`)
  - RR07 (50, `note`, `TECHNIQUE_UNCONFIRMED`)
  - RR15 (55, `note`, `PROTECTED_BY_OTHER_SKILL`) — when a `replace`/`remove` (not RR12) targets a protected exercise; RR02 then adds `main(E)` instead
  - RR08 (60, `add`, `MAINTAIN_ACHIEVED_SKILL`) — max 1 per skill when proficiency current and > `maintenanceStaleDays` since last qualifying log
  - RR09 (70, `note`, `REENTRY_AFTER_LAYOFF`) — when `assessment.placementBasis == 'stale_reentry'`
  - RR10 (80, `modify`, `REPOSITION_EARLIER_IN_SESSION`) — `placementHint == 'early_in_session'` main sits past 1-based position `skill.policy.repositionAfterPosition` (use exact index in `exercise_keys_in_order`, keeping `_other`!)
  - RR11 (90, `continue`, `ALREADY_IN_SPLIT`) — with `day_label` = first non-rest day (ascending `position`) containing it, and `next_checkpoint_key` = first unmet `advance_when.all` checkpoint, else first key of first unmet `any_of` group, else first unmet logged milestone checkpoint, else `null`. Replaces any `add` of the same main exercise.
- **Ordering:** `priority` asc, then stage order asc, then exercise order asc.
- **De-duplication:** same `(kind, exercise_key)` for `add`/`replace`/`modify`; same `(kind, exercise_key, reason_code)` for `note`.
- **Id:** `shortHash16('$skillKey|$kind|$exerciseKey|$reasonCode|${replacesExerciseKey ?? ''}')`.
- **Important:** Do NOT hardcode any skill key, stage key, or threshold. Read everything from `kb.skills[skillKey]` and `kb.recommendationRules`.

Check exact `expect` fields in all 8 `shared/test_vectors/skills/recommend.*.context_v1.json` files (33 cases). Note that `recommend.*.context_v1.json` passes `assessment` as a JSON map (partial assessment snapshot in some cases) — provide a clean `Assessment.fromJson(...)` or helper in `vector_runner.dart` if needed (do not break `Assessment.toJson()`).

---

## Task 4 — `recommendation_merger.dart`

Implement:
```dart
MergeResult mergeRecommendations(
  List<SkillRecommendationBundle> skills,
  MergePolicy policy, {
  List<DismissalRecord> dismissals = const [],
})
```
Follow `docs/skills/RULES.md` §§13 and 18.7 strictly:

1. **Protection:** A `replace` (target = `replacesExerciseKey`) or `remove` (target = `exerciseKey`) from skill `s` whose target is in **another** skill's `protectedExerciseKeys` becomes an informational `note` with `reason_code: 'PROTECTED_BY_OTHER_SKILL'` and `priority: 55`. `RESTRICTED_EXERCISE_IN_SPLIT` (RR12) is **exempt**.
2. **Continue folding:** Any `add` for an `exercise_key` that any skill reports as `continue` is folded into that `continue` (`skill_keys` unioned, no actionable card emitted).
3. **Replace subsumption:** An `add Y` is folded into any `replace -> Y` (`skill_keys` unioned into the replace card).
4. **Grouping:** Actionable items (`add`, `modify`, `replace`, `remove`) group by `(kind, exerciseKey, replacesExerciseKey ?? '')`.
   - Winner = lowest `priority`, tie by `skillKey` ascending, then input order.
   - `skillKeys` = sorted unique union; `reasonCodes` = unique codes with winner's first.
   - Non-winning prescriptions that differ go to `alternativePrescriptions`.
   - `id` = `shortHash16('$kind|$exerciseKey|${winner.reasonCode}|${replacesExerciseKey ?? ''}')` (NO `skillKey`).
   - `dismissalKey` = `shortHash16('$kind|$exerciseKey|${replacesExerciseKey ?? ''}')` (NO `skillKey`, NO `reasonCode`).
5. **Conflicting replacements** of the same `replacesExerciseKey`: keep winning card; move others to `deferred` with `deferredReason: 'CONFLICTING_REPLACEMENT'`.
6. **Dismissal (A2 2.4 / RULES §18.7):**
   - An `approved` decision NEVER hides a card.
   - A `dismissed` record hides an actionable card iff **all** hold:
     1. `d.dismissalKey == card.dismissalKey` (or legacy `policy.dismissedIds.contains(card.id)` if `dismissedIds` non-empty)
     2. `daysBetween(policy.asOf, d.decidedOn) < policy.dismissalDays` (and `d.decidedOn <= policy.asOf`)
     3. Every `sk` in `card.skillKeys` exists in `d.stageContext` AND equals the current `estimatedStageKey` of skill `sk`
     4. For every `sk` in `card.skillKeys`, the skill's current `activationId` is contained in `d.activationIds` (when `activationId`s are supplied)
   - Hidden cards are appended to `suppressedIds` (by `card.id`) and **free their slot** for the cap!
   - Notes dismiss by `shortHash16('note|$exerciseKey|$reasonCode')` (= their merged `id`) under the same validity rules.
7. **Cap:** Sort remaining actionable cards by `(priority, winnerSkillKey, winnerIndexInSkillList)`. First `policy.maxActionableCards` go to `cards`; remainder go to `deferred` with `deferredReason: 'CAP_EXCEEDED'`.
8. **Informational:** Notes group by `(kind, exerciseKey, reasonCode)`; `continue` groups by `(kind, exerciseKey)`; `skillKeys` sorted unique union; sorted by `(priority, exerciseKey, reasonCode)`; never capped.

Verify ALL 19 cases in `shared/test_vectors/skills/merge_recommendations.json`.

---

## Task 5 — `notification_planner.dart`

Implement pure-Dart milestone event & notification planning per **A2 2.5 / RULES §18.8**:

- `enum SkillMilestoneKind { firstAchievement, stageReached, proficiency, mastery, maintenanceLapse }` (wire names: `first_achievement`, `stage_reached`, `proficiency`, `mastery`, `maintenance_lapse`).
- Deterministic milestone event UUID helper:
  ```dart
  /// Deterministic UUID derived from `activationId|kind|key` so repeated/retried
  /// evaluations produce the exact same event id and cannot duplicate.
  String milestoneEventId({
    required String activationId,
    required String kind,
    required String key,
  })
  ```
  (Use SHA-256 over `'$activationId|$kind|$key'`, formatted as a valid lowercase RFC-4122-shaped UUID string `8-4-4-4-12` with version nibble `5` and variant `8/9/a/b` so Postgres `uuid` columns accept it without error!)
- Notification id helper (ids strictly in **8000–8999**, never colliding with reminders 1000–7999 or live workout 9000+):
  ```dart
  int milestoneNotificationId(String eventId) // 8000 + (first 8 hex of sha256(eventId) mod 1000)
  ```
- Output model `PlannedSkillMilestoneEvent`:
  - `eventId`, `activationId`, `skillKey`, `kind`, `stageKey?`, `key`, `silent` (bool), `shouldNotify` (bool), `notificationId` (int in 8000–8999), `title`, `body`, `payload` (`Map<String, dynamic>` including `'silent': silent`, `'milestone_key': key`, `'skill_key': skillKey`, `'route': 'skills'`).
- Planner function:
  ```dart
  List<PlannedSkillMilestoneEvent> planMilestoneEvents({
    required String activationId,
    required SkillDef skill,
    required Assessment current,
    required Assessment? baseline,
    required Set<String> existingEventIds,
    required String asOf,
    required String activationStartedOn,
    String? lastMaintenanceLogDate,
    bool isResume = false,
  })
  ```
  Rules (enforce strictly):
  1. Never emit for already-existing `eventId`s (append-only once-per-activation dedupe).
  2. Emit `first_achievement` (`key = 'first_achievement'`) when `current.milestones['first_achievement']?.state == 'current'`.
  3. Emit `stage_reached` (`key = stage.key`, `stageKey = stage.key`) for each stage whose `status` is `'verified'` or `'attested'` — **NEVER** for `unverified`/implied/skipped stages!
  4. Emit `proficiency` (`key = 'proficiency'`) when `current.milestones['proficiency']?.state == 'current'`.
  5. Emit `mastery` (`key = 'mastery'`) when `current.mastered == true` (NEVER label a first achievement as mastery!).
  6. Emit `maintenance_lapse` (`key = lastMaintenanceLogDate ?? activationStartedOn`) when `proficiency` is `'current'`, `skill.maintenance != null`, and `daysBetween(asOf, lastMaintenanceLogDate ?? activationStartedOn) > skill.policy.maintenanceStaleDays`. (New qualifying log after a lapse ends the episode; a subsequent lapse has a new date key and notifies again.)
  7. **Silent/notification rule:** `silent = isResume || wasSatisfiedInBaseline` (where baseline satisfied = `'current'` or `'historical_only'` for milestones, or `'verified'`/`'attested'` for stages). `shouldNotify = !silent` (and event id not in `existingEventIds`).
  8. No medical/diagnostic claims in notification wording; distinguish "verified", "self-confirmed", "first achievement", and "mastery".

---

## Task 6 — Exports, Vector Runner & Unit Tests

1. Update `application/lib/features/skills/engine/skills_engine.dart` to export:
   - `recommendation_models.dart`
   - `recommender.dart` (`recommend`)
   - `recommendation_merger.dart` (`mergeRecommendations`)
   - `notification_planner.dart`
2. Extend `application/test/skills/support/vector_runner.dart` with `runRecommendVectors(String repoRoot)` and `runMergeVectors(String repoRoot)` using existing `matchSubset(...)`. Also switch relative `../../../lib/...` imports in `vector_runner.dart` and `skills_engine_test.dart` to `package:shaktikram/features/skills/engine/skills_engine.dart` (keeps types unified with `flutter_test` and removes the 2 `avoid_relative_lib_imports` analyzer infos; keep `run_vectors_main.dart` plain-Dart compatible if desired or run via `flutter test`).
3. Update `application/test/skills/support/run_vectors_main.dart` to run assess + recommend + merge and exit non-zero on any failure.
4. Update `application/test/skills/skills_engine_test.dart`:
   - Remove the `hs_07_` exclusion after fixing Task 1.
   - Add tests running all C2.2 assess (contract + extension + synthetic), recommend (33 cases), and merge (19 cases) vectors = **334 total**.
   - Keep the assertion verifying `application/assets/skills/` contains no `synthetic_test` skill or `synth*`/`_*` key.
5. Add `application/test/skills/notification_planner_test.dart` covering:
   - Deterministic UUID format & stability
   - Notification id always in `8000..8999`
   - Baseline suppression (`current` and `historical_only` silent, never notify)
   - Resume suppression (`isResume: true` writes `silent: true`, never notifies)
   - Implied/skipped stages never emit `stage_reached`
   - Deleted-then-restored evidence with existing `eventId` does not re-emit/re-notify
   - Restarted skill (`new activationId`) emits fresh events
   - Maintenance lapse episode repeats only when `lastMaintenanceLogDate` changes
   - First achievement copy never says "mastered"

---

## Verification Commands (run from `F:\Projects\ShaktiKram`)

```powershell
python shared/skills_tools/validate_kb.py
python shared/skills_tools/validate_vectors.py
dart application/test/skills/support/run_vectors_main.dart F:\Projects\ShaktiKram
cd application
dart analyze lib/features/skills/engine test/skills
flutter test test/skills/skills_engine_test.dart test/skills/notification_planner_test.dart
```

## Expected Acceptance Criteria

- All 334 C2.2 vectors pass (or any genuine hand-derived vector discrepancy is explicitly documented with RULES citation — never weaken the engine to match a typo).
- `validate_kb.py` and `validate_vectors.py` PASS.
- `dart analyze` reports 0 errors/warnings on the assigned engine and test files.
- `flutter test` passes both test files.
- No files outside the Assigned Files list are modified.
- Leave `application/lib/features/intelligence/` and all other repo features untouched.
