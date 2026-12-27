import '../../../core/db/local_store.dart';
import '../../lifestyle/data/lifestyle_repository.dart';
import '../../training/data/exercise_type.dart' as app_ex;
import '../../training/data/training_metrics.dart';
import '../../training/data/training_repository.dart';
import '../engine/skills_engine.dart';
import 'exercise_mapper.dart';
import 'skills_engine_ports.dart';
import 'skills_repository.dart';

/// Builds pure-Dart engine inputs (`AssessInput`, `SkillRecommendContextInput`) from SKX's local offline store.
/// Never writes anything, never hits the network, and reuses `TrainingRepository` & `LifestyleRepository`.
class SkillsInputAdapter {
  SkillsInputAdapter({
    required this.store,
    required this.trainingRepo,
    required this.lifestyleRepo,
    required this.skillsRepo,
  });

  final LocalStore store;
  final TrainingRepository trainingRepo;
  final LifestyleRepository lifestyleRepo;
  final SkillsRepository skillsRepo;

  /// Builds an [ExerciseMapper] with effective logging types (`inferBodyweight` applied via `completedLog()`).
  Future<ExerciseMapper> buildMapper(KnowledgeBase kb, {String? skillKey}) async {
    final exercises = await trainingRepo.exercises();
    final logs = await trainingRepo.completedLog();
    final links = await skillsRepo.exerciseLinks(skillKey: skillKey);

    // Derive effective exercise_type per exercise matching TrainingRepository.completedLog() (`inferBodyweight`).
    final effectiveTypes = <String, app_ex.ExerciseType>{};
    for (final l in logs) {
      effectiveTypes[l.exerciseId] = l.type;
    }
    return ExerciseMapper(
      kb: kb,
      exercises: exercises,
      links: links,
      effectiveTypes: effectiveTypes,
    );
  }

  /// Builds dated ascending `bodyweight_series` from `body_measurements` weight rows,
  /// honoring append-only `corrects:<id>` replacements (never guesses missing historical bodyweight).
  Future<List<BodyweightEntry>> loadBodyweightSeries({required String asOf}) async {
    final all = await lifestyleRepo.measurements(type: 'weight', limit: 10000);
    final superseded = <String>{
      for (final m in all)
        if (m.correctsId != null) m.correctsId!,
    };
    final live = all
        .where((m) => !superseded.contains(m.id) && m.value.isFinite && m.value > 0 && m.localDate.compareTo(asOf) <= 0)
        .toList()
      ..sort((a, b) {
        final d = a.localDate.compareTo(b.localDate);
        if (d != 0) return d;
        final at = a.occurredAt?.millisecondsSinceEpoch ?? 0;
        final bt = b.occurredAt?.millisecondsSinceEpoch ?? 0;
        return at.compareTo(bt);
      });
    return [for (final m in live) BodyweightEntry(localDate: m.localDate, kg: m.value)];
  }

