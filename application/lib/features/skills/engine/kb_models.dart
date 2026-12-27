// Skills knowledge-base models. Pure Dart: no Flutter, no I/O, no database.
// Everything here is data parsed from the bundled JSON; nothing is hardcoded about a particular skill.
// Unknown JSON keys are ignored so additive KB changes never need a code change (A2 item 10).

enum ExerciseType { weighted, bodyweight, weightedBodyweight, assisted, duration }

ExerciseType parseExerciseType(String s) {
  switch (s) {
    case 'weighted':
      return ExerciseType.weighted;
    case 'bodyweight':
      return ExerciseType.bodyweight;
    case 'weighted_bodyweight':
      return ExerciseType.weightedBodyweight;
    case 'assisted':
      return ExerciseType.assisted;
    case 'duration':
      return ExerciseType.duration;
  }
  throw FormatException('unknown exercise type: $s');
}

enum MetricType {
  bestReps,
  bestHoldS,
  bestAddedKg,
  bestAssistanceKg,
  totalRepsInSession,
  sessionsCount,
  weeklyFrequency,
  relativeAddedLoad,
  e1rm,
}

const _metricNames = <String, MetricType>{
  'best_reps': MetricType.bestReps,
  'best_hold_s': MetricType.bestHoldS,
  'best_added_kg': MetricType.bestAddedKg,
  'best_assistance_kg': MetricType.bestAssistanceKg,
  'total_reps_in_session': MetricType.totalRepsInSession,
  'sessions_count': MetricType.sessionsCount,
  'weekly_frequency': MetricType.weeklyFrequency,
  'relative_added_load': MetricType.relativeAddedLoad,
  'e1rm': MetricType.e1rm,
};

String metricName(MetricType m) => _metricNames.entries.firstWhere((e) => e.value == m).key;

MetricType parseMetric(String s) {
  final m = _metricNames[s];
  if (m == null) throw FormatException('unknown metric: $s');
  return m;
}

/// How a checkpoint is evidenced: from logged sets, from the owner's own confirmation, or either.
enum EvidenceKind { logged, selfReport, either }

EvidenceKind parseEvidenceKind(String s) {
  switch (s) {
    case 'logged':
      return EvidenceKind.logged;
    case 'self_report':
      return EvidenceKind.selfReport;
    case 'either':
      return EvidenceKind.either;
  }
  throw FormatException('unknown evidence kind: $s');
}

List<String> _strings(Object? o) => o is List ? o.map((e) => e.toString()).toList() : const <String>[];
Map<String, dynamic> _map(Object? o) => o is Map ? Map<String, dynamic>.from(o) : <String, dynamic>{};
int? _intOrNull(Object? o) => o is num ? o.toInt() : null;

/// One exercise of the skill-side vocabulary (exercises.json).
class ExerciseDef {
  ExerciseDef({
    required this.key,
    required this.name,
    required this.type,
    required this.laterality,
    this.aliases = const [],
    this.equipment,
    this.category,
    this.side,
    this.sideOf,
    this.leftKey,
    this.rightKey,
    this.primaryMuscles = const [],
    this.secondaryMuscles = const [],
    this.regressionOf,
    this.progressionOf,
    this.variantOf,
    this.alternatives = const [],
  });

  final String key;
  final String name;
  final ExerciseType type;
  final String laterality; // bilateral | unilateral_unsided | unilateral_side_variant | unilateral_supporting
  final List<String> aliases;
  final String? equipment;
  final String? category;
  final String? side; // left | right (side variants)
  final String? sideOf; // parent key of a side variant
  final String? leftKey; // unsided parent: its side rows
  final String? rightKey;
  final List<String> primaryMuscles;
  final List<String> secondaryMuscles;
  final String? regressionOf;
  final String? progressionOf;
  final String? variantOf;
  final List<String> alternatives;

