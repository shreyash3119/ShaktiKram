import 'dart:typed_data';

import '../common/analytic_enums.dart';
import '../common/analytic_result.dart';
import '../common/canonical_json.dart';
import '../common/causal_window.dart';
import '../common/local_date.dart';
import '../common/normalized_inputs.dart';
import '../common/numeric.dart';
import '../config/method_registry.dart';
import 'm4_formulas.dart';
import 'm4_params.dart';

/// Pure Dart Model 4 (Body Composition) engine.
///
/// Emits R2 [AnalyticResult] envelopes for:
/// - `bmi_whtr_weight_trends` (never suppressed by missing sex or RFM failure)
/// - `rfm_recal_bf_fm_ffm` (requires verified frozen artifact, explicit sex,
///   waist, height, and age 18–59 at the observation date)
class M4BodyEngine {
  const M4BodyEngine({
    required this.registry,
    required this.expectedRfmSha256,
  });

  final MethodRegistry registry;
  final String expectedRfmSha256;

  static BodyMeasurementInput? _latestOfType(
    Iterable<BodyMeasurementInput> rows,
    String type,
    AsOf asOf,
  ) {
    final eligible = causalFilter<BodyMeasurementInput>(
      rows.where((m) => m.type == type && m.value != null && m.value! > 0),
      asOf: asOf,
      dayResolutionPolicy: const ThroughAsOfDatePolicy(),
    );
    if (eligible.isEmpty) return null;
    final sorted = stableSorted<BodyMeasurementInput>(eligible, (a, b) {
      final byDate = a.localDate.compareTo(b.localDate);
      if (byDate != 0) return byDate;
      final ta = a.observedAtUtc?.toUtc();
      final tb = b.observedAtUtc?.toUtc();
      if (ta == null && tb == null) return a.measurementId.compareTo(b.measurementId);
      if (ta == null) return -1;
      if (tb == null) return 1;
      final byTime = ta.compareTo(tb);
      return byTime != 0 ? byTime : a.measurementId.compareTo(b.measurementId);
    });
    return sorted.last;
  }

