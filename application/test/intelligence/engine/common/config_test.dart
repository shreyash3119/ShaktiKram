import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';
import 'package:shaktikram/features/intelligence/engine/config/disclosure_registry.dart';
import 'package:shaktikram/features/intelligence/engine/config/intelligence_config.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/config/restriction_config.dart';
import 'package:shaktikram/features/intelligence/engine/config/tolerance_spec.dart';

// Small synthetic documents. They mimic the shape of the IT-02 files and carry no scientific content.
Map<String, Object?> _output(String id, {Map<String, Object?>? patch}) => <String, Object?>{
      'model_id': 'mx',
      'output_id': id,
      'method_id': 'meth_$id',
      'method_version': '1.0',
      'config_id': 'cfg',
      'config_version': 'c1',
      'output_class': 'deterministic_calc',
      'scientific_eligibility': 'personal_deterministic',
      'allowed_availability_states': ['available', 'insufficient'],
      'evidence_tier': null,
      'recommendation_eligible': false,
      'reason_codes': ['R1'],
      'restriction_codes': <String>[],
      'disclosure_ids': ['D1'],
      'gate_ids': ['G1'],
      'uncertainty': {'kind': 'none'},
      'deployment_flags': {'implemented': true, 'eligible': true, 'licence_ok': true, 'active': false},
      'some_future_field': 42,
      ...?patch,
    };

String _registry(List<Object?> outputs, {String schema = 'skx_method_registry_v1.0'}) =>
    jsonEncode({'schema_version': schema, 'outputs': outputs});

