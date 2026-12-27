import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/m1_strength/m1_engine.dart';
import 'package:shaktikram/features/intelligence/engine/m1_strength/m1_formulas.dart';

import '../../support/m1_m4_parity_handlers.dart';
import '../../support/parity_runner.dart';

void main() {
  test('M1 parity suite executes all 41 cases with zero failures', () {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync();
    final methodRegistry = MethodRegistry.parse(registryJson).value!;

    final handlers = ParityHandlerRegistry();
    registerM1ParityHandlers(handlers, methodRegistry: methodRegistry);

    final fixtures = discoverFixtures(
      resolveParityRoot(),
      modelIds: const <String>['m1'],
    );
    final report = runParitySuite(fixtures, handlers);
    expect(report.total, 41);
    expect(report.pending, isEmpty);
    final detail = report.failed
        .map((f) => '${f.id}: err=${f.error} diffs=${f.differences}')
        .join('\n');
    expect(report.failed, isEmpty, reason: '${report.summary()}\n$detail');
    expect(report.passed, hasLength(41));
  });

  test('M1StrengthEngine emits all 10 registered outputs and keeps f14 disabled', () {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync();
    final methodRegistry = MethodRegistry.parse(registryJson).value!;
    final engine = M1StrengthEngine(registry: methodRegistry);

    final results = engine.evaluateExercise(
      exerciseId: 'ex_bench',
      exercise: const ExerciseInput(
        exerciseId: 'ex_bench',
        typeConfirmed: true,
        declaredType: ExerciseKind.weighted,
        equipmentType: 'barbell',
      ),
      sets: <SetInput>[
        SetInput(
          setId: 's1',
          sessionId: 'sess_1',
          sessionExerciseId: 'se_1',
          exerciseId: 'ex_bench',
          sessionDate: LocalDate(2026, 11, 1),
          setOrder: 1,
          isWarmup: false,
          weightKg: 80.0,
          reps: 5,
        ),
      ],
      bodyMeasurements: <BodyMeasurementInput>[
        BodyMeasurementInput(
          measurementId: 'bm_1',
          type: 'weight',
          localDate: LocalDate(2026, 11, 1),
          value: 75.0,
        ),
      ],
      formula: E1rmFormula.epley,
      asOf: AsOf(
        instantUtc: DateTime.utc(2026, 11, 2),
        localDate: LocalDate(2026, 11, 2),
      ),
      calculatedAtUtc: DateTime.utc(2026, 11, 2),
    );

    expect(results, hasLength(10));
    final f14 = results.singleWhere(
      (r) => r.outputId == 'f14_plateau_and_o3_hgbt',
    );
    expect(f14.availabilityStatus, AvailabilityStatus.disabled);
    expect(f14.scientificEligibility, ScientificEligibility.researchOnly);
    expect(f14.deploymentFlags.active, isFalse);
  });
}
