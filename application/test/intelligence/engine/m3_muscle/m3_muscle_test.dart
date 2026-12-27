import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/m3_muscle/m3_engine.dart';

import '../../support/m2_m3_parity_handlers.dart';
import '../../support/parity_runner.dart';

void main() {
  test('M3 parity suite executes all 15 cases with zero failures', () {
    final handlers = ParityHandlerRegistry();
    registerM3ParityHandlers(handlers);

    final fixtures = discoverFixtures(
      resolveParityRoot(),
      modelIds: const <String>['m3'],
    );
    final report = runParitySuite(fixtures, handlers);
    expect(report.total, 15);
    expect(report.pending, isEmpty);
    expect(report.failed, isEmpty, reason: report.summary());
    expect(report.passed, hasLength(15));
  });

  test('M3MuscleEngine emits all 5 registered outputs and preserves disabled flags', () {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync();
    final methodRegistry = MethodRegistry.parse(registryJson).value!;
    final engine = M3MuscleEngine(registry: methodRegistry);

    final results = engine.evaluate(
      sets: <SetInput>[
        SetInput(
          setId: 's1',
          sessionId: 'sess_1',
          sessionExerciseId: 'se_1',
          exerciseId: 'ex_1',
          sessionDate: LocalDate(2026, 12, 1),
          setOrder: 1,
          isWarmup: false,
          weightKg: 80.0,
          reps: 8,
        ),
      ],
      context: MuscleContextInput(
        links: const <MuscleMapLink>[
          MuscleMapLink(
            exerciseId: 'ex_1',
            regionId: 'adductors',
            role: MuscleRole.primary,
            noBodyMapShape: true,
          ),
        ],
        events: <InterruptionEvent>[
          InterruptionEvent(
            eventId: 'ev_1',
            eventType: 'break',
            affectedRegionId: '',
            startDate: LocalDate(2026, 12, 1),
            endDate: LocalDate(2026, 12, 5),
          ),
        ],
      ),
      asOf: AsOf(
        instantUtc: DateTime.utc(2026, 12, 9),
        localDate: LocalDate(2026, 12, 9),
      ),
      calculatedAtUtc: DateTime.utc(2026, 12, 9),
    );

    expect(results, hasLength(5));
    for (final r in results) {
      // D-F06 remains conditional; M3 outputs stay eligible=false, active=false.
      expect(r.deploymentFlags.eligible, isFalse);
      expect(r.deploymentFlags.active, isFalse);
    }
    final rules = results.singleWhere(
      (r) => r.outputId == 'r1_r6_muscle_rules',
    );
    expect(rules.reasonCodes, contains('BREAK_CONTEXT_ACTIVE'));
  });
}
