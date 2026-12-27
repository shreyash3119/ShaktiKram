import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/notifications/reminder_settings.dart' show ReminderStore;
import 'package:shaktikram/features/intelligence/data/intelligence_composer_providers.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_composer.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_feature_flags.dart';

AnalyticResult _result({
  required String modelId,
  required String outputId,
  OutputClass outputClass = OutputClass.deterministicCalc,
  ScientificEligibility eligibility =
      ScientificEligibility.personalDeterministic,
  AvailabilityStatus availability = AvailabilityStatus.available,
  DeploymentFlags flags = const DeploymentFlags(
    implemented: true,
    eligible: true,
    licenceOk: true,
    active: true,
  ),
  bool recommendationEligible = false,
  Object? value,
  List<String> reasonCodes = const <String>[],
  List<String> disclosureIds = const <String>[],
}) =>
    AnalyticResult(
      modelId: modelId,
      outputId: outputId,
      methodId: 'meth_$outputId',
      methodVersion: '1.0',
      configVersion: '1.1',
      outputClass: outputClass,
      scientificEligibility: eligibility,
      availabilityStatus: availability,
      deploymentFlags: flags,
      recommendationEligible: recommendationEligible,
      calculatedAtUtc: DateTime.utc(2026, 12, 24),
      provenance: Provenance(inputsHash: 'hash_$outputId'),
      value: value,
      reasonCodes: reasonCodes,
      disclosureIds: disclosureIds,
    );

