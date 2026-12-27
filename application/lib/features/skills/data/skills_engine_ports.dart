// Thin adapters binding the Skills data/lifecycle/sync layer to the pure-Dart engine
// (`recommender.dart`, `recommendation_merger.dart`, `notification_planner.dart`).
// All algorithmic rules, hashing, dismissal validation, and milestone planning live strictly
// in `engine/` — zero duplicate logic or placeholder fallbacks here.
import '../engine/skills_engine.dart';
import '../engine/skills_engine.dart' as engine show recommend;

/// Pure context passed to the recommendation engine (RULES 12).
class SkillSplitDayInput {
  const SkillSplitDayInput({
    required this.dayId,
    required this.label,
    required this.position,
    required this.isRest,
    required this.exerciseKeysInOrder,
    this.templateId,
    this.templateUseCount = 1,
  });

  final String dayId;
  final String label;
  final int position;
  final String? templateId;
  final bool isRest;

  /// Mapped KB exercise keys AS MAPPED (`*_left`/`*_right` stay side-specific); unmapped rows are `"_other"`.
  final List<String> exerciseKeysInOrder;
  final int templateUseCount;

  SplitDayContext toEngine() => SplitDayContext(
    dayId: dayId,
    label: label,
    position: position,
    templateId: templateId,
    isRest: isRest,
    exerciseKeysInOrder: exerciseKeysInOrder,
    templateUseCount: templateUseCount,
  );

  Map<String, dynamic> toJson() => toEngine().toJson();
}

class SkillRecommendContextInput {
  const SkillRecommendContextInput({
    required this.splitDays,
    required this.splitExerciseKeys,
    required this.restrictedExerciseKeys,
    required this.activeSkillKeys,
    required this.protectedExerciseKeys,
    this.equipmentAvailable,
  });

  final List<SkillSplitDayInput> splitDays;
  final List<String> splitExerciseKeys;

  /// Null means all equipment is available (O9).
  final Set<String>? equipmentAvailable;
  final Set<String> restrictedExerciseKeys;
  final Set<String> activeSkillKeys;
  final Set<String> protectedExerciseKeys;

  RecommendContext toEngine() => RecommendContext(
    splitDays: [for (final d in splitDays) d.toEngine()],
    splitExerciseKeys: splitExerciseKeys,
    equipmentAvailable: equipmentAvailable,
    restrictedExerciseKeys: restrictedExerciseKeys,
    activeSkillKeys: activeSkillKeys,
    protectedExerciseKeys: protectedExerciseKeys,
  );

  Map<String, dynamic> toJson() => toEngine().toJson();
}

/// Recommendation item shape aligned with RULES 12 / 13 / 18.7 (for split approval & dismissal UI).
class SkillRecommendationItem {
  const SkillRecommendationItem({
    required this.id,
    required this.dismissalKey,
    required this.kind,
    required this.exerciseKey,
    required this.reasonCode,
    required this.skillKeys,
    required this.priority,
    required this.text,
    this.replacesExerciseKey,
    this.resolvedExerciseKeys = const [],
    this.replacesResolvedKeys = const [],
    this.reasonCodes = const [],
    this.dayLabel,
    this.nextCheckpointKey,
    this.prescription,
    this.alternativePrescriptions = const [],
    this.deferredReason,
    this.stageKey,
    this.targetDayHint,
  });

  final String id;
  final String dismissalKey;

  /// `add` | `modify` | `replace` | `remove` | `note` | `continue`
  final String kind;
  final String exerciseKey;
  final String? replacesExerciseKey;
  final List<String> resolvedExerciseKeys;
  final List<String> replacesResolvedKeys;
  final String reasonCode;
  final List<String> reasonCodes;
  final List<String> skillKeys;
  final int priority;
  final String text;
  final String? dayLabel;
  final String? nextCheckpointKey;
  final Prescription? prescription;
  final List<Prescription> alternativePrescriptions;
  final String? deferredReason;
  final String? stageKey;
  final String? targetDayHint;

  bool get isActionable =>
      kind == 'add' || kind == 'modify' || kind == 'replace' || kind == 'remove';

