import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/m2_recovery/m2_engine.dart';

import '../../support/m1_m4_parity_handlers.dart';
import '../../support/m2_m3_parity_handlers.dart';
import '../../support/parity_runner.dart';

void main() {
  test('M2 parity suite executes all 13 cases with zero failures', () {
    final handlers = ParityHandlerRegistry();
    registerM2ParityHandlers(handlers);

    final fixtures = discoverFixtures(
      resolveParityRoot(),
      modelIds: const <String>['m2'],
    );
    final report = runParitySuite(fixtures, handlers);
    expect(report.total, 13);
    expect(report.pending, isEmpty);
    expect(report.failed, isEmpty, reason: report.summary());
    expect(report.passed, hasLength(13));
  });

  test('M2RecoveryEngine keeps b1_b2_recovery_baselines disabled and summary descriptive', () {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync();
    final methodRegistry = MethodRegistry.parse(registryJson).value!;
    final engine = M2RecoveryEngine(registry: methodRegistry);

    final results = engine.evaluate(
      checkins: <CheckinInput>[
        CheckinInput(localDate: LocalDate(2026, 12, 8), energy: 4, soreness: 2),
        // Same-day day-resolution record MUST be excluded.
        CheckinInput(localDate: LocalDate(2026, 12, 9), energy: 1, soreness: 5),
      ],
      asOf: AsOf(
        instantUtc: DateTime.utc(2026, 12, 9, 12),
        localDate: LocalDate(2026, 12, 9),
      ),
      calculatedAtUtc: DateTime.utc(2026, 12, 9, 12),
    );

    expect(results, hasLength(2));
    final summary = results.singleWhere(
      (r) => r.outputId == 'checkin_descriptive_summary',
    );
    expect(summary.scientificEligibility, ScientificEligibility.descriptiveOnly);
    expect(
      (summary.value as Map<String, Object?>)['local_date'],
      '2026-12-08',
    );

    final baselines = results.singleWhere(
      (r) => r.outputId == 'b1_b2_recovery_baselines',
    );
    expect(baselines.availabilityStatus, AvailabilityStatus.disabled);
    expect(baselines.value, isNull);
    expect(baselines.deploymentFlags.active, isFalse);
    expect(baselines.deploymentFlags.eligible, isFalse);
    expect(baselines.deploymentFlags.licenceOk, isFalse);
  });

  test('full 4-model parity registry covers all 88/88 scientific fixture cases', () {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync();
    final methodRegistry = MethodRegistry.parse(registryJson).value!;

    final handlers = ParityHandlerRegistry();
    registerM1ParityHandlers(handlers, methodRegistry: methodRegistry);
    registerM2ParityHandlers(handlers);
    registerM3ParityHandlers(handlers);
    registerM4ParityHandlers(handlers, assetsRoot: assetsRoot);

    final report = runParitySuite(
      discoverFixtures(resolveParityRoot()),
      handlers,
    );
    expect(report.total, 88);
    expect(report.pending, isEmpty);
    expect(report.failed, isEmpty, reason: report.summary());
    expect(report.passed, hasLength(88));
  });
}