  factory ExerciseDef.fromJson(Map<String, dynamic> j) {
    final sides = j['sides'] is Map ? _map(j['sides']) : const <String, dynamic>{};
    final muscles = _map(j['muscles']);
    return ExerciseDef(
      key: j['exercise_key'] as String,
      name: (j['name'] ?? j['exercise_key']) as String,
      type: parseExerciseType(j['exercise_type'] as String),
      laterality: (j['laterality'] ?? 'bilateral') as String,
      aliases: _strings(j['aliases']),
      equipment: j['equipment'] as String?,
      category: j['category'] as String?,
      side: j['side'] as String?,
      sideOf: j['side_of'] as String?,
      leftKey: sides['left'] as String?,
      rightKey: sides['right'] as String?,
      primaryMuscles: _strings(muscles['primary']),
      secondaryMuscles: _strings(muscles['secondary']),
      regressionOf: j['regression_of'] as String?,
      progressionOf: j['progression_of'] as String?,
      variantOf: j['variant_of'] as String?,
      alternatives: _strings(j['alternatives']),
    );
  }
}

class Prescription {
  Prescription({required this.sets, this.reps, this.holdS, this.perSide = false, this.restS, this.fatigueNote, this.status});
  final int sets;
  final List<int>? reps; // [min, max]
  final List<int>? holdS; // [min, max] seconds (never encoded as reps)
  final bool perSide;
  final int? restS;
  final String? fatigueNote;
  final String? status;

  factory Prescription.fromJson(Map<String, dynamic> j) => Prescription(
        sets: (j['sets'] as num).toInt(),
        reps: j['reps'] is List ? (j['reps'] as List).map((e) => (e as num).toInt()).toList() : null,
        holdS: j['hold_s'] is List ? (j['hold_s'] as List).map((e) => (e as num).toInt()).toList() : null,
        perSide: j['per_side'] == true,
        restS: _intOrNull(j['rest_s']),
        fatigueNote: j['fatigue_note'] as String?,
        status: j['status'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'sets': sets,
        if (reps != null) 'reps': reps,
        if (holdS != null) 'hold_s': holdS,
        if (perSide) 'per_side': true,
        if (restS != null) 'rest_s': restS,
        if (fatigueNote != null) 'fatigue_note': fatigueNote,
        if (status != null) 'status': status,
      };
}

class StageExercise {
  StageExercise({
    required this.exerciseKey,
    required this.role,
    required this.relation,
    required this.reinforceAfterSkip,
    required this.prescription,
    this.placementHint,
  });
  final String exerciseKey;
  final String role; // main | support | foundation | mobility
  final String relation; // direct | supporting | progression_drill | foundation_reinforcement | maintenance
  final bool reinforceAfterSkip;
  final Prescription prescription;
  final String? placementHint; // early_in_session | late_in_session | any

  factory StageExercise.fromJson(Map<String, dynamic> j) => StageExercise(
        exerciseKey: j['exercise_key'] as String,
        role: j['role'] as String,
        relation: (j['evidence_relation'] ?? 'supporting') as String,
        reinforceAfterSkip: j['reinforce_after_skip'] == true,
        prescription: Prescription.fromJson(_map(j['prescription'])),
        placementHint: j['placement_hint'] as String?,
      );
}

class CheckpointDef {
  CheckpointDef({
    required this.key,
    required this.label,
    required this.scope,
    required this.role,
    required this.evidence,
    required this.placement,
    required this.inferenceEligible,
    required this.weight,
    this.exerciseKey,
    this.metric,
    this.op,
    this.value,
    this.unit,
    this.setsRequired = 1,
    this.withinDays,
    this.setsScope = 'window',
    this.minReps,
    this.minHoldS,
    this.leftKey,
    this.rightKey,
    this.attestationPrompt,
    this.attestationValidDays,
    this.safetyNote,
    this.status,
  });

  final String key;
  final String label;
  final String scope; // advance | milestone | optional | readiness
  final String role;
  final EvidenceKind evidence;
  final bool placement;
  final bool inferenceEligible;
  final double weight;
  final String? exerciseKey; // for unilateral checkpoints: the unsided parent key
  final MetricType? metric;
  final String? op;
  final double? value;
  final String? unit;
  final int setsRequired;
  final int? withinDays;
  final String setsScope; // window | session
  final int? minReps;
  final int? minHoldS;
  final String? leftKey;
  final String? rightKey;
  final String? attestationPrompt;
  final int? attestationValidDays;
  final String? safetyNote;
  final String? status; // provenance status: proposed | approved