  /// Builds [AssessInput] for one skill from completed working sets, dated bodyweight series,
  /// attestations, and owner overrides. Missing fields remain `null` (never coerced to 0).
  Future<AssessInput> buildAssessInput({
    required KnowledgeBase kb,
    required String skillKey,
    required String asOf,
    String? activationId,
    ExerciseMapper? mapper,
    List<ExerciseLog>? preloadedLog,
    List<BodyweightEntry>? preloadedBodyweight,
  }) async {
    final m = mapper ?? await buildMapper(kb, skillKey: skillKey);
    final logs = preloadedLog ?? await trainingRepo.completedLog();
    final bw = preloadedBodyweight ?? await loadBodyweightSeries(asOf: asOf);
    final idToKeys = m.buildExerciseIdToAllKbKeys(skillKey: skillKey);

    // Group sessions per KB exercise_key.
    final byKey = <String, ({String type, Map<String, SessionEntry> sessions})>{};
    for (final log in logs) {
      final kbKeys = idToKeys[log.exerciseId];
      if (kbKeys == null || kbKeys.isEmpty) continue;
      for (final key in kbKeys) {
        final bucket = byKey.putIfAbsent(
          key,
          () => (type: log.type.wire, sessions: <String, SessionEntry>{}),
        );
        final sets = [
          for (final s in log.sets)
            SetEntry(
              setId: s.id,
              setType: s.setType,
              completed: s.completed,
              reps: s.reps,
              weightKg: s.weightKg,
              durationS: s.durationSeconds,
              rpe: s.rpe,
              rir: s.rir,
            ),
        ];
        final existing = bucket.sessions[log.sessionId];
        if (existing == null) {
          bucket.sessions[log.sessionId] = SessionEntry(
            sessionId: log.sessionId,
            localDate: log.localDate,
            sets: sets,
          );
        } else {
          bucket.sessions[log.sessionId] = SessionEntry(
            sessionId: existing.sessionId,
            localDate: existing.localDate,
            sets: [...existing.sets, ...sets],
          );
        }
      }
    }

    final history = [
      for (final e in byKey.entries)
        HistoryEntry(
          exerciseKey: e.key,
          type: e.value.type,
          sessions: e.value.sessions.values.toList()
            ..sort((a, b) {
              final d = a.localDate.compareTo(b.localDate);
              return d != 0 ? d : a.sessionId.compareTo(b.sessionId);
            }),
        ),
    ]..sort((a, b) => a.exerciseKey.compareTo(b.exerciseKey));

    final attestations = activationId == null
        ? const <Attestation>[]
        : await skillsRepo.attestationsFor(activationId);
    final overrides = activationId == null
        ? const <OverrideEntry>[]
        : await skillsRepo.overridesFor(activationId);

    return AssessInput(
      asOf: asOf,
      bodyweightSeries: bw,
      history: history,
      attestations: attestations,
      overrides: overrides,
    );
  }

  /// Derives available equipment keys per O9: all equipment except items whose latest status event is `unavailable`.
  Future<Set<String>> availableEquipmentKeys() async {
    final equipment = await trainingRepo.equipment();
    final events = await store.list('equipment_status_events');
    final latestStatus = <String, ({String at, String status})>{};
    for (final ev in events) {
      final eqId = ev['equipment_id'] as String?;
      final status = ev['status'] as String?;
      final at = (ev['occurred_at'] as String?) ?? '';
      if (eqId == null || status == null) continue;
      final cur = latestStatus[eqId];
      if (cur == null || at.compareTo(cur.at) >= 0) {
        latestStatus[eqId] = (at: at, status: status);
      }
    }
    return {
      for (final eq in equipment)
        if (latestStatus[eq.id]?.status != 'unavailable') eq.key,
    };
  }

  /// Derives restricted KB exercise keys from active `exercise_restrictions` (`avoid` or `caution`).
  Future<Set<String>> restrictedExerciseKeys(
    KnowledgeBase kb, {
    required String asOf,
    required ExerciseMapper mapper,
  }) async {
    final restrictions = await lifestyleRepo.restrictions(onDate: asOf);
    final idToKeys = mapper.buildExerciseIdToAllKbKeys();
    final out = <String>{};
    for (final r in restrictions) {
      if (r.exerciseId == null) continue;
      if (r.kind != 'avoid' && r.kind != 'caution') continue;
      final mapped = idToKeys[r.exerciseId!];
      if (mapped != null) out.addAll(mapped);
    }
    return out;
  }

