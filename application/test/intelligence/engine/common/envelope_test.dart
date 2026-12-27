import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';

AnalyticResult _sample({
  Object? value = 1.5,
  DeploymentFlags flags = const DeploymentFlags(implemented: true, eligible: true, licenceOk: true, active: false),
}) =>
    AnalyticResult(
      modelId: 'm',
      outputId: 'o',
      methodId: 'meth',
      methodVersion: '1.0',
      configVersion: 'c1',
      outputClass: OutputClass.deterministicCalc,
      scientificEligibility: ScientificEligibility.personalDeterministic,
      availabilityStatus: AvailabilityStatus.available,
      deploymentFlags: flags,
      calculatedAtUtc: DateTime.utc(2026, 12, 1, 8),
      provenance: Provenance(inputsHash: 'abc', pendingChanges: 0),
      value: value,
      unit: 'kg',
      reasonCodes: const ['A'],
      disclosureIds: const ['D1'],
    );

void main() {
  group('wire values', () {
    test('availability', () {
      expect(AvailabilityStatus.values.map((e) => e.wire),
          ['available', 'limited', 'insufficient', 'abstained', 'disabled', 'unavailable']);
    });
    test('output class', () {
      expect(OutputClass.values.map((e) => e.wire), [
        'measured',
        'deterministic_calc',
        'statistical_baseline',
        'formula_estimate',
        'rule_observation',
        'research_prediction',
      ]);
    });
    test('scientific eligibility', () {
      expect(ScientificEligibility.values.map((e) => e.wire), [
        'personal_deterministic',
        'personal_provisional_restricted',
        'personal_baseline',
        'descriptive_only',
        'research_only',
      ]);
    });
    test('unknown wire values fail explicitly', () {
      expect(AvailabilityStatus.tryParse('nope'), isNull);
      expect(() => OutputClass.parse('nope'), throwsFormatException);
    });
  });

  group('AnalyticResult', () {
    test('round trips through JSON text', () {
      final r = _sample();
      final back = AnalyticResult.fromJson(jsonDecode(jsonEncode(r.toJson())));
      expect(jsonEncode(back.toJson()), jsonEncode(r.toJson()));
    });

    test('emits explicit nulls and the four flag names', () {
      final j = _sample(value: null).toJson();
      expect(j.containsKey('value'), isTrue);
      expect(j['value'], isNull);
      expect((j['deployment_flags'] as Map).keys, containsAll(['implemented', 'eligible', 'licence_ok', 'active']));
      expect(j['availability_status'], 'available');
    });

    test('deployment flags are independent', () {
      const a = DeploymentFlags(implemented: true, eligible: false, licenceOk: true, active: false);
      expect(a.allPass, isFalse);
      expect(a.toJson()['eligible'], false);
      expect(a.toJson()['implemented'], true);
      expect(DeploymentFlags.none.allPass, isFalse);
    });

    test('rejects non-finite values', () {
      expect(() => _sample(value: double.nan), throwsArgumentError);
      expect(() => _sample(value: double.infinity), throwsArgumentError);
    });

    test('zero is kept distinct from missing', () {
      expect(_sample(value: 0).toJson()['value'], 0);
      expect(_sample(value: null).toJson()['value'], isNull);
    });

    test('unavailable factory has no value', () {
      final r = AnalyticResult.unavailable(
        modelId: 'm',
        outputId: 'o',
        methodId: 'meth',
        methodVersion: '1',
        configVersion: 'c',
        outputClass: OutputClass.formulaEstimate,
        scientificEligibility: ScientificEligibility.personalProvisionalRestricted,
        deploymentFlags: DeploymentFlags.none,
        calculatedAtUtc: DateTime.utc(2026, 1, 1),
        provenance: Provenance(),
        reasonCodes: const ['ARTIFACT_CHECKSUM_MISMATCH'],
      );
      expect(r.availabilityStatus, AvailabilityStatus.unavailable);
      expect(r.value, isNull);
    });

    test('fromJson rejects a missing required field and an unknown enum', () {
      final j = Map<String, Object?>.from(_sample().toJson());
      final missing = Map<String, Object?>.from(j)..remove('method_id');
      expect(() => AnalyticResult.fromJson(missing), throwsFormatException);
      final bad = Map<String, Object?>.from(j)..['output_class'] = 'mystery';
      expect(() => AnalyticResult.fromJson(bad), throwsFormatException);
    });
  });
}
