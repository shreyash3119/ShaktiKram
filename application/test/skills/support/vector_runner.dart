import 'dart:convert';
import 'dart:io';

import 'package:shaktikram/features/skills/engine/skills_engine.dart';
import 'vector_matcher.dart';

class VectorFailure {
  VectorFailure(this.file, this.caseName, this.problems);
  final String file;
  final String caseName;
  final List<String> problems;
}

class VectorReport {
  int total = 0;
  int passed = 0;
  final failures = <VectorFailure>[];
  final skippedFiles = <String>[];
}

Map<String, dynamic> _readJson(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

/// [repoRoot] holds `application/assets/skills` and `shared/test_vectors/skills`.
KnowledgeBase loadProductionKb(String repoRoot, {List<String>? skills}) {
  final assets = '$repoRoot/application/assets/skills';
  final names =
      skills ??
      (Directory('$assets/skills')
          .listSync()
          .whereType<File>()
          .map((f) => f.path.split(Platform.pathSeparator).last)
          .where((n) => n.endsWith('.json'))
          .toList()
        ..sort());
  return buildKnowledgeBase(
    skillJson: [
      for (final n in names)
        _readJson('$assets/skills/${n.endsWith('.json') ? n : '$n.json'}'),
    ],
    exercisesJson: _readJson('$assets/exercises.json'),
    metricContractJson: _readJson('$assets/rules/metric_contract.json'),
    inferenceRulesJson: _readJson('$assets/rules/inference_rules.json'),
    recommendationRulesJson: _readJson(
      '$assets/rules/recommendation_rules.json',
    ),
  );
}

/// Synthetic KBs live only under shared/test_vectors and never in the bundled assets (A2 item 11).
KnowledgeBase loadSyntheticKb(String repoRoot) {
  final syn = '$repoRoot/shared/test_vectors/skills/synthetic_kb';
  return buildKnowledgeBase(
    skillJson: [
      for (final f in Directory('$syn/skills').listSync().whereType<File>())
        _readJson(f.path),
    ],
    exercisesJson: _readJson('$syn/exercises.json'),
    metricContractJson: _readJson(
      '$repoRoot/application/assets/skills/rules/metric_contract.json',
    ),
  );
}

VectorReport runAssessVectors(String repoRoot, {String? only}) {
  final report = VectorReport();
  final prod = loadProductionKb(repoRoot);
  final synth = loadSyntheticKb(repoRoot);
  final dir = Directory('$repoRoot/shared/test_vectors/skills');
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where(
            (f) => f.path
                .split(Platform.pathSeparator)
                .last
                .startsWith('assess_skill.'),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    final name = f.path.split(Platform.pathSeparator).last;
    if (only != null && !name.contains(only)) continue;
    final spec = _readJson(f.path);
    final kb = spec['synthetic'] == true ? synth : prod;
    for (final c in (spec['cases'] as List)) {
      final cs = Map<String, dynamic>.from(c as Map);
      report.total++;
      List<String> problems;
      try {
        final result = assessSkill(
          kb,
          spec['skill_key'] as String,
          AssessInput.fromJson(Map<String, dynamic>.from(cs['input'] as Map)),
        );
        problems = matchSubset(
          cs['expect'],
          jsonDecode(jsonEncode(result.toJson())),
        );
      } catch (e, st) {
        problems = ['exception: $e\n$st'];
      }
      if (problems.isEmpty) {
        report.passed++;
      } else {
        report.failures.add(
          VectorFailure(name, cs['name'] as String, problems),
        );
      }
    }
  }
  return report;
}

// Older snapshots omit extension fields. Evaluate the supplied history for those
// fields, retaining the fixture's explicit stage and checkpoint results.
Assessment _snapshot(Map<String, dynamic> j, Assessment evaluated) {
  final stages = <StageResult>[];
  for (final s in j['stages'] ?? const []) {
    final prior = evaluated.stage(s['stage_key']);
    final cps = <CheckpointResult>[];
    for (final cp in s['checkpoints'] ?? const []) {
      final previous =
          prior?.checkpoints
              .where((p) => p.key == cp['checkpoint_key'])
              .firstOrNull;
      cps.add(
        CheckpointResult(
          key: cp['checkpoint_key'],
          status: cp['status'],
          bestValue: (cp['best_value'] as num?)?.toDouble(),
          achievedOn: cp['achieved_on'],
          evidenceGap:
              cp.containsKey('evidence_gap')
                  ? cp['evidence_gap']
                  : previous?.evidenceGap,
        ),
      );
    }
    stages.add(
      StageResult(
        key: s['stage_key'],
        status: s['status'],
        basis: s['basis'] ?? prior?.basis ?? 'none',
        checkpoints: cps,
      ),
    );
  }
  return Assessment(
    skillKey: j['skill_key'],
    kbVersion: j['kb_version'],
    estimatedStageKey: j['estimated_stage_key'],
    confidence: j['confidence'],
    placementBasis: j['placement_basis'] ?? evaluated.placementBasis,
    stageSkips: [
      for (final s in j['stage_skips'])
        StageSkip(
          from: s['from'],
          to: s['to'],
          reason: s['reason'],
          evidenceIds: [
            for (final ref in s['evidence_ids'] ?? const [])
              EvidenceRef(ref['session_id'], ref['set_id']),
          ],
        ),
    ],
    stages: stages,
    mastered: j['mastered'],
    highestVerifiedStageKey: evaluated.highestVerifiedStageKey,
    highestAttestedStageKey: evaluated.highestAttestedStageKey,
    highestHistoricalStageKey: evaluated.highestHistoricalStageKey,
    highestHistoricalEngagedStageKey:
        evaluated.highestHistoricalEngagedStageKey,
    historicalExceedsCurrent: evaluated.historicalExceedsCurrent,
    milestones: {
      ...evaluated.milestones,
      for (final e in (j['milestones'] as Map? ?? {}).entries)
        e.key: MilestoneState(
          state: e.value['state'],
          techniqueConfirmed: e.value['technique_confirmed'],
        ),
    },
    readiness:
        j['readiness'] == null
            ? evaluated.readiness
            : [
              for (final r in j['readiness'])
                ReadinessState(r['checkpoint_key'], r['state']),
            ],
    ignoredEvidence: evaluated.ignoredEvidence,
  );
}

VectorReport _runCases(
  Iterable<File> files,
  Map<String, dynamic> Function(Map<String, dynamic>, Map<String, dynamic>)
  evaluate,
) {
  final report = VectorReport();
  for (final file in files) {
    final spec = _readJson(file.path);
    for (final c in spec['cases']) {
      report.total++;
      List<String> problems;
      try {
        problems = matchSubset(c['expect'], evaluate(spec, c['input']));
      } catch (e, st) {
        problems = ['exception: $e\n$st'];
      }
      if (problems.isEmpty) {
        report.passed++;
      } else {
        report.failures.add(
          VectorFailure(file.uri.pathSegments.last, c['name'], problems),
        );
      }
    }
  }
  return report;
}

VectorReport runRecommendVectors(String repoRoot) {
  final kb = loadProductionKb(repoRoot);
  final files =
      Directory('$repoRoot/shared/test_vectors/skills')
          .listSync()
          .whereType<File>()
          .where((f) => f.uri.pathSegments.last.startsWith('recommend.'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return _runCases(files, (spec, j) {
    final key = spec['skill_key'] as String;
    final input = AssessInput.fromJson(j['input']);
    final assessment = _snapshot(j['assessment'], assessSkill(kb, key, input));
    final items = recommend(
      kb,
      key,
      assessment,
      input,
      RecommendContext.fromJson(j['context']),
    );
    return {
      'recommendations': [for (final r in items) r.toJson()],
    };
  });
}

VectorReport runMergeVectors(String repoRoot) => _runCases(
  [File('$repoRoot/shared/test_vectors/skills/merge_recommendations.json')],
  (_, j) =>
      mergeRecommendations(
        [for (final s in j['skills']) SkillRecommendationBundle.fromJson(s)],
        MergePolicy.fromJson(j['policy']),
        dismissals: [
          for (final d in j['dismissals'] ?? const [])
            DismissalRecord.fromJson(d),
        ],
      ).toJson(),
);
