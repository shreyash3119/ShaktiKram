import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/adapters/intelligence_input_adapter.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/m2_recovery/m2_engine.dart';
import 'package:shaktikram/features/intelligence/engine/m3_muscle/m3_engine.dart';
import 'package:shaktikram/features/intelligence/engine/m4_body/m4_engine.dart';

import 'support/parity_runner.dart';

const String _rfmSha =
    'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3';

List<Map<String, String>> _readCsv(File file) {
  final lines = file
      .readAsLinesSync()
      .where((l) => l.trim().isNotEmpty)
      .toList(growable: false);
  final headers = lines.first.split(',');
  final rows = <Map<String, String>>[];
  for (var i = 1; i < lines.length; i++) {
    final values = lines[i].split(',');
    final row = <String, String>{};
    for (var c = 0; c < headers.length && c < values.length; c++) {
      row[headers[c].trim()] = values[c].trim();
    }
    rows.add(row);
  }
  return rows;
}

void main() {
  test('executes de-identified real_data export offline through M1-M4 adapters and engines', () {
    final parityRoot = resolveParityRoot();
    final realDir = Directory.fromUri(parityRoot.uri.resolve('real_data/'));
    final assetsRoot = resolveAssetsRoot();

    final registry = MethodRegistry.parse(
      File.fromUri(assetsRoot.uri.resolve('method_registry_v1.0.json'))
          .readAsStringSync(),
    ).value!;
    final rfmBytes = File.fromUri(
      assetsRoot.uri.resolve('rfm_recal_inference_params_v1.0.json'),
    ).readAsBytesSync();

    // 1. Exercises: all legacy rows lack confirmation -> resolve to unknown.
    final exerciseRows = _readCsv(
      File.fromUri(realDir.uri.resolve('real_exercises.csv')),
    );
    expect(exerciseRows.length, 151);
    for (final row in exerciseRows) {
      final ex = IntelligenceInputAdapter.adaptExercise(<String, dynamic>{
        'id': row['exercise_id'] ?? row['id'] ?? 'ex',
        'exercise_type': row['exercise_type'],
        'type_confirmed_at': row['type_confirmed_at'],
      });
      expect(ex.effectiveType, ExerciseKind.unknown);
    }

    // 2. Profile versions: causal lookup picks 172 cm before 2026-12-09T09:59:13Z,
    // and 174 cm from that instant onward.
    final profileRows = _readCsv(
      File.fromUri(realDir.uri.resolve('real_profile_versions.csv')),
    );
    final profiles = <ProfileInput>[
      for (final row in profileRows)
        if (IntelligenceInputAdapter.adaptProfileVersion(<String, dynamic>{
          'id': row['profile_version_id'] ?? row['version_id'] ?? row['id'],
          'effective_from': row['effective_from_utc'] ?? row['effective_from'],
          'effective_to': row['effective_to']?.isEmpty == true
              ? null
              : row['effective_to'],
          'height_cm': row['height_cm'],
          'date_of_birth': row['date_of_birth'],
          'body_weight_kg': row['body_weight_kg'],
        }) case final p?)
          p,
    ];
    expect(profiles, hasLength(2));
    expect(
      selectProfileVersion(profiles, DateTime.utc(2026, 11, 17, 12))?.heightCm,
      172.0,
    );
    expect(
      selectProfileVersion(profiles, DateTime.utc(2026, 12, 9, 12))?.heightCm,
      174.0,
    );

    // 3. Body measurements through M4 engine: BMI available on 172 cm (73 kg / 1.72^2 = 24.6755),
    // WHtR & RFM abstain cleanly (missing waist/sex in real export).
    final bmRows = _readCsv(
      File.fromUri(realDir.uri.resolve('real_body_measurements.csv')),
    );
    final measurements = <BodyMeasurementInput>[
      for (final row in bmRows)
        if (IntelligenceInputAdapter.adaptBodyMeasurement(<String, dynamic>{
          'id': row['measurement_id'] ?? row['id'] ?? 'bm',
          'measurement_type': row['measurement_type'] ?? row['type'] ?? 'weight',
          'value': row['value'],
          'local_date': row['local_date'],
          'occurred_at': row['observed_at_utc'] ?? row['occurred_at'],
        }) case final m?)
          m,
    ];
    expect(measurements, hasLength(2));
    final m4 = M4BodyEngine(registry: registry, expectedRfmSha256: _rfmSha)
        .evaluate(
      measurements: measurements,
      profileVersions: profiles,
      asOf: AsOf(
        instantUtc: DateTime.utc(2026, 12, 10),
        localDate: LocalDate(2026, 12, 10),
      ),
      calculatedAtUtc: DateTime.utc(2026, 12, 10),
      rfmArtifactBytes: rfmBytes,
    );
    final anthro = m4.singleWhere((r) => r.outputId == 'bmi_whtr_weight_trends');
    final rfm = m4.singleWhere((r) => r.outputId == 'rfm_recal_bf_fm_ffm');
    expect(
      (anthro.value as Map<Object?, Object?>)['bmi'],
      closeTo(24.675500270416443, 1e-6),
    );
    expect((anthro.value as Map<Object?, Object?>)['whtr'], isNull);
    expect(rfm.availabilityStatus, AvailabilityStatus.abstained);

    // 4. Sparse historical check-ins through M2 engine: descriptive-only,
    // no invented timestamp, baselines remain disabled.
    final ciRows = _readCsv(
      File.fromUri(realDir.uri.resolve('real_daily_checkins.csv')),
    );
    final checkins = <CheckinInput>[
      for (final row in ciRows)
        if (IntelligenceInputAdapter.adaptCheckin(<String, dynamic>{
          'local_date': row['local_date'],
          'energy': row['energy'],
          'sleep_quality': row['sleep_quality'],
          'soreness': row['soreness'],
          'fatigue': row['fatigue'],
          'motivation': row['motivation'],
          'stress': row['stress'],
        }) case final c?)
          c,
    ];
    final m2 = M2RecoveryEngine(registry: registry).evaluate(
      checkins: checkins,
      asOf: AsOf(
        instantUtc: DateTime.utc(2026, 12, 10),
        localDate: LocalDate(2026, 12, 10),
      ),
      calculatedAtUtc: DateTime.utc(2026, 12, 10),
    );
    final summary =
        m2.singleWhere((r) => r.outputId == 'checkin_descriptive_summary');
    final baselines =
        m2.singleWhere((r) => r.outputId == 'b1_b2_recovery_baselines');
    expect(summary.scientificEligibility, ScientificEligibility.descriptiveOnly);
    expect(baselines.availabilityStatus, AvailabilityStatus.disabled);

    // 5. Real workout sets exist (225 rows) and M3 stays non-active (D-F06 open).
    final setRows = _readCsv(
      File.fromUri(realDir.uri.resolve('real_workouts_sets.csv')),
    );
    expect(setRows.length, 225);
    final m3 = M3MuscleEngine(registry: registry).evaluate(
      sets: const <SetInput>[],
      context: const MuscleContextInput(),
      asOf: AsOf(
        instantUtc: DateTime.utc(2026, 12, 10),
        localDate: LocalDate(2026, 12, 10),
      ),
      calculatedAtUtc: DateTime.utc(2026, 12, 10),
    );
    for (final r in m3) {
      expect(r.deploymentFlags.eligible, isFalse);
      expect(r.deploymentFlags.active, isFalse);
    }
  });
}