void main() {
  const composer = IntelligenceComposer();
  String? lookup(String id) =>
      id == 'DIS_M4_RFM' ? 'Provisional RFM disclosure.' : null;

  test('default feature flags keep every production output family inactive', () {
    const flags = IntelligenceFeatureFlags.allInactive;
    expect(flags.shadowModeEnabled, isFalse);
    expect(flags.m1StrengthAnalytics, isFalse);
    expect(flags.m2DescriptiveWellness, isFalse);
    expect(flags.m3ExposureAnalytics, isFalse);
    expect(flags.m3Recommendations, isFalse);
    expect(flags.m4BodyMetrics, isFalse);
    expect(flags.m4RfmEstimates, isFalse);
    expect(flags.isFamilyEnabled('m1', 'f01_e1rm_kg'), isFalse);
    expect(flags.isFamilyEnabled('m1', 'f14_plateau_and_o3_hgbt'), isFalse);
    expect(flags.isFamilyEnabled('m2', 'b1_b2_recovery_baselines'), isFalse);
  });

  test('switches never override disabled/research-only or M3 recommendation gates', () {
    const allOn = IntelligenceFeatureFlags(
      m1StrengthAnalytics: true,
      m2DescriptiveWellness: true,
      m3ExposureAnalytics: true,
      m3Recommendations: true,
      m4BodyMetrics: true,
      m4RfmEstimates: true,
    );
    expect(allOn.isFamilyEnabled('m1', 'f14_plateau_and_o3_hgbt'), isFalse);
    expect(allOn.isFamilyEnabled('m2', 'b1_b2_recovery_baselines'), isFalse);

    final m3Blocked = _result(
      modelId: 'm3',
      outputId: 'r1_r6_muscle_rules',
      outputClass: OutputClass.ruleObservation,
      eligibility: ScientificEligibility.descriptiveOnly,
      flags: const DeploymentFlags(
        implemented: true,
        eligible: false,
        licenceOk: true,
        active: false,
      ),
      recommendationEligible: true,
    );
    final composed = composer.compose(
      screen: IntelligenceScreen.progressMuscles,
      results: <AnalyticResult>[m3Blocked],
      flags: allOn,
      disclosureLookup: lookup,
    );
    expect(composed.single.recommendationEligible, isFalse);
    expect(composed.single.priority, ObservationPriority.scientificRestriction);
  });

  test('priority ordering, deduplication, and grouped alias suppression work', () {
    const flags = IntelligenceFeatureFlags(
      m1StrengthAnalytics: true,
      m3ExposureAnalytics: true,
      m3Recommendations: true,
      m4BodyMetrics: true,
      m4RfmEstimates: true,
    );
    final results = <AnalyticResult>[
      _result(modelId: 'm1', outputId: 'f07_session_volume_load_kg', value: 500),
      // Duplicate alias should be suppressed because explicit f07 is present.
      _result(
        modelId: 'm1',
        outputId: 'f07_volume_f08_intensity_f09_freq',
        value: <String, Object?>{'f07_session_volume_load_kg': 500},
      ),
      // Duplicate identical output should dedupe by stable id.
      _result(modelId: 'm1', outputId: 'f07_session_volume_load_kg', value: 500),
      _result(
        modelId: 'm4',
        outputId: 'rfm_recal_bf_fm_ffm',
        availability: AvailabilityStatus.unavailable,
        reasonCodes: const <String>['ARTIFACT_CHECKSUM_MISMATCH'],
        disclosureIds: const <String>['DIS_M4_RFM', 'UNKNOWN_DISCLOSURE'],
      ),
      _result(
        modelId: 'm4',
        outputId: 'bmi_whtr_weight_trends',
        value: const <String, Object?>{'bmi': 24.1, 'whtr': 0.47},
      ),
      _result(
        modelId: 'm3',
        outputId: 'm13_m14_context_sufficiency',
        availability: AvailabilityStatus.abstained,
        reasonCodes: const <String>['SUPPRESSED_INJURY_GUARD'],
      ),
    ];

    final out = composer.compose(
      screen: IntelligenceScreen.home,
      results: results,
      flags: flags,
      disclosureLookup: lookup,
    );
    expect(out, hasLength(4));
    expect(out.first.priority, ObservationPriority.injuryRestriction);
    expect(out[2].outputId, 'f07_session_volume_load_kg');
    expect(out.last.outputId, 'bmi_whtr_weight_trends');

    final rfm = out.singleWhere((o) => o.outputId == 'rfm_recal_bf_fm_ffm');
    expect(rfm.disclosures.map((d) => d.text), <String>[
      'Provisional RFM disclosure.',
      'Details unavailable.',
    ]);
    // Failure isolation: BMI remains available despite RFM checksum failure.
    final anthro = out.singleWhere((o) => o.outputId == 'bmi_whtr_weight_trends');
    expect(anthro.availabilityStatus, AvailabilityStatus.available);
  });

  test('shadow mode isolates observations without activating family switches', () {
    const shadowOnly = IntelligenceFeatureFlags(shadowModeEnabled: true);
    final results = <AnalyticResult>[
      _result(
        modelId: 'm2',
        outputId: 'checkin_descriptive_summary',
        outputClass: OutputClass.measured,
        eligibility: ScientificEligibility.descriptiveOnly,
      ),
    ];
    expect(
      composer.compose(
        screen: IntelligenceScreen.lifestyle,
        results: results,
        flags: shadowOnly,
        disclosureLookup: lookup,
      ),
      isEmpty,
    );
    expect(
      composer.compose(
        screen: IntelligenceScreen.lifestyle,
        results: results,
        flags: shadowOnly,
        disclosureLookup: lookup,
        includeShadowDisabled: true,
      ),
      hasLength(1),
    );
  });

  test('persisted IntelligenceFeatureFlags round-trips safely and fails closed on corrupt input', () async {
    final store = _InMemoryReminderStore();
    expect(loadPersistedIntelligenceFlags(store), isA<IntelligenceFeatureFlags>());
    expect(loadPersistedIntelligenceFlags(store).shadowModeEnabled, isFalse);

    await store.setString(kIntelligenceFeatureFlagsKey, '{not valid json');
    expect(loadPersistedIntelligenceFlags(store).shadowModeEnabled, isFalse);

    await store.setString(
      kIntelligenceFeatureFlagsKey,
      '{"shadowModeEnabled":"true","m2DescriptiveWellness":1,"m4BodyMetrics":true}',
    );
    final partial = loadPersistedIntelligenceFlags(store);
    expect(partial.shadowModeEnabled, isFalse);
    expect(partial.m2DescriptiveWellness, isFalse);
    expect(partial.m4BodyMetrics, isTrue);

    const saved = IntelligenceFeatureFlags(
      shadowModeEnabled: true,
      m2DescriptiveWellness: true,
      m4BodyMetrics: true,
    );
    await savePersistedIntelligenceFlags(store, saved);
    final reloaded = loadPersistedIntelligenceFlags(store);
    expect(reloaded.shadowModeEnabled, isTrue);
    expect(reloaded.m2DescriptiveWellness, isTrue);
    expect(reloaded.m4BodyMetrics, isTrue);
    expect(reloaded.m1StrengthAnalytics, isFalse);
    expect(reloaded.m3ExposureAnalytics, isFalse);
    expect(reloaded.m3Recommendations, isFalse);
    expect(reloaded.m4RfmEstimates, isFalse);
  });
}

class _InMemoryReminderStore implements ReminderStore {
  final Map<String, Object?> _data = <String, Object?>{};

  @override
  bool? getBool(String key) => _data[key] as bool?;

  @override
  int? getInt(String key) => _data[key] as int?;

  @override
  String? getString(String key) => _data[key] as String?;

  @override
  Future<void> remove(String key) async => _data.remove(key);

  @override
  Future<void> setBool(String key, bool value) async => _data[key] = value;

  @override
  Future<void> setInt(String key, int value) async => _data[key] = value;

  @override
  Future<void> setString(String key, String value) async => _data[key] = value;
}