  bool get isUnilateral => leftKey != null && rightKey != null;
  bool get isLoggable => evidence != EvidenceKind.selfReport && metric != null && exerciseKey != null;

  /// Every exercise key this checkpoint reads (parent plus side rows when unilateral).
  List<String> get exerciseKeys => [
        if (exerciseKey != null) exerciseKey!,
        if (leftKey != null) leftKey!,
        if (rightKey != null) rightKey!,
      ];

  factory CheckpointDef.fromJson(Map<String, dynamic> j) {
    final sr = j['side_requirement'] is Map ? _map(j['side_requirement']) : null;
    String? left, right;
    if (sr != null) {
      for (final s in (sr['sides'] as List)) {
        final m = _map(s);
        if (m['side'] == 'left') left = m['exercise_key'] as String;
        if (m['side'] == 'right') right = m['exercise_key'] as String;
      }
    }
    final att = j['attestation'] is Map ? _map(j['attestation']) : null;
    final prov = _map(j['provenance']);
    return CheckpointDef(
      key: j['checkpoint_key'] as String,
      label: (j['label'] ?? j['checkpoint_key']) as String,
      scope: (j['scope'] ?? 'advance') as String,
      role: (j['role'] ?? 'performance') as String,
      evidence: parseEvidenceKind((j['evidence'] ?? 'logged') as String),
      placement: j['placement'] == true,
      inferenceEligible: j['inference_eligible'] == true,
      weight: (j['weight'] as num?)?.toDouble() ?? 1,
      exerciseKey: j['exercise_key'] as String?,
      metric: j['metric'] is String ? parseMetric(j['metric'] as String) : null,
      op: j['op'] as String?,
      value: (j['value'] as num?)?.toDouble(),
      unit: j['unit'] as String?,
      setsRequired: _intOrNull(j['sets_required']) ?? 1,
      withinDays: _intOrNull(j['within_days']),
      setsScope: (j['sets_scope'] ?? 'window') as String,
      minReps: _intOrNull(j['min_reps']),
      minHoldS: _intOrNull(j['min_hold_s']),
      leftKey: left,
      rightKey: right,
      attestationPrompt: att?['prompt'] as String?,
      attestationValidDays: _intOrNull(att?['valid_days']),
      safetyNote: j['safety_note'] as String?,
      status: prov['status'] as String?,
    );
  }
}

class StagePrerequisite {
  StagePrerequisite({required this.kind, required this.mandatory, this.stageKey, this.readinessCheckpoint, this.orCheckpoint});
  final String kind; // stage | readiness
  final bool mandatory;
  final String? stageKey;
  final String? readinessCheckpoint;
  final String? orCheckpoint;
}

class AdvanceRule {
  AdvanceRule({required this.all, required this.anyOf, this.minSessions});
  final List<String> all;
  final List<List<String>> anyOf;
  final int? minSessions; // stage repeatability: distinct local dates (A2 2.3)
}

class StageDef {
  StageDef({
    required this.key,
    required this.order,
    required this.name,
    required this.description,
    required this.skippableByHigherEvidence,
    required this.prerequisites,
    required this.checkpoints,
    required this.advance,
    required this.exercises,
  });
  final String key;
  final int order;
  final String name;
  final String description;
  final bool skippableByHigherEvidence;
  final List<StagePrerequisite> prerequisites;
  final List<CheckpointDef> checkpoints;
  final AdvanceRule advance;
  final List<StageExercise> exercises;

  CheckpointDef? checkpoint(String key) {
    for (final c in checkpoints) {
      if (c.key == key) return c;
    }
    return null;
  }

