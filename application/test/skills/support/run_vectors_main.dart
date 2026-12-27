import 'dart:io';

import 'vector_runner.dart';

void main(List<String> args) {
  final root = args.isEmpty ? Directory.current.path : args.first;
  for (final suite
      in {
        'assess': runAssessVectors,
        'recommend': runRecommendVectors,
        'merge': runMergeVectors,
      }.entries) {
    final report = suite.value(root);
    for (final f in report.failures) {
      stdout.writeln(
        'FAIL ${f.file} :: ${f.caseName}\n  ${f.problems.join('\n  ')}',
      );
    }
    stdout.writeln(
      '${suite.key} vectors: ${report.passed}/${report.total} passed',
    );
    if (report.failures.isNotEmpty) exitCode = 1;
  }
}
