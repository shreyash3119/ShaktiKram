import '../common/analytic_enums.dart';
import '../common/analytic_result.dart';
import '../common/canonical_json.dart';
import '../common/causal_window.dart';
import '../common/local_date.dart';
import '../common/normalized_inputs.dart';
import '../common/numeric.dart';
import '../config/method_registry.dart';
import 'm1_formulas.dart';
import 'm1_session_analytics.dart';

/// Pure Dart Model 1 (Strength) engine.
///
/// Produces R2 [AnalyticResult] envelopes for all 10 registered M1 output IDs
/// using registry metadata verbatim. Performs no I/O, reads no clocks, and
/// keeps disabled/research-only outputs (`f14_plateau_and_o3_hgbt`) disabled.
class M1StrengthEngine {
  const M1StrengthEngine({required this.registry});

  final MethodRegistry registry;

  /// Latest causal bodyweight measurement on or before [asOfDate].
  static double? latestCausalBodyMassKg(
    Iterable<BodyMeasurementInput> measurements,
    AsOf asOf,
  ) {
    final eligible = causalFilter<BodyMeasurementInput>(
      measurements.where((m) => m.type == 'weight' && m.value != null && m.value! > 0),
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
    return sorted.last.value;
  }

  /// Evaluates all 10 registered M1 outputs for one `(exerciseId, equipmentType)`
  /// series up to [asOf]. Distinct same-day sessions are preserved.
  List<AnalyticResult> evaluateExercise({
    required String exerciseId,
    required ExerciseInput exercise,
    required Iterable<SetInput> sets,
    required Iterable<BodyMeasurementInput> bodyMeasurements,
    required E1rmFormula formula,
    required AsOf asOf,
    required DateTime calculatedAtUtc,
    int? pendingChanges,
    DateTime? lastFullSync,
    bool? syncIncomplete,
    int maxRepsCap = 10,
  }) {
    final equipmentType = exercise.equipmentType ?? 'unspecified';
    final effectiveType = exercise.effectiveType;

    // Causal filter strictly before sufficiency or aggregation.
    final causalSets = causalFilter<SetInput>(
      sets.where((s) => s.exerciseId == exerciseId),
      asOf: asOf,
      dayResolutionPolicy: const ThroughAsOfDatePolicy(),
    );

    final records = <M1SetRecord>[
      for (final s in causalSets)
        M1SetRecord(
          set: s,
          exerciseType: effectiveType,
          equipmentType: equipmentType,
        ),
    ];

    final aggregates = computeSessionAggregates(
      records,
      formula: formula,
      maxRepsCap: maxRepsCap,
    );
    final latest = aggregates.isEmpty ? null : aggregates.last;
    final bodyMassKg = latestCausalBodyMassKg(bodyMeasurements, asOf);

    String? firstDate;
    String? lastDate;
    if (causalSets.isNotEmpty) {
      final dates = causalSets.map((s) => s.sessionDate).toList()..sort();
      firstDate = dates.first.toString();
      lastDate = dates.last.toString();
    }

    Provenance provenanceFor(RegistryOutput out, Map<String, Object?> inputPayload) =>
        Provenance(
          inputsHash: computeInputsHash(
            methodId: out.methodId,
            methodVersion: out.methodVersion,
            configVersion: out.configVersion,
            inputs: inputPayload,
          ),
          pendingChanges: pendingChanges,
          lastFullSync: lastFullSync,
          syncIncomplete: syncIncomplete,
          sourceCounts: <String, int>{
            'sets': causalSets.length,
            'sessions': aggregates.length,
          },
          firstObservationDate: firstDate,
          lastObservationDate: lastDate,
        );

    final baseHashPayload = <String, Object?>{
      'exercise_id': exerciseId,
      'equipment_type': equipmentType,
      'effective_type': effectiveType.wire,
      'formula': formula.wire,
      'as_of_date': asOf.localDate.toString(),
      'sets': <Map<String, Object?>>[for (final s in causalSets) s.toJson()],
      'body_mass_kg': bodyMassKg,
    };

    RegistryOutput req(String outputId) {
      final out = registry.find('m1', outputId);
      if (out == null) {
        throw StateError('Missing M1 registry entry m1/$outputId');
      }
      return out;
    }

    final results = <AnalyticResult>[];

    // 1. f01_e1rm_kg (per working set summary of latest session)
    final f01Out = req('f01_e1rm_kg');
    final workingSets = causalSets.where((s) => !s.isWarmup).toList();
    if (effectiveType == ExerciseKind.unknown) {
      results.add(
        f01Out.newResult(
          availability: AvailabilityStatus.abstained,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f01Out, baseHashPayload),
          reasonCodesOut: const <String>['UNKNOWN_EXERCISE_TYPE'],
        ),
      );
    } else if (workingSets.isEmpty) {
      results.add(
        f01Out.newResult(
          availability: AvailabilityStatus.abstained,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f01Out, baseHashPayload),
          reasonCodesOut: const <String>['INVALID_WEIGHT_OR_REPS'],
        ),
      );
    } else {
      final perSet = <Map<String, Object?>>[];
      var anyLowConf = false;
      var anyEligible = false;
      final reasons = <String>{};
      for (final s in workingSets) {
        final r = computeE1rm(
          weightKg: s.weightKg,
          reps: s.reps,
          formula: formula,
          maxRepsCap: maxRepsCap,
          exerciseType: effectiveType,
        );
        if (r.eligible) anyEligible = true;
        if (r.lowConf) anyLowConf = true;
        if (r.reasonCode != null) reasons.add(r.reasonCode!);
        perSet.add(<String, Object?>{
          'set_id': s.setId,
          'session_id': s.sessionId,
          'formula_id': formula.wire,
          'e1rm_kg': r.e1rmKg,
          'eligible': r.eligible,
          'f01_low_conf': r.lowConf,
          'flag': r.flag,
        });
      }
      if (anyLowConf) reasons.add('REPS_EXCEED_PROVISIONAL_CAP');
      if (!anyEligible && effectiveType == ExerciseKind.bodyweight) {
        reasons.add('ZERO_WEIGHT_BODYWEIGHT');
      }
      results.add(
        f01Out.newResult(
          availability: !anyEligible
              ? AvailabilityStatus.abstained
              : (anyLowConf
                  ? AvailabilityStatus.limited
                  : AvailabilityStatus.available),
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f01Out, baseHashPayload),
          value: <String, Object?>{
            'formula_id': formula.wire,
            'sets': perSet,
          },
          unit: 'kg',
          reasonCodesOut: reasons.toList(growable: false),
          observationTimestamp: asOf.instantUtc,
        ),
      );
    }

    // 2. f02_session_best_e1rm_kg
    final f02Out = req('f02_session_best_e1rm_kg');
    if (latest == null || latest.f02SessionBestE1rmKg == null) {
      final reason = effectiveType == ExerciseKind.unknown
          ? 'UNKNOWN_EXERCISE_TYPE'
          : (effectiveType == ExerciseKind.bodyweight && workingSets.isNotEmpty
              ? 'ZERO_WEIGHT_BODYWEIGHT'
              : 'NO_WORKING_SETS');
      results.add(
        f02Out.newResult(
          availability: AvailabilityStatus.abstained,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f02Out, baseHashPayload),
          reasonCodesOut: <String>[reason],
        ),
      );
    } else {
      results.add(
        f02Out.newResult(
          availability: latest.f02LowConf
              ? AvailabilityStatus.limited
              : AvailabilityStatus.available,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f02Out, baseHashPayload),
          value: latest.f02SessionBestE1rmKg,
          unit: 'kg',
          reasonCodesOut: <String>[
            if (latest.warmupSetCount > 0) 'WARMUP_EXCLUDED',
            if (latest.f02LowConf) 'REPS_EXCEED_PROVISIONAL_CAP',
          ],
          dataSufficiency: <String, Object?>{
            'session_id': latest.sessionId,
            'working_set_count': latest.workingSetCount,
            'f02_low_conf': latest.f02LowConf,
          },
        ),
      );
    }

    // 3. f03_f05_f06_f10_personal_records
    final prOut = req('f03_f05_f06_f10_personal_records');
    if (latest == null || latest.f02SessionBestE1rmKg == null) {
      results.add(
        prOut.newResult(
          availability: AvailabilityStatus.abstained,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(prOut, baseHashPayload),
          reasonCodesOut: const <String>['COLD_START_NO_PRIOR_BEST'],
        ),
      );
    } else {
      results.add(
        prOut.newResult(
          availability: AvailabilityStatus.available,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(prOut, baseHashPayload),
          value: <String, Object?>{
            'f03_prior_best_kg': latest.f03PriorBestKg,
            'f03_cumulative_best_kg': latest.f03CumulativeBestKg,
            'f03_rolling_28d_kg': latest.f03Rolling28dKg,
            'f05_abs_strength_90d_kg': latest.f05AbsStrength90dKg,
            'f06_rep_pr_flag': latest.f06RepPrFlag,
            'f06_max_reps_ge_80pct': latest.f06MaxRepsGe80Pct,
            'f10_e1rm_pr_flag': latest.f10E1rmPrFlag,
            'f10_pr_pct_gain': latest.f10PrPctGain,
            'f10_pr_count_8w': latest.f10PrCount8w,
            'f10_pr_count_12w': latest.f10PrCount12w,
          },
          unit: 'kg',
          reasonCodesOut: <String>[
            if (latest.f03PriorBestKg == null) 'COLD_START_NO_PRIOR_BEST',
          ],
        ),
      );
    }

    // 4. f04_rel_strength
    final f04Out = req('f04_rel_strength');
    final rel = computeRelativeStrength(
      strengthKg: latest?.f02SessionBestE1rmKg,
      bodyMassKg: bodyMassKg,
    );
    results.add(
      f04Out.newResult(
        availability: rel.availabilityStatus,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(f04Out, baseHashPayload),
        value: rel.ratio,
        unit: 'kg/kg',
        reasonCodesOut: <String>[
          if (rel.reasonCode != null) rel.reasonCode!,
        ],
      ),
    );

    // 5. f07_session_volume_load_kg
    final f07Out = req('f07_session_volume_load_kg');
    if (latest == null) {
      results.add(
        f07Out.newResult(
          availability: AvailabilityStatus.abstained,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f07Out, baseHashPayload),
          reasonCodesOut: const <String>['ZERO_WEIGHT_BODYWEIGHT'],
        ),
      );
    } else {
      final hasZeroWt = causalSets.any((s) => !s.isWarmup && (s.weightKg ?? 0) <= 0);
      results.add(
        f07Out.newResult(
          availability: latest.workingSetCount == 0
              ? AvailabilityStatus.abstained
              : (hasZeroWt
                  ? AvailabilityStatus.limited
                  : AvailabilityStatus.available),
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f07Out, baseHashPayload),
          value: latest.f07SessionVolumeLoadKg,
          unit: 'kg*reps',
          reasonCodesOut: <String>[
            if (latest.warmupSetCount > 0) 'WARMUP_EXCLUDED',
            if (hasZeroWt) 'ZERO_WEIGHT_BODYWEIGHT',
          ],
        ),
      );
    }

    // 6. f08_relative_intensity
    final f08Out = req('f08_relative_intensity');
    if (latest == null || latest.f08MeanRelIntensity == null) {
      results.add(
        f08Out.newResult(
          availability: AvailabilityStatus.abstained,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f08Out, baseHashPayload),
          reasonCodesOut: const <String>['COLD_START_NO_PRIOR_BEST'],
        ),
      );
    } else {
      results.add(
        f08Out.newResult(
          availability: AvailabilityStatus.available,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f08Out, baseHashPayload),
          value: <String, Object?>{
            'f08_mean_rel_intensity': latest.f08MeanRelIntensity,
            'f08_max_rel_intensity': latest.f08MaxRelIntensity,
            'f08_shares': latest.f08Shares?.toJson(),
          },
          unit: 'kg/kg',
        ),
      );
    }

    // 7. f09_exposure_frequency
    final f09Out = req('f09_exposure_frequency');
    if (latest == null) {
      results.add(
        f09Out.newResult(
          availability: AvailabilityStatus.insufficient,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f09Out, baseHashPayload),
          reasonCodesOut: const <String>['COLD_START_NO_PRIOR_EXPOSURE'],
        ),
      );
    } else {
      results.add(
        f09Out.newResult(
          availability: AvailabilityStatus.available,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(f09Out, baseHashPayload),
          value: <String, Object?>{
            'f09_exposures_7d': latest.f09Exposures7d,
            'f09_exposures_28d': latest.f09Exposures28d,
            'f09_days_since_last_exposure': latest.f09DaysSinceLastExposure,
          },
          unit: 'sessions',
          reasonCodesOut: <String>[
            if (latest.f09DaysSinceLastExposure == null)
              'COLD_START_NO_PRIOR_EXPOSURE',
          ],
        ),
      );
    }

    // 8. f07_volume_f08_intensity_f09_freq (grouped compatibility alias;
    // references explicit f07/f08/f09 IDs without duplicating observations).
    final grpOut = req('f07_volume_f08_intensity_f09_freq');
    results.add(
      grpOut.newResult(
        availability: latest == null
            ? AvailabilityStatus.abstained
            : AvailabilityStatus.available,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(grpOut, baseHashPayload),
        value: <String, Object?>{
          'grouped_alias_for': grpOut.groupedAliasFor,
          'f07_session_volume_load_kg': latest?.f07SessionVolumeLoadKg,
          'f08_mean_rel_intensity': latest?.f08MeanRelIntensity,
          'f09_exposures_7d': latest?.f09Exposures7d,
          'f09_exposures_28d': latest?.f09Exposures28d,
          'f09_days_since_last_exposure': latest?.f09DaysSinceLastExposure,
        },
        reasonCodesOut: <String>[
          if (effectiveType == ExerciseKind.unknown) 'UNKNOWN_EXERCISE_TYPE',
          if ((latest?.warmupSetCount ?? 0) > 0) 'WARMUP_EXCLUDED',
        ],
      ),
    );

    // 9. f11_theil_sen_trend (4 sessions, 21d span, 90d window)
    final f11Out = req('f11_theil_sen_trend');
    final trendPoints = aggregates
        .where((a) => a.f02SessionBestE1rmKg != null)
        .toList(growable: false);
    final trend = computeTheilSenTrend(
      dates: <LocalDate>[for (final a in trendPoints) a.sessionDate],
      values: <double>[for (final a in trendPoints) a.f02SessionBestE1rmKg!],
      asOfDate: asOf.localDate,
      minSessions: 4,
      minSpanDays: 21,
      windowDays: 90,
    );
    results.add(
      f11Out.newResult(
        availability: trend.availabilityStatus,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(f11Out, baseHashPayload),
        value: trend.slopePctPerMonth,
        unit: 'pct_per_month',
        historyWindow: '90d',
        dataSufficiency: <String, Object?>{
          'kept_sessions': trend.keptCount,
          'span_days': trend.spanDays,
          'min_sessions': 4,
          'min_span_days': 21,
          'window_days': 90,
        },
        reasonCodesOut: <String>[
          if (trend.reasonCode != null) trend.reasonCode!,
        ],
      ),
    );

    // 10. f14_plateau_and_o3_hgbt (always disabled, research-only)
    final f14Out = req('f14_plateau_and_o3_hgbt');
    results.add(
      f14Out.newResult(
        availability: AvailabilityStatus.disabled,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(f14Out, baseHashPayload),
        value: null,
        reasonCodesOut: const <String>[
          'DISABLED_FEATURE',
          'RESEARCH_ONLY_NOT_APP_ELIGIBLE',
        ],
      ),
    );

    return results;
  }
}
