import '../../training/data/exercise_type.dart' as app_ex;
import '../../training/data/training_models.dart';
import '../engine/skills_engine.dart';
import 'skill_models.dart';

/// Maps KB `exercise_key` slugs to the owner's live `exercises` rows without fuzzy matching or silent creation.
///
/// Resolution order (Contract section 7, A1 Q1/Q7/Q9):
/// 1. Built-in catalogue stable ID: `md5('catalogue:exercise:' || key)::uuid` (if that row exists and is live)
/// 2. Exact case-insensitive name or alias match among live exercises of the SAME effective [app_ex.ExerciseType]
/// 3. Owner-confirmed `skill_exercise_links` row (skill-specific first, then global `skill_key == null`)
/// 4. Else `unmapped` (the UI asks the owner once to link, create, or skip).
class ExerciseMapper {
  ExerciseMapper({
    required this.kb,
    required List<Exercise> exercises,
    required List<SkillExerciseLink> links,
    Map<String, app_ex.ExerciseType>? effectiveTypes,
  }) : _exercisesById = {for (final e in exercises) if (!e.isInactive) e.id: e},
       _links = links,
       _effectiveTypes = effectiveTypes ?? const {};

  final KnowledgeBase kb;
  final Map<String, Exercise> _exercisesById;
  final List<SkillExerciseLink> _links;

  /// Effective logging type per exercise id (after `inferBodyweight`). Falls back to stored `exercise.exerciseType`.
  final Map<String, app_ex.ExerciseType> _effectiveTypes;

  app_ex.ExerciseType _typeOf(Exercise e) => _effectiveTypes[e.id] ?? e.exerciseType;

  /// Resolves one KB [exerciseKey] (optionally scoped to [skillKey]).
  ExerciseMappingResult resolve(String exerciseKey, {String? skillKey}) {
    if (exerciseKey.startsWith('_')) {
      return ExerciseMappingResult(
        exerciseKey: exerciseKey,
        source: ExerciseMappingSource.unmapped,
      );
    }
    final def = kb.exercise(exerciseKey);

    // 1. Catalogue stable ID
    final catId = catalogueExerciseUuid(exerciseKey);
    final catEx = _exercisesById[catId];
    if (catEx != null) {
      return ExerciseMappingResult(
        exerciseKey: exerciseKey,
        source: ExerciseMappingSource.catalogueId,
        exerciseId: catEx.id,
        exerciseName: catEx.name,
        effectiveType: _typeOf(catEx),
        expectedType: def?.type,
      );
    }

    // 2. Exact case-insensitive name or alias match of the SAME effective exercise type
    if (def != null) {
      final names = {
        def.name.trim().toLowerCase(),
        for (final a in def.aliases) a.trim().toLowerCase(),
      };
      final expectedWire = exerciseTypeName(def.type);
      final matches = _exercisesById.values.where((e) {
        final t = _typeOf(e);
        return t.wire == expectedWire && names.contains(e.name.trim().toLowerCase());
      }).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
      if (matches.isNotEmpty) {
        final m = matches.first;
        return ExerciseMappingResult(
          exerciseKey: exerciseKey,
          source: ExerciseMappingSource.exactNameOrAlias,
          exerciseId: m.id,
          exerciseName: m.name,
          effectiveType: _typeOf(m),
          expectedType: def.type,
        );
      }
    }

    // 3. Owner-confirmed skill_exercise_links (skill-specific first, then global)
    SkillExerciseLink? link;
    if (skillKey != null) {
      for (final l in _links) {
        if (l.skillKey == skillKey && l.exerciseKey == exerciseKey) {
          link = l;
          break;
        }
      }
    }
    if (link == null) {
      for (final l in _links) {
        if (l.skillKey == null && l.exerciseKey == exerciseKey) {
          link = l;
          break;
        }
      }
    }
    if (link != null) {
      final ex = _exercisesById[link.exerciseId];
      if (ex != null) {
        return ExerciseMappingResult(
          exerciseKey: exerciseKey,
          source: ExerciseMappingSource.userLink,
          exerciseId: ex.id,
          exerciseName: ex.name,
          effectiveType: _typeOf(ex),
          expectedType: def?.type,
        );
      }
    }

    // 4. Unmapped
    return ExerciseMappingResult(
      exerciseKey: exerciseKey,
      source: ExerciseMappingSource.unmapped,
      expectedType: def?.type,
    );
  }

