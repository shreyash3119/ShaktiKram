import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/config/app_config.dart';
import 'package:shaktikram/core/sync/server_capabilities.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_composer_providers.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';
import 'package:shaktikram/features/intelligence/engine/config/gate_resolution.dart';
import 'package:shaktikram/features/intelligence/engine/config/intelligence_config.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/config/restriction_config.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_composer.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_feature_flags.dart';

import 'support/parity_runner.dart';

void main() {
  test('reconciles all 13 IT-02 v1.1 gate cross-references fail-closed', () {
    final assets = resolveAssetsRoot();
    final cfg = IntelligenceConfig.parse(
      registryJson: File.fromUri(
        assets.uri.resolve('method_registry_v1.0.json'),
      ).readAsStringSync(),
      restrictionsJson: File.fromUri(
        assets.uri.resolve('restriction_config_v1.0.json'),
      ).readAsStringSync(),
      disclosuresJson: File.fromUri(
        assets.uri.resolve('disclosures_v1.0.json'),
      ).readAsStringSync(),
    ).value!;

    // Raw frozen assets still carry 13 naming mismatches (never silently hidden).
    expect(cfg.crossReferenceProblems(), hasLength(13));

    // Effective resolution reconciles all 12 gate refs to canonical gates and
    // records OD-08 as an owner-decision ref — zero unresolved gate IDs.
    for (final o in cfg.registry.outputs) {
      final res = resolveOutputGates(o.gateIds, cfg.restrictions);
      expect(
        res.unresolvedGateIds,
        isEmpty,
        reason: '${o.key} had unresolved gates: ${res.unresolvedGateIds}',
      );
      // Every restricted/open/conditional gate in IT-02 v1.1 stays inactive.
      // Outputs carrying only owner-decision info refs (e.g. OD-08 on BMI/WHtR)
      // have zero blocking rows in restriction_config_v1.0.json.
      if (res.resolvedGates.isNotEmpty) {
        expect(
          res.canActivate,
          isFalse,
          reason: '${o.key} must remain fail-closed while gates are open',
        );
      } else if (o.key == 'm4/bmi_whtr_weight_trends') {
        expect(res.ownerDecisionRefs, contains('OD-08_HEIGHT_CONFIRMED_174CM'));
      }
    }

    // D-E14 MUST expand to BOTH PMData and SoccerMon licence gates.
    final e14 = resolveOutputGates(const <String>['D-E14'], cfg.restrictions);
    expect(
      e14.resolvedGates.map((g) => g.gateId),
      containsAll(const <String>['D-E14_PMDATA', 'D-E14_SOCCERMON']),
    );
    expect(e14.canActivate, isFalse);

    // OD-08 is preserved as owner-decision reference.
    final od08 = resolveOutputGates(
      const <String>['OD-08_HEIGHT_CONFIRMED_174CM'],
      cfg.restrictions,
    );
    expect(od08.ownerDecisionRefs, contains('OD-08_HEIGHT_CONFIRMED_174CM'));
    expect(od08.unresolvedGateIds, isEmpty);
  });

  test('unknown or malformed gate fails closed without blocking unrelated valid output', () {
    final restrictions = RestrictionConfig.fromJson(const <String, Object?>{
      'gates': <Map<String, Object?>>[
        <String, Object?>{
          'gate_id': 'OK_GATE',
          'component': 'valid',
          'type': 'data',
          'eng_ok': true,
          'personal_active': true,
          'redistribution_ok': true,
        },
      ],
    });

    final unknown = resolveOutputGates(
      const <String>['UNKNOWN_LICENCE_GATE'],
      restrictions,
    );
    expect(unknown.canActivate, isFalse);
    expect(unknown.unresolvedGateIds, contains('UNKNOWN_LICENCE_GATE'));

    final composer = const IntelligenceComposer();
    const flags = IntelligenceFeatureFlags(
      m3Recommendations: true,
      m4BodyMetrics: true,
    );
    final blockedM3 = AnalyticResult(
      modelId: 'm3',
      outputId: 'r1_r6_muscle_rules',
      methodId: 'm3',
      methodVersion: '1.0',
      configVersion: '1.1',
      outputClass: OutputClass.ruleObservation,
      scientificEligibility: ScientificEligibility.descriptiveOnly,
      availabilityStatus: AvailabilityStatus.available,
      deploymentFlags: const DeploymentFlags(
        implemented: true,
        eligible: true,
        licenceOk: true,
        active: true,
      ),
      recommendationEligible: true,
      calculatedAtUtc: DateTime.utc(2026, 12, 24),
      provenance: Provenance(inputsHash: 'h1'),
    );
    final validM4 = AnalyticResult(
      modelId: 'm4',
      outputId: 'bmi_whtr_weight_trends',
      methodId: 'm4',
      methodVersion: '1.0',
      configVersion: '1.1',
      outputClass: OutputClass.deterministicCalc,
      scientificEligibility: ScientificEligibility.personalDeterministic,
      availabilityStatus: AvailabilityStatus.available,
      deploymentFlags: const DeploymentFlags(
        implemented: true,
        eligible: true,
        licenceOk: true,
        active: true,
      ),
      calculatedAtUtc: DateTime.utc(2026, 12, 24),
      provenance: Provenance(inputsHash: 'h2'),
      value: const <String, Object?>{'bmi': 24.1},
    );

    final out = composer.compose(
      screen: IntelligenceScreen.home,
      results: <AnalyticResult>[blockedM3, validM4],
      flags: flags,
      disclosureLookup: (_) => null,
      restrictions: restrictions,
      outputGateIds: const <String, List<String>>{
        'm3/r1_r6_muscle_rules': <String>['UNKNOWN_LICENCE_GATE'],
        'm4/bmi_whtr_weight_trends': <String>['OK_GATE'],
      },
    );

    final m3Obs = out.singleWhere((o) => o.outputId == 'r1_r6_muscle_rules');
    final m4Obs = out.singleWhere((o) => o.outputId == 'bmi_whtr_weight_trends');
    expect(m3Obs.recommendationEligible, isFalse);
    expect(m3Obs.priority, ObservationPriority.scientificRestriction);
    expect(m4Obs.priority, ObservationPriority.observation);
  });

  test('R5 direct presentation gate helper fails closed on unknown, missing, or inactive gates', () {
    final assets = resolveAssetsRoot();
    final cfg = IntelligenceConfig.parse(
      registryJson: File.fromUri(
        assets.uri.resolve('method_registry_v1.0.json'),
      ).readAsStringSync(),
      restrictionsJson: File.fromUri(
        assets.uri.resolve('restriction_config_v1.0.json'),
      ).readAsStringSync(),
      disclosuresJson: File.fromUri(
        assets.uri.resolve('disclosures_v1.0.json'),
      ).readAsStringSync(),
    ).value!;

    // Production defaults stay strictly off.
    const defaults = IntelligenceFeatureFlags.allInactive;
    expect(defaults.shadowModeEnabled, isFalse);
    expect(defaults.m1StrengthAnalytics, isFalse);
    expect(defaults.m2DescriptiveWellness, isFalse);
    expect(defaults.m3ExposureAnalytics, isFalse);
    expect(defaults.m3Recommendations, isFalse);
    expect(defaults.m4BodyMetrics, isFalse);
    expect(defaults.m4RfmEstimates, isFalse);
    expect(ServerCapabilities.legacy.supportsTypeConfirmedAt, isFalse);
    expect(ServerCapabilities.legacy.supportsCheckinOccurredAt, isFalse);
    expect(AppConfig.enableIt09AdditiveSync, isFalse);
    expect(AppConfig.it09AdditiveVerifiedUrl, isEmpty);
    expect(
      AppConfig.allowsIt09AdditiveSyncFor('https://laptop.tailnet.ts.net'),
      isFalse,
    );
    expect(
      AppConfig.allowsIt09AdditiveSyncFor(
        'https://laptop.tailnet.ts.net/',
        enabled: true,
        verifiedUrl: 'https://laptop.tailnet.ts.net:443',
      ),
      isTrue,
    );
    expect(
      AppConfig.allowsIt09AdditiveSyncFor(
        'https://other.tailnet.ts.net',
        enabled: true,
        verifiedUrl: 'https://laptop.tailnet.ts.net',
      ),
      isFalse,
    );
    expect(
      AppConfig.allowsIt09AdditiveSyncFor(
        'http://laptop.tailnet.ts.net',
        enabled: true,
        verifiedUrl: 'https://laptop.tailnet.ts.net',
      ),
      isFalse,
    );
    expect(
      AppConfig.allowsIt09AdditiveSyncFor(
        'https://laptop.tailnet.ts.net',
        enabled: true,
        verifiedUrl: '',
      ),
      isFalse,
    );
    expect(ServerCapabilities.intelligenceAdditiveV1.supportsTypeConfirmedAt, isTrue);
    expect(ServerCapabilities.intelligenceAdditiveV1.supportsCheckinOccurredAt, isTrue);

    // Missing registry entry always fails closed.
    expect(
      evaluateDirectOutputGate(
        modelId: 'm1',
        outputId: 'nonexistent_output',
        registry: cfg.registry,
        restrictions: cfg.restrictions,
      ),
      isFalse,
    );

    // Unknown/malformed gate override fails closed even for otherwise clean outputs.
    expect(
      evaluateDirectOutputGate(
        modelId: 'm4',
        outputId: 'bmi_whtr_weight_trends',
        registry: cfg.registry,
        restrictions: cfg.restrictions,
        overrideGateIds: const <String>['MALFORMED_UNKNOWN_GATE'],
      ),
      isFalse,
    );

    // All direct chart outputs with open/conditional gates in IT-02 v1.1 stay blocked.
    for (final req in const <(String, String)>[
      ('m1', 'f11_theil_sen_trend'),
      ('m1', 'f02_session_best_e1rm_kg'),
      ('m1', 'f14_plateau_and_o3_hgbt'),
      ('m2', 'b1_b2_recovery_baselines'),
      ('m3', 'm01_direct_m02_indirect_exposure'),
      ('m4', 'rfm_recal_bf_fm_ffm'),
    ]) {
      expect(
        evaluateDirectOutputGate(
          modelId: req.$1,
          outputId: req.$2,
          registry: cfg.registry,
          restrictions: cfg.restrictions,
        ),
        isFalse,
        reason: '${req.$1}/${req.$2} must stay blocked by fail-closed gates',
      );
    }

    // Frozen IT-02 v1.1 declares implemented=false for m2/checkin_descriptive_summary,
    // so direct gate evaluation MUST remain fail-closed (false) on the frozen package.
    expect(
      evaluateDirectOutputGate(
        modelId: 'm2',
        outputId: 'checkin_descriptive_summary',
        registry: cfg.registry,
        restrictions: cfg.restrictions,
      ),
      isFalse,
    );

    // When a test registry entry explicitly satisfies implemented+eligible+licenceOk
    // and its gate resolves with engOk+personalActive, evaluation returns true.
    final openRegistry = MethodRegistry.fromJson(const <String, Object?>{
      'schema_version': 'skx_method_registry_v1.1',
      'outputs': <Map<String, Object?>>[
        <String, Object?>{
          'model_id': 'm4',
          'output_id': 'bmi_whtr_weight_trends',
          'method_id': 'm4_anthro',
          'method_version': '1.0',
          'config_id': 'cfg',
          'config_version': '1.1',
          'output_class': 'deterministic_calc',
          'scientific_eligibility': 'personal_deterministic',
          'allowed_availability_states': <String>['available'],
          'recommendation_eligible': false,
          'reason_codes': <String>[],
          'restriction_codes': <String>[],
          'disclosure_ids': <String>[],
          'gate_ids': <String>['OPEN_OK'],
          'deployment_flags': <String, bool>{
            'implemented': true,
            'eligible': true,
            'licence_ok': true,
            'active': true,
          },
        },
      ],
    });
    final openRestrictions = RestrictionConfig.fromJson(const <String, Object?>{
      'gates': <Map<String, Object?>>[
        <String, Object?>{
          'gate_id': 'OPEN_OK',
          'component': 'test',
          'type': 'data',
          'eng_ok': true,
          'personal_active': true,
          'redistribution_ok': true,
        },
      ],
    });
    expect(
      evaluateDirectOutputGate(
        modelId: 'm4',
        outputId: 'bmi_whtr_weight_trends',
        registry: openRegistry,
        restrictions: openRestrictions,
      ),
      isTrue,
    );
    expect(
      evaluateDirectOutputGate(
        modelId: 'm4',
        outputId: 'bmi_whtr_weight_trends',
        registry: openRegistry,
        restrictions: openRestrictions,
        overrideGateIds: const <String>['UNKNOWN_GATE'],
      ),
      isFalse,
    );
  });
}
