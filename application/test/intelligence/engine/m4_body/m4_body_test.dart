import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/m4_body/m4_engine.dart';

import '../../support/m1_m4_parity_handlers.dart';
import '../../support/parity_runner.dart';

const String _rfmSha =
    'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3';

void main() {
  test('RFM reports HEIGHT_STALE only past 365 days with the same estimate', () {
    final assets = resolveAssetsRoot().uri;
    final engine = M4BodyEngine(
      registry: MethodRegistry.parse(
        File.fromUri(assets.resolve('method_registry_v1.0.json')).readAsStringSync(),
      ).value!,
      expectedRfmSha256: _rfmSha,
    );
    final artifact = File.fromUri(
      assets.resolve('rfm_recal_inference_params_v1.0.json'),
    ).readAsBytesSync();
    final instant = DateTime.utc(2026, 12, 9);
    final date = LocalDate(2026, 12, 9);
    final results = [
      for (final days in [365, 366])
        engine.evaluate(
          measurements: [
            BodyMeasurementInput(
              measurementId: 'waist', type: 'waist', localDate: date,
              value: 82, unitProvenance: 'metric_kg_cm', observedAtUtc: instant,
            ),
          ],
          profileVersions: [
            ProfileInput(
              versionId: 'profile', effectiveFromUtc: instant.subtract(Duration(days: days)),
              heightCm: 174, sex: SexCode.male, dateOfBirth: LocalDate(1990, 1, 1),
            ),
          ],
          asOf: AsOf(instantUtc: instant, localDate: date),
          calculatedAtUtc: instant,
          rfmArtifactBytes: artifact,
        ).singleWhere((r) => r.outputId == 'rfm_recal_bf_fm_ffm'),
    ];
    expect(results.first.reasonCodes, isEmpty);
    expect(results.last.reasonCodes, ['HEIGHT_STALE']);
    expect(results.last.availabilityStatus, AvailabilityStatus.available);
    expect(results.last.value, isNotNull);
    expect(results.last.value, results.first.value);
  });

  test('M4 parity suite executes all 19 cases with zero failures', () {
    final handlers = ParityHandlerRegistry();
    registerM4ParityHandlers(handlers, assetsRoot: resolveAssetsRoot());

    final fixtures = discoverFixtures(
      resolveParityRoot(),
      modelIds: const <String>['m4'],
    );
    final report = runParitySuite(fixtures, handlers);
    expect(report.total, 19);
    expect(report.pending, isEmpty);
    expect(report.failed, isEmpty, reason: report.summary());
    expect(report.passed, hasLength(19));
  });

  test('M4BodyEngine keeps WHtR available when RFM artifact fails checksum', () {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync();
    final methodRegistry = MethodRegistry.parse(registryJson).value!;
    final engine = M4BodyEngine(
      registry: methodRegistry,
      expectedRfmSha256: _rfmSha,
    );

    final results = engine.evaluate(
      measurements: <BodyMeasurementInput>[
        BodyMeasurementInput(
          measurementId: 'w1',
          type: 'weight',
          localDate: LocalDate(2026, 12, 9),
          value: 73.0,
          unitProvenance: 'metric_kg_cm',
          observedAtUtc: DateTime.utc(2026, 12, 9, 12),
        ),
        BodyMeasurementInput(
          measurementId: 'wa1',
          type: 'waist',
          localDate: LocalDate(2026, 12, 9),
          value: 82.0,
          unitProvenance: 'metric_kg_cm',
          observedAtUtc: DateTime.utc(2026, 12, 9, 12),
        ),
      ],
      profileVersions: <ProfileInput>[
        ProfileInput(
          versionId: 'pv_01',
          effectiveFromUtc: DateTime.utc(2026, 9, 1),
          heightCm: 172.0,
        ),
        ProfileInput(
          versionId: 'pv_02',
          effectiveFromUtc: DateTime.utc(2026, 12, 9, 9, 59, 13),
          heightCm: 174.0,
          dateOfBirth: LocalDate(2005, 1, 1),
        ),
      ],
      asOf: AsOf(
        instantUtc: DateTime.utc(2026, 12, 10),
        localDate: LocalDate(2026, 12, 10),
      ),
      calculatedAtUtc: DateTime.utc(2026, 12, 10),
      rfmArtifactBytes: Uint8List.fromList(<int>[9, 9, 9]),
    );

    final anthro = results.singleWhere(
      (r) => r.outputId == 'bmi_whtr_weight_trends',
    );
    final rfm = results.singleWhere(
      (r) => r.outputId == 'rfm_recal_bf_fm_ffm',
    );
    expect(anthro.availabilityStatus, isNot(AvailabilityStatus.unavailable));
    expect(rfm.availabilityStatus, AvailabilityStatus.unavailable);
    expect(rfm.value, isNull);
    expect(rfm.reasonCodes, contains('ARTIFACT_CHECKSUM_MISMATCH'));
  });

  test('combined registry covers 60 M1/M4 handlers and keeps 28 M2/M3 pending', () {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync();
    final methodRegistry = MethodRegistry.parse(registryJson).value!;

    final handlers = ParityHandlerRegistry();
    registerM1ParityHandlers(handlers, methodRegistry: methodRegistry);
    registerM4ParityHandlers(handlers, assetsRoot: assetsRoot);

    final report = runParitySuite(
      discoverFixtures(resolveParityRoot()),
      handlers,
    );
    expect(report.total, 88);
    expect(report.passed, hasLength(60));
    expect(report.failed, isEmpty);
    expect(report.pending, hasLength(28));
  });
}
