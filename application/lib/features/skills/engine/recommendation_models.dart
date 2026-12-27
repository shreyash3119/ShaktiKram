import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'kb_models.dart';

String shortHash16(String payload) =>
    sha256.convert(utf8.encode(payload)).toString().substring(0, 16);

class SplitDayContext {
  SplitDayContext({
    required this.dayId,
    required this.label,
    required this.position,
    this.templateId,
    required this.isRest,
    List<String> exerciseKeysInOrder = const [],
    this.templateUseCount = 1,
  }) : exerciseKeysInOrder = List.unmodifiable(exerciseKeysInOrder);
  final String dayId;
  final String label;
  final int position;
  final String? templateId;
  final bool isRest;
  final List<String> exerciseKeysInOrder;
  final int templateUseCount;
  factory SplitDayContext.fromJson(Map<String, dynamic> j) => SplitDayContext(
    dayId: j['day_id'],
    label: j['label'],
    position: j['position'],
    templateId: j['template_id'],
    isRest: j['is_rest'],
    exerciseKeysInOrder:
        (j['exercise_keys_in_order'] as List? ?? const []).cast<String>(),
    templateUseCount: j['template_use_count'] ?? 1,
  );
  Map<String, dynamic> toJson() => {
    'day_id': dayId,
    'label': label,
    'position': position,
    'template_id': templateId,
    'is_rest': isRest,
    'exercise_keys_in_order': exerciseKeysInOrder,
    'template_use_count': templateUseCount,
  };
}

class RecommendContext {
  RecommendContext({
    List<SplitDayContext> splitDays = const [],
    List<String>? splitExerciseKeys,
    Set<String>? equipmentAvailable,
    Set<String> restrictedExerciseKeys = const {},
    Set<String> activeSkillKeys = const {},
    Set<String> protectedExerciseKeys = const {},
  }) : splitDays = List.unmodifiable(splitDays),
       splitExerciseKeys = List.unmodifiable(
         splitExerciseKeys ?? _splitKeys(splitDays),
       ),
       equipmentAvailable =
           equipmentAvailable == null
               ? null
               : Set.unmodifiable(equipmentAvailable),
       restrictedExerciseKeys = Set.unmodifiable(restrictedExerciseKeys),
       activeSkillKeys = Set.unmodifiable(activeSkillKeys),
       protectedExerciseKeys = Set.unmodifiable(protectedExerciseKeys);
  final List<SplitDayContext> splitDays;
  final List<String> splitExerciseKeys;
  final Set<String>? equipmentAvailable;
  final Set<String> restrictedExerciseKeys;
  final Set<String> activeSkillKeys;
  final Set<String> protectedExerciseKeys;
  factory RecommendContext.fromJson(Map<String, dynamic> j) => RecommendContext(
    splitDays: [
      for (final item in j['split_days'] ?? const [])
        SplitDayContext.fromJson(item),
    ],
    splitExerciseKeys:
        j['split_exercise_keys'] == null
            ? null
            : (j['split_exercise_keys'] as List? ?? const []).cast<String>(),
    equipmentAvailable:
        j['equipment_available'] == null
            ? null
            : (j['equipment_available'] as List? ?? const [])
                .cast<String>()
                .toSet(),
    restrictedExerciseKeys:
        (j['restricted_exercise_keys'] as List? ?? const [])
            .cast<String>()
            .toSet(),
    activeSkillKeys:
        (j['active_skill_keys'] as List? ?? const []).cast<String>().toSet(),
    protectedExerciseKeys:
        (j['protected_exercise_keys'] as List? ?? const [])
            .cast<String>()
            .toSet(),
  );
  Map<String, dynamic> toJson() => {
    'split_days': [for (final item in splitDays) item.toJson()],
    'split_exercise_keys': splitExerciseKeys,
    'equipment_available': equipmentAvailable?.toList(),
    'restricted_exercise_keys': restrictedExerciseKeys.toList(),
    'active_skill_keys': activeSkillKeys.toList(),
    'protected_exercise_keys': protectedExerciseKeys.toList(),
  };
}

