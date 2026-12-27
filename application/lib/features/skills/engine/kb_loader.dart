// Builds and validates a KnowledgeBase from already-decoded JSON. Pure Dart: reading the files
// (Flutter assets or disk) is done by the caller, see data/kb_asset_loader.dart and the test runner.
import 'dart:convert';

import 'kb_models.dart';

class KbProblem {
  KbProblem(this.where, this.message);
  final String where;
  final String message;
  @override
  String toString() => '$where: $message';
}

class KbValidationException implements Exception {
  KbValidationException(this.problems);
  final List<KbProblem> problems;
  @override
  String toString() => 'Skills knowledge base is invalid:\n${problems.join('\n')}';
}

/// Metrics read from one set at a time (a per-set value is compared, n sets are required).
const perSetMetrics = {
  MetricType.bestReps,
  MetricType.bestHoldS,
  MetricType.bestAddedKg,
  MetricType.bestAssistanceKg,
  MetricType.relativeAddedLoad,
  MetricType.e1rm,
};

KnowledgeBase buildKnowledgeBase({
  required List<Map<String, dynamic>> skillJson,
  required Map<String, dynamic> exercisesJson,
  required Map<String, dynamic> metricContractJson,
  Map<String, dynamic> inferenceRulesJson = const {},
  Map<String, dynamic> recommendationRulesJson = const {},
  bool strict = true,
}) {
  final exercises = <String, ExerciseDef>{
    for (final e in (exercisesJson['exercises'] as List)) (e as Map)['exercise_key'] as String: ExerciseDef.fromJson(Map<String, dynamic>.from(e)),
  };
  final specs = <MetricType, MetricSpec>{};
  final metrics = (metricContractJson['metrics'] as Map).cast<String, dynamic>();
  for (final entry in metrics.entries) {
    final m = Map<String, dynamic>.from(entry.value as Map);
    specs[parseMetric(entry.key)] = MetricSpec(
      types: {for (final t in (m['exercise_types'] as List)) parseExerciseType(t as String)},
      operators: {for (final o in (m['operators'] as List)) o as String},
      qualifiers: {for (final q in (m['qualifiers'] as List? ?? const [])) q as String},
      lowerIsBetter: m['direction'] == 'lower_is_better',
    );
  }
  final skills = <String, SkillDef>{};
  for (final s in skillJson) {
    final def = SkillDef.fromJson(s);
    skills[def.key] = def;
  }
  final kb = KnowledgeBase(
    skills: skills,
    exercises: exercises,
    metricSpecs: specs,
    inferenceRules: inferenceRulesJson,
    recommendationRules: recommendationRulesJson,
  );
  if (strict) {
    final problems = validateKnowledgeBase(kb);
    if (problems.isNotEmpty) throw KbValidationException(problems);
  }
  return kb;
}

/// Reads the KB through a caller-supplied text reader, so it works with rootBundle, files or tests.
/// [skillFiles] are paths relative to [root], for example `skills/l_sit.json`.
Future<KnowledgeBase> loadKnowledgeBase(
  Future<String> Function(String path) read, {
  required List<String> skillFiles,
  String root = '',
  bool strict = true,
}) async {
  Future<Map<String, dynamic>> json(String p) async => Map<String, dynamic>.from(jsonDecode(await read('$root$p')) as Map);
  return buildKnowledgeBase(
    skillJson: [for (final f in skillFiles) await json(f)],
    exercisesJson: await json('exercises.json'),
    metricContractJson: await json('rules/metric_contract.json'),
    inferenceRulesJson: await json('rules/inference_rules.json'),
    recommendationRulesJson: await json('rules/recommendation_rules.json'),
    strict: strict,
  );
}

