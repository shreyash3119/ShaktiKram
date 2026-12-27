import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';
import 'package:shaktikram/features/intelligence/engine/common/canonical_json.dart';
import 'package:shaktikram/features/intelligence/engine/config/tolerance_spec.dart';

import 'support/parity.dart';
import 'support/parity_runner.dart';

void main() {
  group('Fixture discovery and pending-implementation reporting', () {
    test(
      'discovers all 11 fixture files (88 cases) with verified manifests and reports pending',
      () {
        final fixtures = discoverFixtures(resolveParityRoot());
        expect(fixtures, hasLength(11));

        final countsByModel = <String, int>{};
        for (final ref in fixtures) {
          countsByModel[ref.modelId] =
              (countsByModel[ref.modelId] ?? 0) + ref.caseCount;
        }
        expect(countsByModel, <String, int>{
          'm1': 41,
          'm2': 13,
          'm3': 15,
          'm4': 19,
        });

        final registry = ParityHandlerRegistry();
        final report = runParitySuite(fixtures, registry);

        // No silent skips and no mock passes for unimplemented model engines.
        expect(report.total, 88);
        expect(report.passed, isEmpty);
        expect(report.failed, isEmpty);
        expect(report.pending, hasLength(88));
        expect(report.hasFailures, isFalse);
        expect(report.isFullyImplemented, isFalse);
      },
    );

    test(
      'handler registry supports function handlers, case overrides, failures and duplicate guard',
      () {
        final fixtures = discoverFixtures(
          resolveParityRoot(),
          modelIds: const <String>['m1'],
        );
        final relOnly = fixtures
            .where((f) => f.fileName == 'relative_strength.json')
            .toList(growable: false);

        final registry = ParityHandlerRegistry();
        registry.registerFunction('m1', 'compute_relative_strength', (
          input,
          manifest,
          fixture,
        ) {
          final s = input['strength_kg'];
          final bm = input['body_mass_kg'];
          if (s is num && bm is num && bm > 0) {
            return <String, Object?>{
              'f04_rel_strength': s.toDouble() / bm.toDouble(),
              'availability_status': 'available',
            };
          }
          return <String, Object?>{
            'f04_rel_strength': null,
            'availability_status': 'abstained',
          };
        });

        expect(
          () => registry.registerFunction(
            'm1',
            'compute_relative_strength',
            (input, manifest, fixture) => <String, Object?>{},
          ),
          throwsArgumentError,
        );

        final passReport = runParitySuite(relOnly, registry);
        expect(passReport.total, 3);
        expect(passReport.passed, hasLength(3));
        expect(passReport.failed, isEmpty);
        expect(passReport.pending, isEmpty);
        expect(passReport.isFullyImplemented, isTrue);

        final overrideRegistry = ParityHandlerRegistry()
          ..registerCase('m1', 'compute_relative_strength', 'rel_valid', (
            input,
            manifest,
            fixture,
          ) {
            throw StateError('boom');
          });
        final mixedReport = runParitySuite(relOnly, overrideRegistry);
        expect(mixedReport.failed, hasLength(1));
        expect(mixedReport.failed.single.error, contains('boom'));
        expect(mixedReport.pending, hasLength(2));
      },
    );
  });

  group('ToleranceSpec and exact comparison integration', () {
    test('converts ToleranceSpec kinds into parity Tolerance rules', () {
      final exact = toParityTolerance(const ToleranceSpec.exact());
      expect(compareParity(1, 1.0, tolerance: exact), isNotEmpty);

      final abs = toParityTolerance(
        ToleranceSpec.fromJson(const <String, Object?>{
          'kind': 'abs',
          'abs_tol': 1e-4,
        }),
      );
      expect(
        compareParity(
          const <String, Object?>{'slope_pct_per_month': 0.0},
          const <String, Object?>{'slope_pct_per_month': 1e-4},
          tolerance: abs,
        ),
        isEmpty,
      );
      expect(
        compareParity(
          const <String, Object?>{'slope_pct_per_month': 0.0},
          const <String, Object?>{'slope_pct_per_month': 2e-4},
          tolerance: abs,
        ),
        isNotEmpty,
      );

      final combo = toParityTolerance(
        ToleranceSpec.fromJson(const <String, Object?>{
          'kind': 'max_abs_rel',
          'abs_tol': 1e-6,
          'rel_tol': 1e-6,
        }),
      );
      expect(compareParity(1000000.0, 1000001.0, tolerance: combo), isEmpty);
      expect(
        compareParity(1000000.0, 1000001.5, tolerance: combo),
        isNotEmpty,
      );
    });

    test(
      'enforces exact categorical, integer, boolean, date, checksum and null-vs-missing checks',
      () {
        final expected = <String, Object?>{
          'primary_rule_id': 'R2_DATA_SUFFICIENCY',
          'reason_codes': <String>['BREAK_CONTEXT_ACTIVE'],
          'recommendation_eligible': false,
          'evidence_tier': 'OBSERVED',
          'local_date': '2026-12-09',
          'age_years': 21,
          'pending_changes': 0,
          'artifact_sha256':
              'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3',
          'value': null,
        };
        final actual = <String, Object?>{
          'primary_rule_id': 'R3_BREAK',
          'reason_codes': <String>[],
          'recommendation_eligible': true,
          'evidence_tier': 'INFERRED',
          'local_date': '2026-12-10',
          'age_years': 21.0,
          'pending_changes': 0.0,
          'artifact_sha256':
              'F8520F924B88B6A39AFD9B5124AC61DE8AB9E8DEF4444B568D4425356BA0C9E3',
          // value intentionally omitted (missing != null)
        };

        final diffs = compareParity(
          expected,
          actual,
          exactFields: ParityExactFields.all,
        );
        expect(diffs, hasLength(9));
        expect(diffs.any((d) => d.endsWith('.value: missing')), isTrue);
      },
    );
  });

  group('Shared AnalyticResult and canonical hashing compatibility', () {
    test(
      'serializes AnalyticResult losslessly including R3 annotation pattern',
      () {
        final result = AnalyticResult(
          modelId: 'm3',
          outputId: 'r1_r6_muscle_rules',
          methodId: 'm3_rules_v1',
          methodVersion: '1.0',
          configVersion: '1.1',
          outputClass: OutputClass.ruleObservation,
          scientificEligibility: ScientificEligibility.descriptiveOnly,
          availabilityStatus: AvailabilityStatus.available,
          evidenceTier: 'OBSERVED',
          recommendationEligible: false,
          deploymentFlags: const DeploymentFlags(
            implemented: true,
            eligible: false,
            licenceOk: true,
            active: false,
          ),
          value: const <String, Object?>{
            'primary_rule_id': 'R2_DATA_SUFFICIENCY',
          },
          calculatedAtUtc: DateTime.utc(2026, 12, 23, 10, 32, 2),
          reasonCodes: const <String>['BREAK_CONTEXT_ACTIVE'],
          restrictionCodes: const <String>['D_F06_CONDITIONAL'],
          disclosureIds: const <String>['disc_01'],
          provenance: Provenance(
            inputsHash: computeInputsHash(
              methodId: 'm3_rules_v1',
              methodVersion: '1.0',
              configVersion: '1.1',
              inputs: const <String, Object?>{'sets': 2.0, 'date': '2026-12-09'},
            ),
            pendingChanges: 0,
            syncIncomplete: false,
            sourceCounts: const <String, int>{'sets': 2},
            firstObservationDate: '2026-12-01',
            lastObservationDate: '2026-12-09',
          ),
        );

        final expectedJson = jsonDecode(jsonEncode(result.toJson())) as JsonMap;
        expect(
          compareAnalyticResultJson(expectedJson, result),
          isEmpty,
        );

        // Integral doubles normalize to integers in canonical JSON hashing.
        expect(
          canonicalJson(const <String, Object?>{'b': 2.0, 'a': 1}),
          '{"a":1,"b":2}',
        );
      },
    );
  });
}