class Recommendation {
  Recommendation({
    required this.id,
    required this.skillKey,
    required this.kind,
    required this.exerciseKey,
    this.replacesExerciseKey,
    List<String> resolvedExerciseKeys = const [],
    List<String> replacesResolvedKeys = const [],
    required this.reasonCode,
    required this.priority,
    this.text = '',
    this.dayLabel,
    this.nextCheckpointKey,
    Prescription? prescription,
    this.targetDayHint,
    this.stageKey,
  }) : prescription =
           prescription == null ? null : _FrozenPrescription(prescription),
       resolvedExerciseKeys = List.unmodifiable(resolvedExerciseKeys),
       replacesResolvedKeys = List.unmodifiable(replacesResolvedKeys);
  final String id;
  final String skillKey;
  final String kind;
  final String exerciseKey;
  final String? replacesExerciseKey;
  final List<String> resolvedExerciseKeys;
  final List<String> replacesResolvedKeys;
  final String reasonCode;
  final int priority;
  final String text;
  final String? dayLabel;
  final String? nextCheckpointKey;
  final Prescription? prescription;
  final String? targetDayHint;
  final String? stageKey;
  factory Recommendation.fromJson(Map<String, dynamic> j) => Recommendation(
    id: j['id'],
    skillKey: j['skill_key'],
    kind: j['kind'],
    exerciseKey: j['exercise_key'],
    replacesExerciseKey: j['replaces_exercise_key'],
    resolvedExerciseKeys:
        (j['resolved_exercise_keys'] as List? ?? const []).cast<String>(),
    replacesResolvedKeys:
        (j['replaces_resolved_keys'] as List? ?? const []).cast<String>(),
    reasonCode: j['reason_code'],
    priority: j['priority'],
    text: j['text'] ?? '',
    dayLabel: j['day_label'],
    nextCheckpointKey: j['next_checkpoint_key'],
    prescription:
        j['prescription'] == null
            ? null
            : Prescription.fromJson(j['prescription']),
    targetDayHint: j['target_day_hint'],
    stageKey: j['stage_key'],
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'skill_key': skillKey,
    'kind': kind,
    'exercise_key': exerciseKey,
    'replaces_exercise_key': replacesExerciseKey,
    'resolved_exercise_keys': resolvedExerciseKeys,
    'replaces_resolved_keys': replacesResolvedKeys,
    'reason_code': reasonCode,
    'priority': priority,
    'text': text,
    'day_label': dayLabel,
    'next_checkpoint_key': nextCheckpointKey,
    'prescription': prescription?.toJson(),
    'target_day_hint': targetDayHint,
    'stage_key': stageKey,
  };
}

class SkillRecommendationBundle {
  SkillRecommendationBundle({
    required this.skillKey,
    this.activationId,
    this.estimatedStageKey,
    Set<String> protectedExerciseKeys = const {},
    List<Recommendation> recommendations = const [],
  }) : protectedExerciseKeys = Set.unmodifiable(protectedExerciseKeys),
       recommendations = List.unmodifiable(recommendations);
  final String skillKey;
  final String? activationId;
  final String? estimatedStageKey;
  final Set<String> protectedExerciseKeys;
  final List<Recommendation> recommendations;
  factory SkillRecommendationBundle.fromJson(Map<String, dynamic> j) =>
      SkillRecommendationBundle(
        skillKey: j['skill_key'],
        activationId: j['activation_id'],
        estimatedStageKey: j['estimated_stage_key'],
        protectedExerciseKeys:
            (j['protected_exercise_keys'] as List? ?? const [])
                .cast<String>()
                .toSet(),
        recommendations: [
          for (final item in j['recommendations'] ?? const [])
            Recommendation.fromJson(item),
        ],
      );
  Map<String, dynamic> toJson() => {
    'skill_key': skillKey,
    'activation_id': activationId,
    'estimated_stage_key': estimatedStageKey,
    'protected_exercise_keys': protectedExerciseKeys.toList(),
    'recommendations': [for (final item in recommendations) item.toJson()],
  };
}