  factory SkillRecommendationItem.fromEngineRecommendation(Recommendation r) =>
      SkillRecommendationItem(
        id: r.id,
        dismissalKey: r.kind == 'note' || r.kind == 'continue'
            ? shortHash16('${r.kind}|${r.exerciseKey}|${r.reasonCode}|${r.replacesExerciseKey ?? ''}')
            : shortHash16('${r.kind}|${r.exerciseKey}|${r.replacesExerciseKey ?? ''}'),
        kind: r.kind,
        exerciseKey: r.exerciseKey,
        replacesExerciseKey: r.replacesExerciseKey,
        resolvedExerciseKeys: r.resolvedExerciseKeys,
        replacesResolvedKeys: r.replacesResolvedKeys,
        reasonCode: r.reasonCode,
        reasonCodes: [r.reasonCode],
        skillKeys: [r.skillKey],
        priority: r.priority,
        text: r.text,
        dayLabel: r.dayLabel,
        nextCheckpointKey: r.nextCheckpointKey,
        prescription: r.prescription,
        stageKey: r.stageKey,
        targetDayHint: r.targetDayHint,
      );

  factory SkillRecommendationItem.fromMerged(MergedRecommendation m) =>
      SkillRecommendationItem(
        id: m.id,
        dismissalKey: m.dismissalKey,
        kind: m.kind,
        exerciseKey: m.exerciseKey,
        replacesExerciseKey: m.replacesExerciseKey,
        resolvedExerciseKeys: m.resolvedExerciseKeys,
        replacesResolvedKeys: m.replacesResolvedKeys,
        reasonCode: m.reasonCode,
        reasonCodes: m.reasonCodes,
        skillKeys: m.skillKeys,
        priority: m.priority,
        text: m.text,
        dayLabel: m.dayLabel,
        nextCheckpointKey: m.nextCheckpointKey,
        prescription: m.prescription,
        alternativePrescriptions: m.alternativePrescriptions,
        deferredReason: m.deferredReason,
      );

  Recommendation toEngineRecommendation({required String skillKey}) => Recommendation(
    id: id,
    skillKey: skillKey,
    kind: kind,
    exerciseKey: exerciseKey,
    replacesExerciseKey: replacesExerciseKey,
    resolvedExerciseKeys: resolvedExerciseKeys,
    replacesResolvedKeys: replacesResolvedKeys,
    reasonCode: reasonCode,
    priority: priority,
    text: text,
    dayLabel: dayLabel,
    nextCheckpointKey: nextCheckpointKey,
    prescription: prescription,
    targetDayHint: targetDayHint,
    stageKey: stageKey,
  );
}

class SkillMergedRecommendations {
  const SkillMergedRecommendations({
    this.cards = const [],
    this.informational = const [],
    this.deferred = const [],
    this.suppressedIds = const [],
  });

  final List<SkillRecommendationItem> cards;
  final List<SkillRecommendationItem> informational;
  final List<SkillRecommendationItem> deferred;
  final List<String> suppressedIds;
}

class SkillDismissalRecordInput {
  const SkillDismissalRecordInput({
    required this.dismissalKey,
    required this.decision,
    required this.decidedOn,
    required this.activationIds,
    required this.skillKeys,
    required this.reasonCodes,
    required this.stageContext,
  });

  final String dismissalKey;
  final String decision; // dismissed | approved
  final String decidedOn;
  final Set<String> activationIds;
  final Set<String> skillKeys;
  final List<String> reasonCodes;
  final Map<String, String> stageContext;

  DismissalRecord toEngine() => DismissalRecord(
    dismissalKey: dismissalKey,
    decision: decision,
    decidedOn: decidedOn,
    activationIds: activationIds,
    skillKeys: skillKeys,
    reasonCodes: reasonCodes,
    stageContext: stageContext,
  );
}

/// One planned milestone event (append-only dedupe + optional notification in ids 8000-8999).
class SkillPlannedMilestoneEvent {
  const SkillPlannedMilestoneEvent({
    required this.eventId,
    required this.activationId,
    required this.skillKey,
    required this.kind,
    required this.key,
    required this.silent,
    required this.shouldNotify,
    required this.notificationId,
    required this.title,
    required this.body,
    required this.payload,
    this.stageKey,
  });

  final String eventId;
  final String activationId;
  final String skillKey;

  /// `first_achievement` | `stage_reached` | `proficiency` | `mastery` | `maintenance_lapse`
  final String kind;
  final String? stageKey;
  final String key;
  final bool silent;
  final bool shouldNotify;
  final int notificationId;
  final String title;
  final String body;
  final Map<String, dynamic> payload;
}

typedef SkillRecommendationBundleInput = ({
  String skillKey,
  String? activationId,
  String? estimatedStageKey,
  Set<String> protectedExerciseKeys,
  List<SkillRecommendationItem> recommendations,
});

/// Port for recommendation generation + cross-skill merge.
abstract class SkillRecommendationEnginePort {
  List<SkillRecommendationItem> recommend({
    required KnowledgeBase kb,
    required String skillKey,
    required Assessment assessment,
    required AssessInput input,
    required SkillRecommendContextInput context,
  });

