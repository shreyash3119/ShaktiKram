import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/adapters/intelligence_input_adapter.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/m1_strength/m1_engine.dart';
import 'package:shaktikram/features/intelligence/engine/m1_strength/m1_formulas.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_composer.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_feature_flags.dart';
import 'package:shaktikram/features/intelligence/presentation/intelligence_widgets.dart';

import '../support/parity_runner.dart';

void main() {
  late M1StrengthEngine engine;
  const composer = IntelligenceComposer();
  const m1Flags = IntelligenceFeatureFlags(m1StrengthAnalytics: true);
  final asOf = AsOf(
    instantUtc: DateTime.utc(2026, 12, 27, 8),
    localDate: LocalDate(2026, 12, 27),
  );
  final calcUtc = DateTime.utc(2026, 12, 27, 8);

  setUp(() {
    final assetsRoot = resolveAssetsRoot();
    final registryJson = File.fromUri(
      assetsRoot.uri.resolve('method_registry_v1.3.json'),
    ).readAsStringSync();
    engine = M1StrengthEngine(registry: MethodRegistry.parse(registryJson).value!);
  });

  List<ComposedObservation> composeFor({
    required ExerciseInput exercise,
    required List<SetInput> sets,
    List<BodyMeasurementInput> measurements = const <BodyMeasurementInput>[],
  }) {
    final results = engine.evaluateExercise(
      exerciseId: exercise.exerciseId,
      exercise: exercise,
      sets: sets,
      bodyMeasurements: measurements,
      formula: E1rmFormula.epley,
      asOf: asOf,
      calculatedAtUtc: calcUtc,
    );
    return composer.compose(
      screen: IntelligenceScreen.progressStrength,
      results: results,
      flags: m1Flags,
      disclosureLookup: (_) => null,
    );
  }

  test('confirmed bodyweight shows exposure frequency and non-repetitive restrictions in 4 slots', () {
    final exercise = IntelligenceInputAdapter.adaptExercise(
      const <String, dynamic>{
        'id': '0ed1dde9-e535-dfbf-2f2e-8a77241ff470',
        'exercise_type': 'bodyweight',
        'type_confirmed_at': '2026-12-27T07:35:01.050625+00:00',
      },
    );
    final sets = <SetInput>[
      for (final d in <LocalDate>[
        LocalDate(2026, 12, 3),
        LocalDate(2026, 12, 10),
        LocalDate(2026, 12, 17),
        LocalDate(2026, 12, 24),
      ])
        SetInput(
          setId: 's_${d.toString()}',
          sessionId: 'sess_${d.toString()}',
          sessionExerciseId: 'se_${d.toString()}',
          exerciseId: exercise.exerciseId,
          sessionDate: d,
          setOrder: 1,
          isWarmup: false,
          weightKg: 0.0,
          reps: 8,
        ),
    ];

    final all = composeFor(exercise: exercise, sets: sets);
    final selected = selectStrengthCardObservations(all, maxItems: 4);

    expect(selected, hasLength(4));
    expect(selected.first.outputId, 'f09_exposure_frequency');
    expect(selected.first.availabilityStatus, AvailabilityStatus.available);
    expect(selected.first.body, contains('4 in 28d'));
    // Unweighted bodyweight explanation retained once, not repeated across 3 slots.
    final bwNotes = selected
        .where((o) => o.reasonCodes.contains('ZERO_WEIGHT_BODYWEIGHT'))
        .toList();
    expect(bwNotes, hasLength(1));
    expect(
      selected.any((o) => o.outputId == 'f11_theil_sen_trend'),
      isTrue,
    );
    expect(
      selected.any((o) => o.reasonCodes.contains('UNKNOWN_EXERCISE_TYPE')),
      isFalse,
    );
    // Global composer ordering remains unchanged (dataSufficiency ahead of observation).
    expect(all.first.priority, ObservationPriority.dataSufficiency);
    expect(all.last.outputId, 'f09_exposure_frequency');
  });

  test('unconfirmed Back extension keeps UNKNOWN_EXERCISE_TYPE visible while showing eligible metrics', () {
    const backExt = ExerciseInput(
      exerciseId: '1be0bd5b-6e69-7037-76db-d25909a5e6d8',
      typeConfirmed: false,
      declaredType: ExerciseKind.weighted,
      equipmentType: 'bodyweight',
    );
    final sets = <SetInput>[
      SetInput(
        setId: 's1',
        sessionId: 'sess_1',
        sessionExerciseId: 'se_1',
        exerciseId: backExt.exerciseId,
        sessionDate: LocalDate(2026, 12, 20),
        setOrder: 1,
        isWarmup: false,
        weightKg: 0.0,
        reps: 12,
      ),
      SetInput(
        setId: 's2',
        sessionId: 'sess_2',
        sessionExerciseId: 'se_2',
        exerciseId: backExt.exerciseId,
        sessionDate: LocalDate(2026, 12, 25),
        setOrder: 1,
        isWarmup: false,
        weightKg: 15.0,
        reps: 12,
      ),
    ];

    final all = composeFor(exercise: backExt, sets: sets);
    final selected = selectStrengthCardObservations(all, maxItems: 4);

    expect(selected, hasLength(4));
    expect(selected.first.reasonCodes, contains('UNKNOWN_EXERCISE_TYPE'));
    expect(
      selected.first.body,
      'Abstained: exercise type is not yet explicitly confirmed.',
    );
    // Deduplicated: only one UNKNOWN_EXERCISE_TYPE row, freeing slots for f07/f09/f11.
    expect(
      selected.where((o) => o.reasonCodes.contains('UNKNOWN_EXERCISE_TYPE')),
      hasLength(1),
    );
    expect(
      selected.any((o) => o.outputId == 'f07_session_volume_load_kg'),
      isTrue,
    );
    expect(
      selected.any((o) => o.outputId == 'f09_exposure_frequency'),
      isTrue,
    );
  });

  test('confirmed weighted exercise preserves existing analytics presentation and ordering', () {
    const bench = ExerciseInput(
      exerciseId: 'ex_bench',
      typeConfirmed: true,
      declaredType: ExerciseKind.weighted,
      equipmentType: 'barbell',
    );
    final sets = <SetInput>[
      SetInput(
        setId: 's1',
        sessionId: 'sess_1',
        sessionExerciseId: 'se_1',
        exerciseId: bench.exerciseId,
        sessionDate: LocalDate(2026, 12, 1),
        setOrder: 1,
        isWarmup: false,
        weightKg: 80.0,
        reps: 5,
      ),
      SetInput(
        setId: 's2',
        sessionId: 'sess_2',
        sessionExerciseId: 'se_2',
        exerciseId: bench.exerciseId,
        sessionDate: LocalDate(2026, 12, 20),
        setOrder: 1,
        isWarmup: false,
        weightKg: 82.5,
        reps: 5,
      ),
    ];
    final bw = <BodyMeasurementInput>[
      BodyMeasurementInput(
        measurementId: 'bm_1',
        type: 'weight',
        localDate: LocalDate(2026, 12, 1),
        value: 75.0,
      ),
    ];

    final all = composeFor(exercise: bench, sets: sets, measurements: bw);
    final selected = selectStrengthCardObservations(all, maxItems: 4);

    expect(
      selected.map((o) => o.outputId).toList(),
      <String>[
        'f01_e1rm_kg',
        'f02_session_best_e1rm_kg',
        'f03_f05_f06_f10_personal_records',
        'f04_rel_strength',
      ],
    );
  });
}