/// Static checks mirroring the Python validator's engine-relevant rules (A2 2.2, 2.3, 1.5).
/// This is a load-time guard so a bad KB fails loudly; it is not the authoring validator.
List<KbProblem> validateKnowledgeBase(KnowledgeBase kb) {
  final out = <KbProblem>[];
  for (final e in kb.exercises.values) {
    if (e.key.startsWith('_')) out.add(KbProblem('exercise ${e.key}', 'keys starting with "_" are reserved placeholders'));
    for (final sk in [e.leftKey, e.rightKey]) {
      if (sk != null && !kb.exercises.containsKey(sk)) out.add(KbProblem('exercise ${e.key}', 'side exercise $sk is not defined'));
    }
  }
  for (final skill in kb.skills.values) {
    final seenStages = <String>{};
    final seenCheckpoints = <String>{};
    for (final stage in skill.stages) {
      if (!seenStages.add(stage.key)) out.add(KbProblem('${skill.key}.${stage.key}', 'duplicate stage key'));
      for (final c in stage.checkpoints) {
        final w = '${skill.key}.${stage.key}.${c.key}';
        if (!seenCheckpoints.add(c.key)) out.add(KbProblem(w, 'duplicate checkpoint key within the skill'));
        if (c.evidence != EvidenceKind.selfReport) {
          final m = c.metric;
          if (m == null || c.op == null || c.value == null || c.exerciseKey == null) {
            out.add(KbProblem(w, 'a logged checkpoint needs exercise_key, metric, op and value'));
            continue;
          }
          final spec = kb.metricSpecs[m];
          if (spec == null) {
            out.add(KbProblem(w, 'metric ${metricName(m)} has no contract'));
            continue;
          }
          final keys = c.isUnilateral ? [c.leftKey!, c.rightKey!] : [c.exerciseKey!];
          for (final k in c.exerciseKeys) {
            if (!kb.exercises.containsKey(k)) out.add(KbProblem(w, 'exercise $k is not in the vocabulary'));
          }
          for (final k in keys) {
            final ex = kb.exercises[k];
            if (ex != null && !spec.types.contains(ex.type)) {
              out.add(KbProblem(w, 'metric ${metricName(m)} is not allowed on exercise type ${ex.type.name} ($k)'));
            }
          }
          if (!spec.operators.contains(c.op)) out.add(KbProblem(w, 'operator ${c.op} is not allowed for ${metricName(m)}'));
          if (c.minReps != null && !spec.qualifiers.contains('min_reps')) out.add(KbProblem(w, 'min_reps is not a qualifier of ${metricName(m)}'));
          if (c.minHoldS != null && !spec.qualifiers.contains('min_hold_s')) out.add(KbProblem(w, 'min_hold_s is not a qualifier of ${metricName(m)}'));
          if (!perSetMetrics.contains(m)) {
            if (c.setsRequired != 1) out.add(KbProblem(w, 'aggregate metric ${metricName(m)} requires sets_required 1'));
            if (c.setsScope == 'session' && m != MetricType.totalRepsInSession) out.add(KbProblem(w, 'sets_scope session applies to per-set metrics only'));
          }
          if (m == MetricType.weeklyFrequency && c.withinDays == null) out.add(KbProblem(w, 'weekly_frequency needs within_days'));
        } else if (c.attestationPrompt == null) {
          out.add(KbProblem(w, 'a self_report checkpoint needs an attestation prompt'));
        }
      }
      void ref(String key, String what) {
        if (stage.checkpoint(key) == null) out.add(KbProblem('${skill.key}.${stage.key}', '$what references unknown checkpoint $key'));
      }

      for (final k in stage.advance.all) {
        ref(k, 'advance_when.all');
      }
      for (final g in stage.advance.anyOf) {
        for (final k in g) {
          ref(k, 'advance_when.any_of');
        }
      }
      if (stage.advance.minSessions != null) {
        final groups = stage.advance.anyOf.isEmpty ? [stage.advance.all] : [for (final g in stage.advance.anyOf) [...stage.advance.all, ...g]];
        for (final g in groups) {
          final hasLogged = g.any((k) {
            final c = stage.checkpoint(k);
            return c != null && c.evidence != EvidenceKind.selfReport && c.metric != null && perSetMetrics.contains(c.metric);
          });
          if (!hasLogged) out.add(KbProblem('${skill.key}.${stage.key}', 'stage-level min_sessions needs a logged per-set checkpoint in each group'));
        }
      }
    }
    void checkMilestone(String what, MilestoneDef m) {
      if (m.stageKey.isNotEmpty && skill.stage(m.stageKey) == null) out.add(KbProblem(skill.key, '$what references unknown stage ${m.stageKey}'));
      for (final k in m.checkpoints) {
        if (skill.checkpoint(k) == null) out.add(KbProblem(skill.key, '$what references unknown checkpoint $k'));
      }
    }

    checkMilestone('first_achievement', skill.firstAchievement);
    checkMilestone('proficiency', skill.proficiency);
    checkMilestone('mastery', MilestoneDef(stageKey: skill.mastery.stageKey, checkpoints: skill.mastery.checkpoints));
    for (final r in skill.readiness) {
      if (skill.checkpoint(r.checkpointKey) == null) out.add(KbProblem(skill.key, 'readiness references unknown checkpoint ${r.checkpointKey}'));
    }
  }
  return out;
}