  /// Evaluates both registered M4 output families at [asOf].
  List<AnalyticResult> evaluate({
    required Iterable<BodyMeasurementInput> measurements,
    required Iterable<ProfileInput> profileVersions,
    required AsOf asOf,
    required DateTime calculatedAtUtc,
    Uint8List? rfmArtifactBytes,
    int? pendingChanges,
    DateTime? lastFullSync,
    bool? syncIncomplete,
  }) {
    final causalMeasurements = causalFilter<BodyMeasurementInput>(
      measurements,
      asOf: asOf,
      dayResolutionPolicy: const ThroughAsOfDatePolicy(),
    );
    final latestWeight = _latestOfType(causalMeasurements, 'weight', asOf);
    final latestWaist = _latestOfType(causalMeasurements, 'waist', asOf);

    // Causal profile lookup at observation instant (fallback to asOf instant).
    final anchorInstant = latestWaist?.observedAtUtc ??
        latestWeight?.observedAtUtc ??
        asOf.instantUtc;
    final anchorDate =
        latestWaist?.localDate ?? latestWeight?.localDate ?? asOf.localDate;
    final profile = selectProfileVersion(profileVersions, anchorInstant);
    final heightCm = profile?.heightCm;
    final sex = profile?.sex;
    final ageYears = profile?.ageOn(anchorDate);

    final weightSeries = causalMeasurements
        .where((m) => m.type == 'weight' && m.value != null && m.value! > 0)
        .toList(growable: false);

    String? firstDate;
    String? lastDate;
    if (causalMeasurements.isNotEmpty) {
      final dates = causalMeasurements.map((m) => m.localDate).toList()..sort();
      firstDate = dates.first.toString();
      lastDate = dates.last.toString();
    }

    Provenance provenanceFor(
      RegistryOutput out,
      Map<String, Object?> payload, {
      String? artifactSha256,
    }) =>
        Provenance(
          inputsHash: computeInputsHash(
            methodId: out.methodId,
            methodVersion: out.methodVersion,
            configVersion: out.configVersion,
            inputs: payload,
          ),
          pendingChanges: pendingChanges,
          lastFullSync: lastFullSync,
          syncIncomplete: syncIncomplete,
          artifactSha256: artifactSha256,
          sourceCounts: <String, int>{
            'body_measurements': causalMeasurements.length,
            'weight': weightSeries.length,
            'waist': latestWaist == null ? 0 : 1,
          },
          firstObservationDate: firstDate,
          lastObservationDate: lastDate,
        );

    final anthroPayload = <String, Object?>{
      'as_of_date': asOf.localDate.toString(),
      'anchor_date': anchorDate.toString(),
      'profile_version_id': profile?.versionId,
      'height_cm': heightCm,
      'weight_kg': latestWeight?.value,
      'waist_cm': latestWaist?.value,
      'weight_series': <Map<String, Object?>>[
        for (final w in weightSeries) w.toJson(),
      ],
    };

    final results = <AnalyticResult>[];

    // 1. bmi_whtr_weight_trends (NEVER depends on sex or RFM artifact).
    final anthroOut = registry.find('m4', 'bmi_whtr_weight_trends');
    if (anthroOut == null) {
      throw StateError('Missing M4 registry entry m4/bmi_whtr_weight_trends');
    }

    final bmi = computeBmi(weightKg: latestWeight?.value, heightCm: heightCm);
    final whtr = computeWhtr(waistCm: latestWaist?.value, heightCm: heightCm);
    final weightTrend = computeWeightTrend(
      dates: <LocalDate>[for (final w in weightSeries) w.localDate],
      weightsKg: <double>[for (final w in weightSeries) w.value!],
    );

    final anthroReasons = <String>[];
    if (profile != null) {
      final heightAgeDays = anchorInstant
          .toUtc()
          .difference(profile.effectiveFromUtc)
          .inHours /
          24.0;
      if (isHeightStale(heightAgeDays)) {
        anthroReasons.add('HEIGHT_STALE');
      }
    }
    if (bmi.reasonCode != null && !anthroReasons.contains(bmi.reasonCode)) {
      anthroReasons.add(bmi.reasonCode!);
    }
    if (whtr.reasonCode != null && !anthroReasons.contains(whtr.reasonCode)) {
      anthroReasons.add(whtr.reasonCode!);
    }
    if (weightTrend.reasonCode != null &&
        !anthroReasons.contains(weightTrend.reasonCode)) {
      anthroReasons.add(weightTrend.reasonCode!);
    }

    final hasInvalidUnit = causalMeasurements.any(
      (m) => m.unitProvenance != null && m.unitProvenance != 'metric_kg_cm',
    );
    if (hasInvalidUnit) anthroReasons.add('INVALID_UNIT_PROVENANCE');

    final anyAvailable = bmi.bmi != null ||
        whtr.whtr != null ||
        weightTrend.slopeKgPerMonth != null;
    final anthroStatus = !anyAvailable
        ? AvailabilityStatus.abstained
        : ((anthroReasons.contains('HEIGHT_STALE') ||
                whtr.whtr == null ||
                bmi.bmi == null ||
                weightTrend.slopeKgPerMonth == null)
            ? AvailabilityStatus.limited
            : AvailabilityStatus.available);

    results.add(
      anthroOut.newResult(
        availability: anthroStatus,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(anthroOut, anthroPayload),
        value: <String, Object?>{
          'bmi': bmi.bmi,
          'bmi_availability_status': bmi.availabilityStatus.wire,
          'whtr': whtr.whtr,
          'whtr_availability_status': whtr.availabilityStatus.wire,
          'whtr_reason_code': whtr.reasonCode,
          'weight_trend_kg_per_month': weightTrend.slopeKgPerMonth,
          'weight_trend_availability_status':
              weightTrend.availabilityStatus.wire,
          'selected_height_cm': heightCm,
          'selected_profile_version_id': profile?.versionId,
        },
        observationTimestamp: anchorInstant,
        reasonCodesOut: anthroReasons,
        dataSufficiency: <String, Object?>{
          'weight_obs': weightTrend.obsCount,
          'weight_span_days': weightTrend.spanDays,
        },
      ),
    );

    // 2. rfm_recal_bf_fm_ffm
    final rfmOut = registry.find('m4', 'rfm_recal_bf_fm_ffm');
    if (rfmOut == null) {
      throw StateError('Missing M4 registry entry m4/rfm_recal_bf_fm_ffm');
    }

    final rfmPayload = <String, Object?>{
      ...anthroPayload,
      'sex_code': sex?.wire,
      'age_years': ageYears,
      'expected_artifact_sha256': expectedRfmSha256,
    };

    final artifact = loadRfmArtifactParams(
      bytes: rfmArtifactBytes,
      expectedSha256: expectedRfmSha256,
    );
    if (!artifact.ok) {
      results.add(
        rfmOut.newResult(
          availability: AvailabilityStatus.unavailable,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(rfmOut, rfmPayload),
          value: null,
          reasonCodesOut: <String>[
            if (artifact.reasonCode != null) artifact.reasonCode!,
          ],
        ),
      );
      return results;
    }

    final params = artifact.params!;
    final rfm = computeRfmRecal(
      params: params,
      heightCm: heightCm,
      waistCm: latestWaist?.value,
      sex: sex,
      ageYears: ageYears,
      weightKg: latestWeight?.value,
    );

    results.add(
      rfmOut.newResult(
        availability: rfm.availabilityStatus,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(
          rfmOut,
          rfmPayload,
          artifactSha256: params.sha256,
        ),
        value: rfm.bfPctEst == null
            ? null
            : <String, Object?>{
                'bf_pct_est': rfm.bfPctEst,
                'interval_lo_pp': rfm.intervalLoPp,
                'interval_hi_pp': rfm.intervalHiPp,
                'conformal_90_half_width_pp': rfm.conformal90HalfWidthPp,
                'fat_mass_kg': rfm.fatMassKg,
                'ffm_kg': rfm.ffmKg,
                'fm_plus_ffm_minus_weight_kg': rfm.fmPlusFfmMinusWeightKg,
              },
        unit: '%',
        observationTimestamp: anchorInstant,
        reasonCodesOut: <String>[
          if (rfm.reasonCode != null) rfm.reasonCode!,
          if (heightCm != null && anthroReasons.contains('HEIGHT_STALE') &&
              rfm.reasonCode != 'HEIGHT_STALE')
            'HEIGHT_STALE',
        ],
        disclosureIdsOut:
            rfm.disclosureIds.isEmpty ? rfmOut.disclosureIds : rfm.disclosureIds,
      ),
    );

    return results;
  }
}