class DismissalRecord {
  DismissalRecord({
    required this.dismissalKey,
    required this.decision,
    required this.decidedOn,
    Set<String> activationIds = const {},
    Set<String> skillKeys = const {},
    List<String> reasonCodes = const [],
    Map<String, String> stageContext = const {},
  }) : activationIds = Set.unmodifiable(activationIds),
       skillKeys = Set.unmodifiable(skillKeys),
       reasonCodes = List.unmodifiable(reasonCodes),
       stageContext = Map.unmodifiable(stageContext);
  final String dismissalKey;
  final String decision;
  final String decidedOn;
  final Set<String> activationIds;
  final Set<String> skillKeys;
  final List<String> reasonCodes;
  final Map<String, String> stageContext;
  factory DismissalRecord.fromJson(Map<String, dynamic> j) => DismissalRecord(
    dismissalKey: j['dismissal_key'],
    decision: j['decision'],
    decidedOn: j['decided_on'],
    activationIds:
        (j['activation_ids'] as List? ?? const []).cast<String>().toSet(),
    skillKeys: (j['skill_keys'] as List? ?? const []).cast<String>().toSet(),
    reasonCodes: (j['reason_codes'] as List? ?? const []).cast<String>(),
    stageContext: Map<String, String>.from(j['stage_context'] ?? const {}),
  );
  Map<String, dynamic> toJson() => {
    'dismissal_key': dismissalKey,
    'decision': decision,
    'decided_on': decidedOn,
    'activation_ids': activationIds.toList(),
    'skill_keys': skillKeys.toList(),
    'reason_codes': reasonCodes,
    'stage_context': stageContext,
  };
}

class MergePolicy {
  MergePolicy({
    required this.asOf,
    this.maxActionableCards = 3,
    this.dismissalDays = 30,
    Set<String> dismissedIds = const {},
  }) : dismissedIds = Set.unmodifiable(dismissedIds);
  final String asOf;
  final int maxActionableCards;
  final int dismissalDays;
  final Set<String> dismissedIds;
  factory MergePolicy.fromJson(Map<String, dynamic> j) => MergePolicy(
    asOf: j['as_of'] ?? '',
    maxActionableCards: j['max_actionable_cards'] ?? 3,
    dismissalDays: j['dismissal_days'] ?? 30,
    dismissedIds:
        (j['dismissed_ids'] as List? ?? const []).cast<String>().toSet(),
  );
  Map<String, dynamic> toJson() => {
    'as_of': asOf,
    'max_actionable_cards': maxActionableCards,
    'dismissal_days': dismissalDays,
    'dismissed_ids': dismissedIds.toList(),
  };
}

class _FrozenPrescription extends Prescription {
  _FrozenPrescription(Prescription dose)
    : super(
        sets: dose.sets,
        reps: dose.reps == null ? null : List.unmodifiable(dose.reps!),
        holdS: dose.holdS == null ? null : List.unmodifiable(dose.holdS!),
        perSide: dose.perSide,
        restS: dose.restS,
        fatigueNote: dose.fatigueNote,
        status: dose.status,
      );
}

/// Preserves the contributing skill when serializing a non-winning dose.
class AlternativePrescription extends _FrozenPrescription {
  AlternativePrescription(this.skillKey, super.dose);
  final String skillKey;
  Map<String, dynamic> toAlternativeJson() => {
    'skill_key': skillKey,
    'prescription': toJson(),
  };
}

