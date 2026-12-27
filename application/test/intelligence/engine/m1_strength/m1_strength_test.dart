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

  group('M1 exercise-type confirmation and bodyweight regression', () {
    late MethodRegistry registry;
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
      registry = MethodRegistry.parse(registryJson).value!;
      engine = M1StrengthEngine(registry: registry);
    });

    test('adapts exact api_pull_changes Pull-ups record as confirmed bodyweight', () {
      final adapted = IntelligenceInputAdapter.adaptExercise(
        const <String, dynamic>{
          'id': '0ed1dde9-e535-dfbf-2f2e-8a77241ff470',
          'name': 'Pull-ups',
          'exercise_type': 'bodyweight',
          'type_confirmed_at': '2026-12-27T07:35:01.050625+00:00',
          'equipment_id': 'a065bc5f-0f57-93cd-b8de-bcefebcacce1',
        },
        equipmentTypesById: const <String, String>{
          'a065bc5f-0f57-93cd-b8de-bcefebcacce1': 'pull-up bar',
        },
      );
      expect(adapted.typeConfirmed, isTrue);
      expect(adapted.effectiveType, ExerciseKind.bodyweight);
    });

    test('confirmed bodyweight counts exposure frequency and never emits UNKNOWN_EXERCISE_TYPE', () {
      final bwExercise = const ExerciseInput(
        exerciseId: 'ex_pullups',
        typeConfirmed: true,
        declaredType: ExerciseKind.bodyweight,
        equipmentType: 'pull-up bar',
      );
      final sets = <SetInput>[
        SetInput(
          setId: 's1',
          sessionId: 'sess_1',
          sessionExerciseId: 'se_1',
          exerciseId: 'ex_pullups',
          sessionDate: LocalDate(2026, 12, 5),
          setOrder: 1,
          isWarmup: false,
          weightKg: null,
          reps: 8,
        ),
        SetInput(
          setId: 's2',
          sessionId: 'sess_2',
          sessionExerciseId: 'se_2',
          exerciseId: 'ex_pullups',
          sessionDate: LocalDate(2026, 12, 12),
          setOrder: 1,
          isWarmup: false,
          weightKg: 0.0,
          reps: 9,
        ),
        SetInput(
          setId: 's3',
          sessionId: 'sess_3',
          sessionExerciseId: 'se_3',
          exerciseId: 'ex_pullups',
          sessionDate: LocalDate(2026, 12, 19),
          setOrder: 1,
          isWarmup: false,
          weightKg: 0.0,
          reps: 10,
        ),
        SetInput(
          setId: 's4',
          sessionId: 'sess_4',
          sessionExerciseId: 'se_4',
          exerciseId: 'ex_pullups',
          sessionDate: LocalDate(2026, 12, 26),
          setOrder: 1,
          isWarmup: false,
          weightKg: 0.0,
          reps: 10,
        ),
      ];

      final results = engine.evaluateExercise(
        exerciseId: 'ex_pullups',
        exercise: bwExercise,
        sets: sets,
        bodyMeasurements: const <BodyMeasurementInput>[],
        formula: E1rmFormula.epley,
        asOf: asOf,
        calculatedAtUtc: calcUtc,
      );

      for (final r in results) {
        expect(
          r.reasonCodes,
          isNot(contains('UNKNOWN_EXERCISE_TYPE')),
          reason: '${r.outputId} must not report unconfirmed for confirmed bodyweight',
        );
      }

      final f01 = results.singleWhere((r) => r.outputId == 'f01_e1rm_kg');
      final f02 = results.singleWhere((r) => r.outputId == 'f02_session_best_e1rm_kg');
      final f07 = results.singleWhere((r) => r.outputId == 'f07_session_volume_load_kg');
      final f09 = results.singleWhere((r) => r.outputId == 'f09_exposure_frequency');
      expect(f01.availabilityStatus, AvailabilityStatus.abstained);
      expect(f01.reasonCodes, contains('ZERO_WEIGHT_BODYWEIGHT'));
      expect(f02.availabilityStatus, AvailabilityStatus.abstained);
      expect(f02.reasonCodes, contains('ZERO_WEIGHT_BODYWEIGHT'));
      expect(f07.availabilityStatus, AvailabilityStatus.abstained);
      expect(f07.reasonCodes, contains('ZERO_WEIGHT_BODYWEIGHT'));
      expect(f09.availabilityStatus, AvailabilityStatus.available);
      final f09Map = f09.value! as Map<Object?, Object?>;
      expect(f09Map['f09_exposures_28d'], 4);
      expect(f09Map['f09_exposures_7d'], 1);

      final obs = composer.compose(
        screen: IntelligenceScreen.progressStrength,
        results: results,
        flags: m1Flags,
        disclosureLookup: (_) => null,
      );
      final f01Obs = obs.singleWhere((o) => o.outputId == 'f01_e1rm_kg');
      expect(f01Obs.body, contains('unweighted bodyweight'));
      final f09Obs = obs.singleWhere((o) => o.outputId == 'f09_exposure_frequency');
      expect(f09Obs.body, contains('4 in 28d'));
    });

    test('confirmed weighted_bodyweight uses added load only without body mass', () {
      final results = engine.evaluateExercise(
        exerciseId: 'ex_wpu',
        exercise: const ExerciseInput(
          exerciseId: 'ex_wpu',
          typeConfirmed: true,
          declaredType: ExerciseKind.weightedBodyweight,
          equipmentType: 'pull-up bar',
        ),
        sets: <SetInput>[
          SetInput(
            setId: 's1',
            sessionId: 'sess_1',
            sessionExerciseId: 'se_1',
            exerciseId: 'ex_wpu',
            sessionDate: LocalDate(2026, 12, 20),
            setOrder: 1,
            isWarmup: false,
            weightKg: 10.0,
            reps: 5,
          ),
        ],
        bodyMeasurements: <BodyMeasurementInput>[
          BodyMeasurementInput(
            measurementId: 'bm_1',
            type: 'weight',
            localDate: LocalDate(2026, 12, 20),
            value: 75.0,
          ),
        ],
        formula: E1rmFormula.epley,
        asOf: asOf,
        calculatedAtUtc: calcUtc,
      );

      final f02 = results.singleWhere((r) => r.outputId == 'f02_session_best_e1rm_kg');
      final f07 = results.singleWhere((r) => r.outputId == 'f07_session_volume_load_kg');
      expect(f02.availabilityStatus, AvailabilityStatus.available);
      expect(f02.value! as double, closeTo(10.0 * (1.0 + 5.0 / 30.0), 1e-6));
      expect(f07.value! as double, closeTo(50.0, 1e-6));
    });

    test('unconfirmed Back extension stays abstained with UNKNOWN_EXERCISE_TYPE', () {
      final results = engine.evaluateExercise(
        exerciseId: '1be0bd5b-6e69-7037-76db-d25909a5e6d8',
        exercise: const ExerciseInput(
          exerciseId: '1be0bd5b-6e69-7037-76db-d25909a5e6d8',
          typeConfirmed: false,
          declaredType: ExerciseKind.weighted,
          equipmentType: 'bodyweight',
        ),
        sets: <SetInput>[
          SetInput(
            setId: 's1',
            sessionId: 'sess_1',
            sessionExerciseId: 'se_1',
            exerciseId: '1be0bd5b-6e69-7037-76db-d25909a5e6d8',
            sessionDate: LocalDate(2026, 12, 20),
            setOrder: 1,
            isWarmup: false,
            weightKg: 10.0,
            reps: 12,
          ),
        ],
        bodyMeasurements: const <BodyMeasurementInput>[],
        formula: E1rmFormula.epley,
        asOf: asOf,
        calculatedAtUtc: calcUtc,
      );

      final f01 = results.singleWhere((r) => r.outputId == 'f01_e1rm_kg');
      final f02 = results.singleWhere((r) => r.outputId == 'f02_session_best_e1rm_kg');
      expect(f01.availabilityStatus, AvailabilityStatus.abstained);
      expect(f01.reasonCodes, contains('UNKNOWN_EXERCISE_TYPE'));
      expect(f02.availabilityStatus, AvailabilityStatus.abstained);
      expect(f02.reasonCodes, contains('UNKNOWN_EXERCISE_TYPE'));

      final obs = composer.compose(
        screen: IntelligenceScreen.progressStrength,
        results: results,
        flags: m1Flags,
        disclosureLookup: (_) => null,
      );
      final f01Obs = obs.singleWhere((o) => o.outputId == 'f01_e1rm_kg');
      expect(f01Obs.body, 'Abstained: exercise type is not yet explicitly confirmed.');
    });

    test('reproduces phone DB fixture: historical sets predating type_confirmed_at', () {
      const confirmedAt = '2026-12-27T07:35:01.050625+00:00';
      const pullUpsId = '0ed1dde9-e535-dfbf-2f2e-8a77241ff470';
      const pullUpSingularId = '0ed1dde9-0000-0000-0000-000000000001';
      const chestDipsId = '8369ef1d-0b05-712d-05c7-946b9ffa2c68';
      const hangingKneeRaiseId = '9bd5271f-c760-5327-42ee-2f7550ce89fa';
      const backExtensionId = '1be0bd5b-6e69-7037-76db-d25909a5e6d8';
      const equipBarId = 'a065bc5f-0f57-93cd-b8de-bcefebcacce1';
      const equipBwId = 'b065bc5f-0f57-93cd-b8de-bcefebcacce2';

      final equipmentTypes = <String, String>{
        equipBarId: 'pull-up bar',
        equipBwId: 'bodyweight',
      };

      final exerciseRows = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': pullUpsId,
          'name': 'Pull-ups',
          'exercise_type': 'bodyweight',
          'type_confirmed_at': confirmedAt,
          'equipment_id': equipBarId,
          'deleted_at': null,
        },
        <String, dynamic>{
          'id': pullUpSingularId,
          'name': 'Pull-up',
          'exercise_type': 'bodyweight',
          'type_confirmed_at': confirmedAt,
          'equipment_id': equipBarId,
          'deleted_at': null,
        },
        <String, dynamic>{
          'id': chestDipsId,
          'name': 'Chest dips',
          'exercise_type': 'bodyweight',
          'type_confirmed_at': confirmedAt,
          'equipment_id': equipBwId,
          'deleted_at': null,
        },
        <String, dynamic>{
          'id': hangingKneeRaiseId,
          'name': 'Hanging knee raise',
          'exercise_type': 'bodyweight',
          'type_confirmed_at': confirmedAt,
          'equipment_id': equipBarId,
          'deleted_at': null,
        },
        <String, dynamic>{
          'id': backExtensionId,
          'name': 'Back extension',
          'exercise_type': 'weighted',
          'type_confirmed_at': null,
          'equipment_id': equipBwId,
          'deleted_at': null,
        },
      ];

      final exercisesById = <String, ExerciseInput>{
        for (final row in exerciseRows)
          row['id'] as String: IntelligenceInputAdapter.adaptExercise(
            row,
            equipmentTypesById: equipmentTypes,
          ),
      };

      final sessionsById = <String, Map<String, dynamic>>{};
      final seById = <String, Map<String, dynamic>>{};
      final setRows = <Map<String, dynamic>>[];

      void addHistory({
        required String prefix,
        required String exerciseId,
        required List<String> dates,
        required List<List<double?>> sessionWeights,
      }) {
        for (var i = 0; i < dates.length; i++) {
          final sessId = '${prefix}_sess_$i';
          final seId = '${prefix}_se_$i';
          sessionsById[sessId] = <String, dynamic>{
            'id': sessId,
            'local_date': dates[i],
            'status': 'completed',
            'deleted_at': null,
          };
          seById[seId] = <String, dynamic>{
            'id': seId,
            'session_id': sessId,
            'exercise_id': exerciseId,
            'deleted_at': null,
          };
          final weights = sessionWeights[i];
          for (var j = 0; j < weights.length; j++) {
            setRows.add(<String, dynamic>{
              'id': '${prefix}_set_${i}_$j',
              'session_id': sessId,
              'session_exercise_id': seId,
              'exercise_id': exerciseId,
              'set_number': j + 1,
              'set_type': 'working',
              'weight_kg': weights[j],
              'reps': 10,
              'recorded_at': '${dates[i]}T12:00:00Z',
              'deleted_at': null,
            });
          }
        }
      }

      // All historical workouts strictly predate type_confirmed_at (2026-12-27T07:35:01Z).
      addHistory(
        prefix: 'pu',
        exerciseId: pullUpsId,
        dates: const ['2026-12-03', '2026-12-10', '2026-12-17', '2026-12-24'],
        sessionWeights: const [
          [null, 0.0],
          [0.0, 0.0],
          [0.0, 0.0],
          [0.0, 0.0, 0.0],
        ],
      ); // 4 sessions, 9 sets
      addHistory(
        prefix: 'cd',
        exerciseId: chestDipsId,
        dates: const ['2026-12-02', '2026-12-08', '2026-12-14', '2026-12-20', '2026-12-25'],
        sessionWeights: const [
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0],
        ],
      ); // 5 sessions, 14 sets
      addHistory(
        prefix: 'hkr',
        exerciseId: hangingKneeRaiseId,
        dates: const [
          '2026-12-01',
          '2026-12-05',
          '2026-12-09',
          '2026-12-13',
          '2026-12-17',
          '2026-12-21',
          '2026-12-25',
        ],
        sessionWeights: const [
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
          [0.0, 0.0, 0.0],
        ],
      ); // 7 sessions, 21 sets
      addHistory(
        prefix: 'be',
        exerciseId: backExtensionId,
        dates: const [
          '2026-12-02',
          '2026-12-07',
          '2026-12-12',
          '2026-12-17',
          '2026-12-21',
          '2026-12-25',
        ],
        sessionWeights: const [
          [0.0, 0.0],
          [0.0, 10.0],
          [10.0, 10.0],
          [12.5, 12.5],
          [15.0, 15.0],
          [15.0, 15.0],
        ],
      ); // 6 sessions, 12 sets (9 positive, 3 zero)

      final sets = IntelligenceInputAdapter.adaptSets(
        setRows,
        sessionsById: sessionsById,
        sessionExercisesById: seById,
      );

      for (final entry in <String, int>{
        pullUpsId: 4,
        chestDipsId: 5,
        hangingKneeRaiseId: 7,
      }.entries) {
        final results = engine.evaluateExercise(
          exerciseId: entry.key,
          exercise: exercisesById[entry.key]!,
          sets: sets,
          bodyMeasurements: const <BodyMeasurementInput>[],
          formula: E1rmFormula.epley,
          asOf: asOf,
          calculatedAtUtc: calcUtc,
        );
        for (final r in results) {
          expect(
            r.reasonCodes,
            isNot(contains('UNKNOWN_EXERCISE_TYPE')),
            reason: '${entry.key}/${r.outputId} must recognize post-workout confirmation',
          );
        }
        expect(
          results.singleWhere((r) => r.outputId == 'f01_e1rm_kg').reasonCodes,
          contains('ZERO_WEIGHT_BODYWEIGHT'),
        );
        expect(
          results.singleWhere((r) => r.outputId == 'f02_session_best_e1rm_kg').reasonCodes,
          contains('ZERO_WEIGHT_BODYWEIGHT'),
        );
        final f09 = results.singleWhere((r) => r.outputId == 'f09_exposure_frequency');
        expect(f09.availabilityStatus, AvailabilityStatus.available);
        expect((f09.value! as Map<Object?, Object?>)['f09_exposures_28d'], entry.value);

        final obs = composer.compose(
          screen: IntelligenceScreen.progressStrength,
          results: results,
          flags: m1Flags,
          disclosureLookup: (_) => null,
        );
        expect(
          obs.any((o) => o.body.contains('not yet explicitly confirmed')),
          isFalse,
        );
        expect(
          obs.singleWhere((o) => o.outputId == 'f09_exposure_frequency').availabilityStatus,
          AvailabilityStatus.available,
        );
      }

      // Near-duplicate singular Pull-up remains separate and confirmed (0 sets).
      final pullUpResults = engine.evaluateExercise(
        exerciseId: pullUpSingularId,
        exercise: exercisesById[pullUpSingularId]!,
        sets: sets,
        bodyMeasurements: const <BodyMeasurementInput>[],
        formula: E1rmFormula.epley,
        asOf: asOf,
        calculatedAtUtc: calcUtc,
      );
      for (final r in pullUpResults) {
        expect(r.reasonCodes, isNot(contains('UNKNOWN_EXERCISE_TYPE')));
      }
      expect(
        pullUpResults.singleWhere((r) => r.outputId == 'f09_exposure_frequency').availabilityStatus,
        AvailabilityStatus.insufficient,
      );

      // Back extension remains intentionally unconfirmed with all 12 sets preserved.
      final beResults = engine.evaluateExercise(
        exerciseId: backExtensionId,
        exercise: exercisesById[backExtensionId]!,
        sets: sets,
        bodyMeasurements: const <BodyMeasurementInput>[],
        formula: E1rmFormula.epley,
        asOf: asOf,
        calculatedAtUtc: calcUtc,
      );
      final beF01 = beResults.singleWhere((r) => r.outputId == 'f01_e1rm_kg');
      final beF02 = beResults.singleWhere((r) => r.outputId == 'f02_session_best_e1rm_kg');
      expect(beF01.availabilityStatus, AvailabilityStatus.abstained);
      expect(beF01.reasonCodes, contains('UNKNOWN_EXERCISE_TYPE'));
      expect(beF02.availabilityStatus, AvailabilityStatus.abstained);
      expect(beF02.reasonCodes, contains('UNKNOWN_EXERCISE_TYPE'));
      expect(beF01.provenance.sourceCounts['sets'], 12);
    });
  });
}