void main() {
  group('MethodRegistry', () {
    test('parses outputs, tolerates unknown extra fields', () {
      final r = MethodRegistry.fromJson(jsonDecode(_registry([_output('a'), _output('b')])));
      expect(r.outputs.length, 2);
      final a = r.find('mx', 'a')!;
      expect(a.allows(AvailabilityStatus.available), isTrue);
      expect(a.allows(AvailabilityStatus.disabled), isFalse);
      expect(a.raw['some_future_field'], 42);
    });

    test('a new additive output needs no code change', () {
      final r = MethodRegistry.fromJson(jsonDecode(_registry([_output('brand_new_output_2027')])));
      expect(r.find('mx', 'brand_new_output_2027'), isNotNull);
    });

    test('v1.1 preserves both alias and explicit IDs and reports invalid entries', () {
      final alias = _output('group', patch: {
        'inputs': {'grouped_alias_for': ['a', 'b']},
      });
      String document(List<Object?> rows) => _registry(rows, schema: 'skx_method_registry_v1.1');
      final registry = MethodRegistry.parse(document([alias, _output('a'), _output('b')])).value!;
      expect(registry.find('mx', 'group')!.groupedAliasFor, ['a', 'b']);
      expect(registry.find('mx', 'a')!.outputId, 'a');
      expect(MethodRegistry.parse(document([alias, {}])).ok, isFalse);
    });

    test('an entry with an unknown enum value is skipped, the rest still loads', () {
      final r = MethodRegistry.fromJson(jsonDecode(_registry([
        _output('a'),
        _output('weird', patch: {'output_class': 'telepathy'}),
      ])));
      expect(r.outputs.map((o) => o.outputId), ['a']);
      expect(r.skipped.single.outputId, 'weird');
    });

    test('malformed top level and unsupported schema fail', () {
      expect(() => MethodRegistry.fromJson([]), throwsFormatException);
      expect(() => MethodRegistry.fromJson(jsonDecode(_registry([], schema: 'skx_method_registry_v2.0'))),
          throwsFormatException);
      expect(MethodRegistry.parse('{not json').ok, isFalse);
      expect(MethodRegistry.parse('{not json').error, isNotNull);
    });

    test('duplicate model/output is fatal', () {
      expect(() => MethodRegistry.fromJson(jsonDecode(_registry([_output('a'), _output('a')]))),
          throwsFormatException);
    });

    test('deployment flags are copied, never enabled', () {
      final o = MethodRegistry.fromJson(jsonDecode(_registry([_output('a')]))).outputs.single;
      expect(o.deploymentFlags.active, isFalse);
      final res = o.newResult(
        availability: AvailabilityStatus.available,
        calculatedAtUtc: DateTime.utc(2026, 12, 1),
        provenance: Provenance(),
        value: 1,
      );
      expect(res.deploymentFlags, o.deploymentFlags);
      expect(res.methodVersion, '1.0');
      expect(res.configVersion, 'c1');
      expect(res.disclosureIds, ['D1']);
    });
  });

  group('RestrictionConfig and disclosures', () {
    test('gates parse and are read-only data', () {
      final c = RestrictionConfig.fromJson({
        'schema_version': 'x',
        'gates': [
          {
            'gate_id': 'G1',
            'component': 'c',
            'type': 't',
            'eng_ok': false,
            'personal_active': false,
            'redistribution_ok': false,
          },
        ],
      });
      expect(c.gate('G1')!.personalActive, isFalse);
      expect(c.gate('nope'), isNull);
    });

    test('malformed gates fail', () {
      final gate = {'gate_id': 'G1', 'component': 'c', 'type': 't', 'eng_ok': 'yes', 'personal_active': false,
          'redistribution_ok': false};
      expect(() => RestrictionConfig.fromJson({'gates': [gate]}), throwsFormatException);
      final ok = {...gate, 'eng_ok': true};
      expect(() => RestrictionConfig.fromJson({'gates': [ok, ok]}), throwsFormatException);
      expect(RestrictionConfig.parse('[]').ok, isFalse);
    });

    test('disclosures map ids to text', () {
      final d = DisclosureRegistry.fromJson({'disclosures': {'D1': 'text'}});
      expect(d.textFor('D1'), 'text');
      expect(d.textFor('D2'), isNull);
      expect(() => DisclosureRegistry.fromJson({'disclosures': {'D1': 5}}), throwsFormatException);
    });
  });

  group('IntelligenceConfig', () {
    String restrictions(String id) => jsonEncode({
          'gates': [
            {'gate_id': id, 'component': 'c', 'type': 't', 'eng_ok': true, 'personal_active': true,
              'redistribution_ok': false},
          ],
        });
    final disclosures = jsonEncode({'disclosures': {'D1': 'text'}});

    test('consistent bundle has no problems', () {
      final r = IntelligenceConfig.parse(
        registryJson: _registry([_output('a')]),
        restrictionsJson: restrictions('G1'),
        disclosuresJson: disclosures,
      );
      expect(r.ok, isTrue);
      expect(r.value!.crossReferenceProblems(), isEmpty);
    });

    test('missing gate is reported, not thrown', () {
      final r = IntelligenceConfig.parse(
        registryJson: _registry([_output('a')]),
        restrictionsJson: restrictions('OTHER'),
        disclosuresJson: disclosures,
      );
      expect(r.value!.crossReferenceProblems().single, contains('unknown gate id G1'));
    });

    test('any bad file gives a failure result', () {
      final r = IntelligenceConfig.parse(
        registryJson: _registry([_output('a')]),
        restrictionsJson: 'nope',
        disclosuresJson: disclosures,
      );
      expect(r.ok, isFalse);
    });
  });

  group('ToleranceSpec', () {
    test('three kinds parse', () {
      expect(ToleranceSpec.fromJson({'kind': 'exact'}).kind, ToleranceKind.exact);
      final a = ToleranceSpec.fromJson({'kind': 'abs', 'abs_tol': 1e-4, 'unit': 'kg'});
      expect(a.absTol, 1e-4);
      expect(a.unit, 'kg');
      final m = ToleranceSpec.fromJson({'kind': 'max_abs_rel', 'abs_tol': 1e-6, 'rel_tol': 1e-6});
      expect(m.relTol, 1e-6);
    });
    test('invalid specs fail', () {
      expect(() => ToleranceSpec.fromJson({'kind': 'fuzzy'}), throwsFormatException);
      expect(() => ToleranceSpec.fromJson({'kind': 'abs'}), throwsFormatException);
      expect(() => ToleranceSpec.fromJson({'kind': 'abs', 'abs_tol': -1}), throwsFormatException);
    });
  });
}