  /// Builds split context (`split_days` with mapped KB keys AS MAPPED + `"_other"` placeholder for unmapped rows,
  /// preserving exact template positions for RR10) plus equipment/restrictions/protected sets.
  Future<SkillRecommendContextInput> buildRecommendContext({
    required KnowledgeBase kb,
    required String skillKey,
    required String asOf,
    required ExerciseMapper mapper,
    required Set<String> activeSkillKeys,
    required Set<String> protectedExerciseKeys,
  }) async {
    final activeSplit = await trainingRepo.activeSplit();
    final idToKey = mapper.buildExerciseIdToKbKey(skillKey: skillKey);
    final splitDays = <SkillSplitDayInput>[];
    final orderedUnion = <String>[];
    final seenUnion = <String>{};

    if (activeSplit != null) {
      final useCounts = <String, int>{};
      for (final d in activeSplit.days) {
        if (!d.isRest && d.templateId != null) {
          useCounts[d.templateId!] = (useCounts[d.templateId!] ?? 0) + 1;
        }
      }
      final sortedDays = [...activeSplit.days]..sort((a, b) => a.position.compareTo(b.position));
      for (final day in sortedDays) {
        final keysInOrder = <String>[];
        if (!day.isRest && day.templateId != null) {
          final currentVersion = await trainingRepo.currentVersionOfTemplate(day.templateId!);
          if (currentVersion != null) {
            final lines = await trainingRepo.templateExercises(currentVersion.id);
            for (final line in lines) {
              final mappedKey = idToKey[line.exerciseId] ?? '_other';
              keysInOrder.add(mappedKey);
              if (mappedKey != '_other' && seenUnion.add(mappedKey)) {
                orderedUnion.add(mappedKey);
              }
            }
          }
        }
        splitDays.add(SkillSplitDayInput(
          dayId: day.id,
          label: day.label,
          position: day.position,
          templateId: day.templateId,
          isRest: day.isRest,
          exerciseKeysInOrder: keysInOrder,
          templateUseCount: day.templateId == null ? 1 : (useCounts[day.templateId!] ?? 1),
        ));
      }
    }

    final equip = await availableEquipmentKeys();
    final restricted = await restrictedExerciseKeys(kb, asOf: asOf, mapper: mapper);

    return SkillRecommendContextInput(
      splitDays: splitDays,
      splitExerciseKeys: orderedUnion,
      equipmentAvailable: equip.isEmpty ? null : equip,
      restrictedExerciseKeys: restricted,
      activeSkillKeys: activeSkillKeys,
      protectedExerciseKeys: protectedExerciseKeys,
    );
  }

  /// Exercises protected by ONE skill at its current estimated stage (`main`, `support`, `foundation`,
  /// including side variants). Passed into `SkillRecommendationBundle.protectedExerciseKeys` for cross-skill merge.
  static Set<String> ownProtectedExercises({
    required KnowledgeBase kb,
    required String skillKey,
    required Assessment assessment,
  }) {
    final out = <String>{};
    final skill = kb.skill(skillKey);
    final stage = skill?.stage(assessment.estimatedStageKey);
    if (stage == null) return out;
    for (final ex in stage.exercises) {
      if (ex.role == 'main' || ex.role == 'support' || ex.role == 'foundation') {
        out.add(ex.exerciseKey);
        final def = kb.exercise(ex.exerciseKey);
        if (def?.leftKey != null) out.add(def!.leftKey!);
        if (def?.rightKey != null) out.add(def!.rightKey!);
      }
    }
    return out;
  }

  /// Protected exercises for a skill: `main`, `support`, and `foundation` exercises at the current estimated stage
  /// of every OTHER active skill (RULES 12 / 13 / A1 2.5). Passed into `RecommendContext.protectedExerciseKeys`.
  static Set<String> protectedExercisesFor({
    required KnowledgeBase kb,
    required String targetSkillKey,
    required Map<String, Assessment> assessmentsBySkill,
  }) {
    final out = <String>{};
    for (final entry in assessmentsBySkill.entries) {
      if (entry.key == targetSkillKey) continue;
      out.addAll(ownProtectedExercises(
        kb: kb,
        skillKey: entry.key,
        assessment: entry.value,
      ));
    }
    return out;
  }

  /// Finds the most recent qualifying `local_date` (<= `asOf`) for the skill's maintenance exercise, or null.
  Future<String?> lastMaintenanceLogDate({
    required SkillDef skill,
    required ExerciseMapper mapper,
    required String asOf,
    List<ExerciseLog>? preloadedLog,
  }) async {
    final maintKey = skill.maintenance?.exerciseKey;
    if (maintKey == null) return null;
    final ids = mapper.resolveToExerciseIdsForTemplate(maintKey, skillKey: skill.key).toSet();
    final directId = mapper.resolve(maintKey, skillKey: skill.key).exerciseId;
    if (directId != null) ids.add(directId);
    if (ids.isEmpty) return null;

    final logs = preloadedLog ?? await trainingRepo.completedLog();
    String? latest;
    for (final log in logs) {
      if (!ids.contains(log.exerciseId)) continue;
      if (log.localDate.compareTo(asOf) > 0) continue;
      if (latest == null || log.localDate.compareTo(latest) > 0) {
        latest = log.localDate;
      }
    }
    return latest;
  }
}