  factory StageDef.fromJson(Map<String, dynamic> j) {
    final adv = _map(j['advance_when']);
    return StageDef(
      key: j['stage_key'] as String,
      order: (j['order'] as num).toInt(),
      name: (j['name'] ?? j['stage_key']) as String,
      description: (j['description'] ?? '') as String,
      skippableByHigherEvidence: j['skippable_by_higher_evidence'] != false,
      prerequisites: [
        for (final p in (j['prerequisites'] as List? ?? const []))
          StagePrerequisite(
            kind: (p as Map)['kind'] as String,
            mandatory: p['mandatory'] == true,
            stageKey: p['stage_key'] as String?,
            readinessCheckpoint: p['readiness_checkpoint'] as String?,
            orCheckpoint: p['or_checkpoint'] as String?,
          ),
      ],
      checkpoints: [for (final c in (j['checkpoints'] as List? ?? const [])) CheckpointDef.fromJson(_map(c))],
      advance: AdvanceRule(
        all: _strings(adv['all']),
        anyOf: [for (final g in (adv['any_of'] as List? ?? const [])) _strings(g)],
        minSessions: _intOrNull(adv['min_sessions']),
      ),
      exercises: [for (final e in (j['exercises'] as List? ?? const [])) StageExercise.fromJson(_map(e))],
    );
  }
}

class SkillPolicy {
  SkillPolicy({
    this.status = 'proposed',
    this.confidenceHighMinSessions = 2,
    this.staleReentryStageOffset = -1,
    this.maintenanceStaleDays = 28,
    this.maxFoundationRecommendations = 2,
    this.historicalExceedsCurrentMinStageGap = 2,
    this.repositionAfterPosition = 3,
  });
  final String status;
  final int confidenceHighMinSessions;
  final int staleReentryStageOffset;
  final int maintenanceStaleDays;
  final int maxFoundationRecommendations;
  final int historicalExceedsCurrentMinStageGap;
  final int repositionAfterPosition;

  factory SkillPolicy.fromJson(Map<String, dynamic> j) => SkillPolicy(
        status: (j['status'] ?? 'proposed') as String,
        confidenceHighMinSessions: _intOrNull(j['confidence_high_min_sessions']) ?? 2,
        staleReentryStageOffset: _intOrNull(j['stale_reentry_stage_offset']) ?? -1,
        maintenanceStaleDays: _intOrNull(j['maintenance_stale_days']) ?? 28,
        maxFoundationRecommendations: _intOrNull(j['max_foundation_recommendations']) ?? 2,
        historicalExceedsCurrentMinStageGap: _intOrNull(j['historical_exceeds_current_min_stage_gap']) ?? 2,
        repositionAfterPosition: _intOrNull(j['reposition_after_position']) ?? 3,
      );
}

class MilestoneDef {
  MilestoneDef({required this.stageKey, required this.checkpoints});
  final String stageKey;
  final List<String> checkpoints;
}

class MasteryDef {
  MasteryDef({required this.stageKey, required this.checkpoints, required this.minSessions});
  final String stageKey;
  final List<String> checkpoints;
  final int minSessions;
}

class MaintenanceDef {
  MaintenanceDef({required this.exerciseKey, required this.appliesFromMilestone, required this.prescription});
  final String exerciseKey;
  final String appliesFromMilestone; // first_achievement | proficiency | mastery
  final Prescription prescription;
}

class ReadinessDef {
  ReadinessDef({required this.checkpointKey, required this.advisoryText});
  final String checkpointKey;
  final String advisoryText;
}

class SkillDependency {
  SkillDependency({required this.skillKey, required this.kind, this.stageKey, this.note});
  final String skillKey;
  final String kind; // requires | supports | shares_exercises
  final String? stageKey;
  final String? note;
}

class SkillDef {
  SkillDef({
    required this.key,
    required this.name,
    required this.kbVersion,
    required this.status,
    required this.summary,
    required this.policy,
    required this.stages,
    required this.firstAchievement,
    required this.proficiency,
    required this.mastery,
    required this.maintenance,
    required this.readiness,
    required this.dependencies,
    this.aliases = const [],
  });
  final String key;
  final String name;
  final String kbVersion;
  final String status; // pilot | draft | approved | synthetic_test
  final String summary;
  final List<String> aliases;
  final SkillPolicy policy;
  final List<StageDef> stages; // ascending by order
  final MilestoneDef firstAchievement;
  final MilestoneDef proficiency;
  final MasteryDef mastery;
  final MaintenanceDef? maintenance;
  final List<ReadinessDef> readiness;
  final List<SkillDependency> dependencies;

