import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../training/data/exercise_type.dart' as app_ex;
import '../engine/skills_engine.dart';

/// Matches Postgres `md5('catalogue:exercise:' || key)::uuid` (used in seed_exercise_catalogue.sql and seed_skills_exercises.sql).
String catalogueExerciseUuid(String exerciseKey) {
  final hex = md5.convert(utf8.encode('catalogue:exercise:$exerciseKey')).toString();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
}

/// Formats a KB [Prescription] as template notes text for hold-based exercises (O4: never encode seconds as reps).
String? formatPrescriptionNotes(Prescription p) {
  final parts = <String>[];
  if (p.holdS != null && p.holdS!.isNotEmpty) {
    final range = p.holdS!.length == 2 && p.holdS![0] != p.holdS![1]
        ? '${p.holdS![0]}-${p.holdS![1]} s'
        : '${p.holdS![0]} s';
    parts.add('Target: ${p.sets} x $range hold${p.perSide ? ' per side' : ''}');
  } else if (p.perSide && p.reps != null && p.reps!.isNotEmpty) {
    final range = p.reps!.length == 2 && p.reps![0] != p.reps![1]
        ? '${p.reps![0]}-${p.reps![1]} reps'
        : '${p.reps![0]} reps';
    parts.add('Target: ${p.sets} x $range per side');
  }
  if (p.fatigueNote != null && p.fatigueNote!.trim().isNotEmpty) {
    parts.add(p.fatigueNote!.trim());
  }
  return parts.isEmpty ? null : parts.join('. ');
}

/// Converts the app's wire/enum [ExerciseType] to the engine's [ExerciseType].
ExerciseType toEngineExerciseType(app_ex.ExerciseType t) => parseExerciseType(t.wire);

/// Converts the engine's [ExerciseType] to the app's [app_ex.ExerciseType].
app_ex.ExerciseType toAppExerciseType(ExerciseType t) => app_ex.ExerciseType.fromWire(exerciseTypeName(t));

/// Lifecycle state of one started skill (`skill_activations` table).
class SkillActivation {
  const SkillActivation({
    required this.id,
    required this.skillKey,
    required this.status,
    required this.startedOn,
    required this.kbVersion,
    required this.baseline,
    this.notes,
  });

  final String id;
  final String skillKey;

  /// `active` | `paused` | `stopped` | `mastered`
  final String status;
  final String startedOn;
  final String kbVersion;
  final Map<String, dynamic> baseline;
  final String? notes;

  bool get isActive => status == 'active';
  bool get isPaused => status == 'paused';
  bool get isStopped => status == 'stopped';
  bool get isMastered => status == 'mastered';

  /// Skills that are actively tracked (evaluated, written, notified).
  bool get isTracked => status == 'active' || status == 'mastered';

  factory SkillActivation.fromRecord(Map<String, dynamic> r) => SkillActivation(
    id: r['id'] as String,
    skillKey: r['skill_key'] as String,
    status: (r['status'] as String?) ?? 'active',
    startedOn: (r['started_on'] as String?) ?? '',
    kbVersion: (r['kb_version'] as String?) ?? '',
    baseline: r['baseline'] is Map ? Map<String, dynamic>.from(r['baseline'] as Map) : const {},
    notes: r['notes'] as String?,
  );
}

/// One row from `skill_events` (append-only).
class SkillEvent {
  const SkillEvent({
    required this.id,
    required this.activationId,
    required this.kind,
    required this.payload,
    required this.occurredAt,
    required this.localDate,
    required this.tzOffsetMinutes,
    this.stageKey,
    this.checkpointKey,
  });

  final String id;
  final String activationId;

  /// `attested` | `override` | `milestone` | `recommendation_decision`
  final String kind;
  final String? stageKey;
  final String? checkpointKey;
  final Map<String, dynamic> payload;
  final String occurredAt;
  final String localDate;
  final int tzOffsetMinutes;

  factory SkillEvent.fromRecord(Map<String, dynamic> r) => SkillEvent(
    id: r['id'] as String,
    activationId: r['activation_id'] as String,
    kind: (r['kind'] as String?) ?? '',
    stageKey: r['stage_key'] as String?,
    checkpointKey: r['checkpoint_key'] as String?,
    payload: r['payload'] is Map ? Map<String, dynamic>.from(r['payload'] as Map) : const {},
    occurredAt: (r['occurred_at'] as String?) ?? '',
    localDate: (r['local_date'] as String?) ?? '',
    tzOffsetMinutes: (r['tz_offset_minutes'] as num?)?.toInt() ?? 0,
  );
}

/// One owner-confirmed mapping from `skill_exercise_links`.
class SkillExerciseLink {
  const SkillExerciseLink({
    required this.id,
    required this.exerciseKey,
    required this.exerciseId,
    this.skillKey,
  });

  final String id;
  final String? skillKey;
  final String exerciseKey;
  final String exerciseId;

  factory SkillExerciseLink.fromRecord(Map<String, dynamic> r) => SkillExerciseLink(
    id: r['id'] as String,
    skillKey: r['skill_key'] as String?,
    exerciseKey: r['exercise_key'] as String,
    exerciseId: r['exercise_id'] as String,
  );
}

enum ExerciseMappingSource { catalogueId, exactNameOrAlias, userLink, unmapped }

/// Resolution result for a KB `exercise_key`.
class ExerciseMappingResult {
  const ExerciseMappingResult({
    required this.exerciseKey,
    required this.source,
    this.exerciseId,
    this.exerciseName,
    this.effectiveType,
    this.expectedType,
  });

  final String exerciseKey;
  final ExerciseMappingSource source;
  final String? exerciseId;
  final String? exerciseName;
  final app_ex.ExerciseType? effectiveType;
  final ExerciseType? expectedType;

  bool get isMapped => exerciseId != null;
  bool get hasTypeMismatch =>
      effectiveType != null &&
      expectedType != null &&
      effectiveType!.wire != exerciseTypeName(expectedType!);
}

/// Actionable prompt for O6: an exercise's effective logging type differs from what the KB requires.
class TypeMismatchInfo {
  const TypeMismatchInfo({
    required this.exerciseKey,
    required this.exerciseId,
    required this.exerciseName,
    required this.currentType,
    required this.requiredType,
  });

  final String exerciseKey;
  final String exerciseId;
  final String exerciseName;
  final app_ex.ExerciseType currentType;
  final app_ex.ExerciseType requiredType;
}

/// Full read-only backend view of one tracked skill for Claude A's UI.
class SkillSnapshot {
  const SkillSnapshot({
    required this.skill,
    required this.activation,
    required this.assessment,
    required this.unmappedKeys,
    required this.typeMismatches,
    required this.mappings,
    required this.events,
    this.lastMaintenanceLogDate,
    this.kbVersionChanged = false,
  });

  final SkillDef skill;
  final SkillActivation activation;
  final Assessment assessment;
  final List<String> unmappedKeys;
  final List<TypeMismatchInfo> typeMismatches;
  final Map<String, ExerciseMappingResult> mappings;
  final List<SkillEvent> events;
  final String? lastMaintenanceLogDate;
  final bool kbVersionChanged;
}