  /// Reverse lookup: maps a live `exercise_id` back to the KB `exercise_key` AS MAPPED (side keys stay `*_left`/`*_right`),
  /// or `"_other"` if unmapped (A2 1.5). Deterministic ordering when multiple keys share one row: exact key/link priority.
  Map<String, String> buildExerciseIdToKbKey({String? skillKey}) {
    final out = <String, String>{};
    final keys = kb.exercises.keys.toList()..sort();
    for (final k in keys) {
      final r = resolve(k, skillKey: skillKey);
      if (r.exerciseId != null && !out.containsKey(r.exerciseId!)) {
        out[r.exerciseId!] = k;
      }
    }
    return out;
  }

  /// Reverse lookup returning ALL KB exercise keys mapped to each `exercise_id`.
  Map<String, List<String>> buildExerciseIdToAllKbKeys({String? skillKey}) {
    final out = <String, List<String>>{};
    final keys = kb.exercises.keys.toList()..sort();
    for (final k in keys) {
      final r = resolve(k, skillKey: skillKey);
      if (r.exerciseId != null) {
        out.putIfAbsent(r.exerciseId!, () => []).add(k);
      }
    }
    return out;
  }

  /// Resolves a parent KB exercise key to the exact exercise row IDs to add to a template:
  /// unilateral parent keys expand to `[leftId, rightId]` (A1 Q1); bilateral keys return `[id]`.
  List<String> resolveToExerciseIdsForTemplate(String exerciseKey, {String? skillKey}) {
    final def = kb.exercise(exerciseKey);
    if (def != null && def.leftKey != null && def.rightKey != null) {
      final l = resolve(def.leftKey!, skillKey: skillKey).exerciseId;
      final r = resolve(def.rightKey!, skillKey: skillKey).exerciseId;
      return [if (l != null) l, if (r != null) r];
    }
    final single = resolve(exerciseKey, skillKey: skillKey).exerciseId;
    return [if (single != null) single];
  }

  /// Returns all KB exercise keys required by [skill] (checkpoints + maintenance + stage exercises).
  Set<String> keysUsedBySkill(SkillDef skill) => {
    ...skill.checkpointExerciseKeys,
    if (skill.maintenance != null) skill.maintenance!.exerciseKey,
    for (final s in skill.stages)
      for (final e in s.exercises) e.exerciseKey,
  };

  /// Near-match suggestions (for UI linking prompts only — NEVER auto-linked!).
  /// Flags live exercises whose normalized singular/plural name matches a KB exercise.
  List<Exercise> suggestedCandidates(String exerciseKey) {
    final def = kb.exercise(exerciseKey);
    if (def == null) return const [];
    String norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    String stem(String s) => s.endsWith('s') && s.length > 3 ? s.substring(0, s.length - 1) : s;
    final targets = {
      stem(norm(def.name)),
      for (final a in def.aliases) stem(norm(a)),
      stem(norm(exerciseKey.replaceAll('_', ' '))),
    };
    return [
      for (final e in _exercisesById.values)
        if (targets.contains(stem(norm(e.name)))) e,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Computes mapping results, unmapped keys, and O6 type mismatches for a skill.
  ({
    Map<String, ExerciseMappingResult> mappings,
    List<String> unmappedKeys,
    List<TypeMismatchInfo> typeMismatches,
  }) inspectSkill(SkillDef skill) {
    final keys = keysUsedBySkill(skill).toList()..sort();
    final mappings = <String, ExerciseMappingResult>{};
    final unmapped = <String>[];
    final mismatches = <TypeMismatchInfo>[];
    for (final k in keys) {
      final res = resolve(k, skillKey: skill.key);
      mappings[k] = res;
      if (!res.isMapped) {
        unmapped.add(k);
      } else if (res.hasTypeMismatch) {
        mismatches.add(TypeMismatchInfo(
          exerciseKey: k,
          exerciseId: res.exerciseId!,
          exerciseName: res.exerciseName ?? k,
          currentType: res.effectiveType!,
          requiredType: toAppExerciseType(res.expectedType!),
        ));
      }
    }
    return (mappings: mappings, unmappedKeys: unmapped, typeMismatches: mismatches);
  }
}