  StageDef? stage(String key) {
    for (final s in stages) {
      if (s.key == key) return s;
    }
    return null;
  }

  /// Finds a checkpoint anywhere in the skill (checkpoint keys are unique per skill).
  CheckpointDef? checkpoint(String key) {
    for (final s in stages) {
      final c = s.checkpoint(key);
      if (c != null) return c;
    }
    return null;
  }

  StageDef? stageOfCheckpoint(String checkpointKey) {
    for (final s in stages) {
      if (s.checkpoint(checkpointKey) != null) return s;
    }
    return null;
  }

  /// Every exercise key any checkpoint of this skill reads (parent and side keys).
  Set<String> get checkpointExerciseKeys => {
        for (final s in stages)
          for (final c in s.checkpoints) ...c.exerciseKeys,
      };

  factory SkillDef.fromJson(Map<String, dynamic> j) {
    final stages = [for (final s in (j['stages'] as List)) StageDef.fromJson(_map(s))]
      ..sort((a, b) => a.order.compareTo(b.order));
    final ms = _map(j['milestones']);
    MilestoneDef mile(String k) {
      final m = _map(ms[k]);
      return MilestoneDef(stageKey: (m['stage_key'] ?? '') as String, checkpoints: _strings(m['checkpoints']));
    }

    final ma = _map(j['mastery']);
    final mt = j['maintenance'] is Map ? _map(j['maintenance']) : null;
    return SkillDef(
      key: j['skill_key'] as String,
      name: (j['name'] ?? j['skill_key']) as String,
      kbVersion: (j['kb_version'] ?? '0.0.0') as String,
      status: (j['status'] ?? 'draft') as String,
      summary: (j['summary'] ?? '') as String,
      aliases: _strings(j['aliases']),
      policy: SkillPolicy.fromJson(_map(j['policy'])),
      stages: stages,
      firstAchievement: mile('first_achievement'),
      proficiency: mile('proficiency'),
      mastery: MasteryDef(
        stageKey: (ma['stage_key'] ?? '') as String,
        checkpoints: _strings(ma['checkpoints']),
        minSessions: _intOrNull(ma['min_sessions']) ?? 1,
      ),
      maintenance: mt == null
          ? null
          : MaintenanceDef(
              exerciseKey: mt['exercise_key'] as String,
              appliesFromMilestone: (mt['applies_from_milestone'] ?? 'proficiency') as String,
              prescription: Prescription.fromJson(_map(mt['prescription'])),
            ),
      readiness: [
        for (final r in (j['readiness'] as List? ?? const []))
          ReadinessDef(checkpointKey: (r as Map)['checkpoint_key'] as String, advisoryText: (r['advisory_text'] ?? '') as String),
      ],
      dependencies: [
        for (final d in (j['dependencies'] as List? ?? const []))
          SkillDependency(
            skillKey: (d as Map)['skill_key'] as String,
            kind: d['kind'] as String,
            stageKey: d['stage_key'] as String?,
            note: d['note'] as String?,
          ),
      ],
    );
  }
}

/// Contract of one metric, read from rules/metric_contract.json (types, operators, qualifiers).
class MetricSpec {
  MetricSpec({required this.types, required this.operators, required this.qualifiers, required this.lowerIsBetter});
  final Set<ExerciseType> types;
  final Set<String> operators;
  final Set<String> qualifiers;
  final bool lowerIsBetter;
}

class KnowledgeBase {
  KnowledgeBase({
    required this.skills,
    required this.exercises,
    required this.metricSpecs,
    this.inferenceRules = const {},
    this.recommendationRules = const {},
  });

  final Map<String, SkillDef> skills;
  final Map<String, ExerciseDef> exercises;
  final Map<MetricType, MetricSpec> metricSpecs;

  /// Raw rule files, kept for the recommendation engine (B2). The assessment engine does not read them.
  final Map<String, dynamic> inferenceRules;
  final Map<String, dynamic> recommendationRules;

  SkillDef? skill(String key) => skills[key];
  ExerciseDef? exercise(String key) => exercises[key];
}