class MergedRecommendation {
  MergedRecommendation({
    required this.id,
    required this.dismissalKey,
    required this.kind,
    required this.exerciseKey,
    this.replacesExerciseKey,
    List<String> resolvedExerciseKeys = const [],
    List<String> replacesResolvedKeys = const [],
    required this.reasonCode,
    required this.priority,
    this.text = '',
    this.dayLabel,
    this.nextCheckpointKey,
    Prescription? prescription,
    List<String> reasonCodes = const [],
    List<String> skillKeys = const [],
    List<Prescription> alternativePrescriptions = const [],
    this.deferredReason,
  }) : prescription =
           prescription == null ? null : _FrozenPrescription(prescription),
       resolvedExerciseKeys = List.unmodifiable(resolvedExerciseKeys),
       replacesResolvedKeys = List.unmodifiable(replacesResolvedKeys),
       reasonCodes = List.unmodifiable(reasonCodes),
       skillKeys = List.unmodifiable(skillKeys),
       alternativePrescriptions = List.unmodifiable(
         alternativePrescriptions.map(
           (p) => p is _FrozenPrescription ? p : _FrozenPrescription(p),
         ),
       );
  final String id;
  final String dismissalKey;
  final String kind;
  final String exerciseKey;
  final String? replacesExerciseKey;
  final List<String> resolvedExerciseKeys;
  final List<String> replacesResolvedKeys;
  final String reasonCode;
  final int priority;
  final String text;
  final String? dayLabel;
  final String? nextCheckpointKey;
  final Prescription? prescription;
  final List<String> reasonCodes;
  final List<String> skillKeys;
  final List<Prescription> alternativePrescriptions;
  final String? deferredReason;
  factory MergedRecommendation.fromJson(Map<String, dynamic> j) =>
      MergedRecommendation(
        id: j['id'],
        dismissalKey: j['dismissal_key'],
        kind: j['kind'],
        exerciseKey: j['exercise_key'],
        replacesExerciseKey: j['replaces_exercise_key'],
        resolvedExerciseKeys:
            (j['resolved_exercise_keys'] as List? ?? const []).cast<String>(),
        replacesResolvedKeys:
            (j['replaces_resolved_keys'] as List? ?? const []).cast<String>(),
        reasonCode: j['reason_code'],
        priority: j['priority'],
        text: j['text'] ?? '',
        dayLabel: j['day_label'],
        nextCheckpointKey: j['next_checkpoint_key'],
        prescription:
            j['prescription'] == null
                ? null
                : Prescription.fromJson(j['prescription']),
        reasonCodes: (j['reason_codes'] as List? ?? const []).cast<String>(),
        skillKeys: (j['skill_keys'] as List? ?? const []).cast<String>(),
        alternativePrescriptions: [
          for (final item in j['alternative_prescriptions'] ?? const [])
            item['prescription'] == null
                ? Prescription.fromJson(item)
                : AlternativePrescription(
                  item['skill_key'],
                  Prescription.fromJson(item['prescription']),
                ),
        ],
        deferredReason: j['deferred_reason'],
      );
  Map<String, dynamic> toJson() => {
    'id': id,
    'dismissal_key': dismissalKey,
    'kind': kind,
    'exercise_key': exerciseKey,
    'replaces_exercise_key': replacesExerciseKey,
    'resolved_exercise_keys': resolvedExerciseKeys,
    'replaces_resolved_keys': replacesResolvedKeys,
    'reason_code': reasonCode,
    'priority': priority,
    'text': text,
    'day_label': dayLabel,
    'next_checkpoint_key': nextCheckpointKey,
    'prescription': prescription?.toJson(),
    'reason_codes': reasonCodes,
    'skill_keys': skillKeys,
    'alternative_prescriptions': [
      for (final item in alternativePrescriptions)
        item is AlternativePrescription
            ? item.toAlternativeJson()
            : item.toJson(),
    ],
    'deferred_reason': deferredReason,
  };
}

class MergeResult {
  MergeResult({
    List<MergedRecommendation> cards = const [],
    List<MergedRecommendation> informational = const [],
    List<MergedRecommendation> deferred = const [],
    List<String> suppressedIds = const [],
  }) : cards = List.unmodifiable(cards),
       informational = List.unmodifiable(informational),
       deferred = List.unmodifiable(deferred),
       suppressedIds = List.unmodifiable(suppressedIds);
  final List<MergedRecommendation> cards;
  final List<MergedRecommendation> informational;
  final List<MergedRecommendation> deferred;
  final List<String> suppressedIds;
  factory MergeResult.fromJson(Map<String, dynamic> j) => MergeResult(
    cards: [
      for (final item in j['cards'] ?? const [])
        MergedRecommendation.fromJson(item),
    ],
    informational: [
      for (final item in j['informational'] ?? const [])
        MergedRecommendation.fromJson(item),
    ],
    deferred: [
      for (final item in j['deferred'] ?? const [])
        MergedRecommendation.fromJson(item),
    ],
    suppressedIds: (j['suppressed_ids'] as List? ?? const []).cast<String>(),
  );
  Map<String, dynamic> toJson() => {
    'cards': [for (final item in cards) item.toJson()],
    'informational': [for (final item in informational) item.toJson()],
    'deferred': [for (final item in deferred) item.toJson()],
    'suppressed_ids': suppressedIds,
  };
}

Iterable<String> _splitKeys(List<SplitDayContext> days) {
  final ordered =
      days.where((d) => !d.isRest).toList()
        ..sort((a, b) => a.position.compareTo(b.position));
  return ordered.expand((d) => d.exerciseKeysInOrder).toSet();
}