  SkillMergedRecommendations merge({
    required List<SkillRecommendationBundleInput> skills,
    required String asOf,
    required List<SkillDismissalRecordInput> dismissals,
    int maxActionableCards = 3,
    int dismissalDays = 30,
  });
}

/// Port for milestone event diffing & notification planning.
abstract class SkillMilestonePlannerPort {
  List<SkillPlannedMilestoneEvent> plan({
    required String activationId,
    required SkillDef skill,
    required Assessment current,
    required Assessment? baseline,
    required Set<String> existingEventIds,
    required String asOf,
    required String activationStartedOn,
    String? lastMaintenanceLogDate,
    bool isResume = false,
  });
}

/// Production binding to the pure-Dart `recommend` and `mergeRecommendations` engine functions.
class EngineRecommendationAdapter implements SkillRecommendationEnginePort {
  const EngineRecommendationAdapter();

  @override
  List<SkillRecommendationItem> recommend({
    required KnowledgeBase kb,
    required String skillKey,
    required Assessment assessment,
    required AssessInput input,
    required SkillRecommendContextInput context,
  }) {
    final recs = engine.recommend(
      kb,
      skillKey,
      assessment,
      input,
      context.toEngine(),
    );
    return [for (final r in recs) SkillRecommendationItem.fromEngineRecommendation(r)];
  }

  @override
  SkillMergedRecommendations merge({
    required List<SkillRecommendationBundleInput> skills,
    required String asOf,
    required List<SkillDismissalRecordInput> dismissals,
    int maxActionableCards = 3,
    int dismissalDays = 30,
  }) {
    final bundles = [
      for (final s in skills)
        SkillRecommendationBundle(
          skillKey: s.skillKey,
          activationId: s.activationId,
          estimatedStageKey: s.estimatedStageKey,
          protectedExerciseKeys: s.protectedExerciseKeys,
          recommendations: [
            for (final r in s.recommendations)
              r.toEngineRecommendation(skillKey: s.skillKey),
          ],
        ),
    ];
    final result = mergeRecommendations(
      bundles,
      MergePolicy(
        asOf: asOf,
        maxActionableCards: maxActionableCards,
        dismissalDays: dismissalDays,
      ),
      dismissals: [for (final d in dismissals) d.toEngine()],
    );
    return SkillMergedRecommendations(
      cards: [for (final c in result.cards) SkillRecommendationItem.fromMerged(c)],
      informational: [for (final i in result.informational) SkillRecommendationItem.fromMerged(i)],
      deferred: [for (final d in result.deferred) SkillRecommendationItem.fromMerged(d)],
      suppressedIds: result.suppressedIds,
    );
  }
}

/// Production binding to the pure-Dart `planMilestoneEvents` notification planner (A2 2.5 / RULES 18.8).
/// Enriches each stored `skill_events.payload` with `milestone_kind`, `title`, `body`, and `stage_key`
/// per `shared/api_contracts/skills_entities.md`.
class EngineMilestonePlannerAdapter implements SkillMilestonePlannerPort {
  const EngineMilestonePlannerAdapter();

  @override
  List<SkillPlannedMilestoneEvent> plan({
    required String activationId,
    required SkillDef skill,
    required Assessment current,
    required Assessment? baseline,
    required Set<String> existingEventIds,
    required String asOf,
    required String activationStartedOn,
    String? lastMaintenanceLogDate,
    bool isResume = false,
  }) {
    final planned = planMilestoneEvents(
      activationId: activationId,
      skill: skill,
      current: current,
      baseline: baseline,
      existingEventIds: existingEventIds,
      asOf: asOf,
      activationStartedOn: activationStartedOn,
      lastMaintenanceLogDate: lastMaintenanceLogDate,
      isResume: isResume,
    );
    return [
      for (final ev in planned)
        SkillPlannedMilestoneEvent(
          eventId: ev.eventId,
          activationId: ev.activationId,
          skillKey: ev.skillKey,
          kind: ev.kind.wireName,
          stageKey: ev.stageKey,
          key: ev.key,
          silent: ev.silent,
          shouldNotify: ev.shouldNotify,
          notificationId: ev.notificationId,
          title: ev.title,
          body: ev.body,
          payload: {
            ...ev.payload,
            'milestone_kind': ev.kind.wireName,
            if (ev.stageKey != null) 'stage_key': ev.stageKey,
            'title': ev.title,
            'body': ev.body,
          },
        ),
    ];
  }
}
