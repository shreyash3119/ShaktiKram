// flutter_test wrapper. The same checks run as plain Dart through support/run_vectors_main.dart.
// Repo root is taken from SKX_REPO_ROOT, else two levels above `application/`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:shaktikram/features/skills/engine/skills_engine.dart';
import 'support/vector_runner.dart';

String get _root =>
    Platform.environment['SKX_REPO_ROOT'] ?? Directory.current.parent.path;

void main() {
  test('Epley e1RM matches the app rule and A2 2.1 constraints', () {
    expect(epleyE1rm(100, 5), 116.67);
    expect(epleyE1rm(60, 10), 80.0);
    expect(epleyE1rm(100, 1), 100.0);
    expect(epleyE1rm(100, 12), 140.0);
    expect(epleyE1rm(100, 13), isNull);
    expect(epleyE1rm(0, 5), isNull);
    expect(epleyE1rm(null, 5), isNull);
    expect(epleyE1rm(100, 5.5), isNull);
  });

  test('bundled assets contain no synthetic key and pass validation', () {
    final kb = loadProductionKb(_root);
    expect(kb.skills, isNotEmpty);
    for (final s in kb.skills.values) {
      expect(s.status, isNot('synthetic_test'));
      expect(s.key.startsWith('synth') || s.key.startsWith('_'), isFalse);
    }
    for (final k in kb.exercises.keys) {
      expect(k.startsWith('_'), isFalse);
      expect(k.startsWith('synth'), isFalse);
    }
  });

  for (final suite in [
    ('assessment', runAssessVectors, 282),
    ('recommendation', runRecommendVectors, 33),
    ('merge', runMergeVectors, 19),
  ]) {
    test('C2.2 ${suite.$1} vectors', () {
      final report = suite.$2(_root);
      expect(
        report.failures,
        isEmpty,
        reason: report.failures
            .map((f) => '${f.file} ${f.caseName}: ${f.problems.join(", ")}')
            .join('\n'),
      );
      expect(report.passed, suite.$3);
    });
  }
}
