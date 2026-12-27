import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_composer_providers.dart';
import 'package:shaktikram/features/intelligence/engine/config/gate_resolution.dart';
import 'package:shaktikram/features/intelligence/engine/config/intelligence_config.dart';

void main() {
  test('IT-02 v1.2 candidate parses cleanly with 0 cross-ref mismatches and preserves fail-closed gates', () {
    final root = Directory('../docs/intelligence/it02_v1.2_candidate');
    expect(root.existsSync(), isTrue);

    final cfg = IntelligenceConfig.parse(
      registryJson: File('${root.path}/method_registry_v1.2.json')
          .readAsStringSync(),
      restrictionsJson: File('${root.path}/restriction_config_v1.2.json')
          .readAsStringSync(),
      disclosuresJson: File('${root.path}/disclosures_v1.0.json')
          .readAsStringSync(),
    ).value!;

    expect(cfg.registry.outputs, hasLength(19));
    expect(cfg.registry.skipped, isEmpty);
    expect(cfg.crossReferenceProblems(), isEmpty);

    final alias = cfg.registry.find('m1', 'f07_volume_f08_intensity_f09_freq')!;
    expect(alias.groupedAliasFor, const <String>[
      'f07_session_volume_load_kg',
      'f08_relative_intensity',
      'f09_exposure_frequency',
    ]);

    // Production activation flag stays strictly false across all 19 outputs.
    for (final o in cfg.registry.outputs) {
      expect(
        o.deploymentFlags.active,
        isFalse,
        reason: '${o.key} must stay active=false in candidate v1.2',
      );
      expect(
        o.recommendationEligible,
        isFalse,
        reason: '${o.key} must stay recommendationEligible=false',
      );
      expect(
        resolveOutputGates(o.gateIds, cfg.restrictions).unresolvedGateIds,
        isEmpty,
      );
    }

    // Only the 2 outputs with zero blocking gates satisfy direct gate evaluation.
    final eligible = <String>[
      for (final o in cfg.registry.outputs)
        if (evaluateDirectOutputGate(
          modelId: o.modelId,
          outputId: o.outputId,
          registry: cfg.registry,
          restrictions: cfg.restrictions,
        ))
          o.key,
    ];
    expect(
      eligible,
      unorderedEquals(const <String>[
        'm2/checkin_descriptive_summary',
        'm4/bmi_whtr_weight_trends',
      ]),
    );

    // Unknown/malformed gate override still fails closed.
    expect(
      evaluateDirectOutputGate(
        modelId: 'm4',
        outputId: 'bmi_whtr_weight_trends',
        registry: cfg.registry,
        restrictions: cfg.restrictions,
        overrideGateIds: const <String>['UNKNOWN_GATE'],
      ),
      isFalse,
    );
  });
}
