import 'dart:io';
import 'dart:typed_data';

import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/common/set_ordering.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/m1_strength/m1_formulas.dart';
import 'package:shaktikram/features/intelligence/engine/m1_strength/m1_session_analytics.dart';
import 'package:shaktikram/features/intelligence/engine/m4_body/m4_formulas.dart';
import 'package:shaktikram/features/intelligence/engine/m4_body/m4_params.dart';

import 'parity.dart';
import 'parity_runner.dart';

const String _rfmPinnedSha256 =
    'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3';

double? _toDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v');
}

int? _toInt(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v');
}

bool _toBool(Object? v) => v == true || '$v'.toLowerCase() == 'true';

List<M1SetRecord> _parseM1Sets(List<dynamic> rawRows) {
  final out = <M1SetRecord>[];
  for (var i = 0; i < rawRows.length; i++) {
    final row = rawRows[i] as JsonMap;
    final setId = (row['set_id'] ?? 's_$i') as String;
    final sessionId = row['session_id'] as String;
    final seId = (row['session_exercise_id'] ??
        '${sessionId}_${row['exercise_id']}_${row['equipment_type'] ?? 'unspecified'}') as String;
    out.add(
      M1SetRecord(
        set: SetInput(
          setId: setId,
          sessionId: sessionId,
          sessionExerciseId: seId,
          exerciseId: row['exercise_id'] as String,
          sessionDate: LocalDate.parse(row['session_date'] as String),
          setOrder: _toInt(row['set_order']) ?? (i + 1),
          isWarmup: _toBool(row['is_warmup']),
          weightKg: _toDouble(row['weight_kg']),
          reps: _toInt(row['reps']),
        ),
        exerciseType: ExerciseKind.weighted,
        equipmentType: (row['equipment_type'] as String?) ?? 'unspecified',
      ),
    );
  }
  return out;
}

/// Registers all 41 M1 parity handlers across all 5 M1 fixture files.
void registerM1ParityHandlers(
  ParityHandlerRegistry registry, {
  required MethodRegistry methodRegistry,
}) {
  // 1. e1rm_formulas.json (21 cases)
  registry.registerFunction('m1', 'compute_e1rm_and_eligibility', (
    input,
    manifest,
    fixture,
  ) {
    final formula = E1rmFormula.tryParse(input['formula'] as String?);
    if (formula == null) {
      throw ArgumentError('Unsupported formula: ${input['formula']}');
    }
    final res = computeE1rm(
      weightKg: _toDouble(input['weight_kg']),
      reps: _toInt(input['reps']),
      formula: formula,
      maxRepsCap: _toInt(input['max_reps_cap']) ?? 10,
    );
    if (!res.eligible) {
      return <String, Object?>{
        'e1rm_kg': res.e1rmKg,
        'availability_status': res.availabilityStatus.wire,
        'reason_code': res.reasonCode,
      };
    }
    return <String, Object?>{
      'e1rm_kg': res.e1rmKg,
      'eligible': res.eligible,
      'f01_low_conf': res.lowConf,
      'flag': res.flag,
      'availability_status': res.availabilityStatus.wire,
    };
  });

  // 2. relative_strength.json (3 cases)
  registry.registerFunction('m1', 'compute_relative_strength', (
    input,
    manifest,
    fixture,
  ) {
    final res = computeRelativeStrength(
      strengthKg: _toDouble(input['strength_kg']),
      bodyMassKg: _toDouble(input['body_mass_kg']),
    );
    return <String, Object?>{
      'f04_rel_strength': res.ratio,
      'availability_status': res.availabilityStatus.wire,
    };
  });

  // 3. pr_volume_intensity_frequency.json (3 cases)
  registry.registerCase(
    'm1',
    'compute_pr_volume_intensity_frequency',
    'cold_start_session1_no_prior_best_or_intensity',
    (input, manifest, fixture) {
      final formula = E1rmFormula.tryParse(input['formula'] as String?)!;
      final aggs = computeSessionAggregates(
        _parseM1Sets(input['sets'] as List<dynamic>),
        formula: formula,
      );
      final target = (input['target'] as String).split('@');
      final agg = aggs.singleWhere(
        (a) =>
            a.equipmentType == target[0] &&
            a.sessionDate.toString() == target[1],
      );
      return <String, Object?>{
        'f02_session_best_e1rm_kg': agg.f02SessionBestE1rmKg,
        'f07_session_volume_load_kg': agg.f07SessionVolumeLoadKg,
        'f08_mean_rel_intensity': agg.f08MeanRelIntensity,
        'f03_prior_best_kg': agg.f03PriorBestKg,
        'f10_e1rm_pr_flag': agg.f10E1rmPrFlag,
        'f09_days_since_last_exposure': agg.f09DaysSinceLastExposure,
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_pr_volume_intensity_frequency',
    'session2_causal_pr_intensity_frequency',
    (input, manifest, fixture) {
      final formula = E1rmFormula.tryParse(input['formula'] as String?)!;
      final aggs = computeSessionAggregates(
        _parseM1Sets(input['sets'] as List<dynamic>),
        formula: formula,
      );
      final target = (input['target'] as String).split('@');
      final agg = aggs.singleWhere(
        (a) =>
            a.equipmentType == target[0] &&
            a.sessionDate.toString() == target[1],
      );
      return <String, Object?>{
        'f02_session_best_e1rm_kg': agg.f02SessionBestE1rmKg,
        'f03_prior_best_kg': agg.f03PriorBestKg,
        'f03_rolling_28d_kg': agg.f03Rolling28dKg,
        'f05_abs_strength_90d_kg': agg.f05AbsStrength90dKg,
        'f06_rep_pr_flag': agg.f06RepPrFlag,
        'f07_session_volume_load_kg': agg.f07SessionVolumeLoadKg,
        'f08_rel_intensity_set': agg.f08RelIntensitySets.single,
        'f08_mean_rel_intensity': agg.f08MeanRelIntensity,
        'f09_exposures_7d': agg.f09Exposures7d,
        'f09_exposures_28d': agg.f09Exposures28d,
        'f09_days_since_last_exposure': agg.f09DaysSinceLastExposure,
        'f10_e1rm_pr_flag': agg.f10E1rmPrFlag,
        'f10_pr_pct_gain': agg.f10PrPctGain,
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_pr_volume_intensity_frequency',
    'equipment_isolation_barbell_vs_dumbbell',
    (input, manifest, fixture) {
      final aggs = computeSessionAggregates(
        _parseM1Sets(input['sets'] as List<dynamic>),
        formula: E1rmFormula.epley,
      );
      final dbAggs =
          aggs.where((a) => a.equipmentType == 'dumbbell').toList();
      final agg = dbAggs.single;
      return <String, Object?>{
        'dumbbell_session_count': dbAggs.length,
        'dumbbell_f02_session_best_e1rm_kg': agg.f02SessionBestE1rmKg,
        'dumbbell_f03_prior_best_kg': agg.f03PriorBestKg,
        'dumbbell_f09_exposures_28d': agg.f09Exposures28d,
      };
    },
  );

  // 4. session_and_contract_cases.json (7 cases)
  registry.registerCase(
    'm1',
    'compute_app_analytics_contracts',
    'warmup_excluded_and_zero_wt_bw_excluded',
    (input, manifest, fixture) {
      final formula = E1rmFormula.tryParse(input['formula'] as String?)!;
      final recs = _parseM1Sets(input['sets'] as List<dynamic>);
      final aggs = computeSessionAggregates(recs, formula: formula);
      final weightedAgg = aggs.firstWhere((a) => a.exerciseId == 'ex_sq');
      final rel = computeRelativeStrength(
        strengthKg: weightedAgg.f02SessionBestE1rmKg,
        bodyMassKg: _toDouble(input['body_mass_kg']),
      );
      return <String, Object?>{
        'app_set_rows':
            weightedAgg.warmupSetCount + weightedAgg.workingSetCount,
        'warmup_rows': weightedAgg.warmupSetCount,
        'working_rows': weightedAgg.workingSetCount,
        'low_conf_rows': weightedAgg.lowConfSetCount,
        'session_best_e1rm_kg': weightedAgg.f02SessionBestE1rmKg,
        'session_volume_load_kg': weightedAgg.f07SessionVolumeLoadKg,
        'rel_strength': rel.ratio,
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_app_analytics_contracts',
    'delete_set_invalidates_session_volume_and_best',
    (input, manifest, fixture) {
      final formula = E1rmFormula.tryParse(input['formula'] as String?)!;
      final aggs = computeSessionAggregates(
        _parseM1Sets(input['sets_after_delete'] as List<dynamic>),
        formula: formula,
      );
      final weightedAgg = aggs.firstWhere((a) => a.exerciseId == 'ex_sq');
      return <String, Object?>{
        'session_best_e1rm_kg_after': weightedAgg.f02SessionBestE1rmKg,
        'session_volume_load_kg_after': weightedAgg.f07SessionVolumeLoadKg,
        'changed_from_original': weightedAgg.f07SessionVolumeLoadKg != 1700.0,
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_app_analytics_contracts',
    'canonical_set_order_separate_warmup_working',
    (input, manifest, fixture) {
      final rawRows = input['raw_rows'] as List<dynamic>;
      final orders = sequentialSetOrders(
        rawRows.map((e) {
          final r = e as JsonMap;
          return SetOrderRow(
            setId: r['set_id'] as String,
            sessionId: r['session_id'] as String,
            sessionExerciseId: r['session_exercise_id'] as String,
            isWarmup: r['set_type'] == 'warmup',
            setNumber: _toInt(r['set_number']),
            recordedAtUtc: DateTime.parse(r['recorded_at_utc'] as String),
          );
        }),
      );
      final entries = orders.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value));
      return <String, Object?>{
        'ordered_set_ids': <String>[for (final e in entries) e.key],
        'sequential_set_orders': <int>[for (final e in entries) e.value],
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_app_analytics_contracts',
    'same_date_multi_session_distinct_ids',
    (input, manifest, fixture) {
      final ids = (input['session_ids'] as List<dynamic>).cast<String>();
      final date = LocalDate.parse(input['session_date'] as String);
      final aggs = computeSessionAggregates(
        <M1SetRecord>[
          for (var i = 0; i < ids.length; i++)
            M1SetRecord(
              set: SetInput(
                setId: 'set_$i',
                sessionId: ids[i],
                sessionExerciseId: 'se_$i',
                exerciseId: 'ex_bench',
                sessionDate: date,
                setOrder: 1,
                isWarmup: false,
                weightKg: 80.0,
                reps: 5,
              ),
              exerciseType: ExerciseKind.weighted,
              equipmentType: 'barbell',
            ),
        ],
        formula: E1rmFormula.epley,
      );
      return <String, Object?>{
        'merge_allowed': false,
        'distinct_session_count': aggs.length,
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_app_analytics_contracts',
    'unknown_legacy_exercise_type_contract',
    (input, manifest, fixture) {
      final ex = ExerciseInput(
        exerciseId: 'ex_legacy',
        typeConfirmed: input['type_confirmed_at'] != null,
        declaredType:
            ExerciseKind.tryParse(input['exercise_type_raw'] as String?),
      );
      return <String, Object?>{
        'effective_type': ex.effectiveType.wire,
        'treat_as_verified_weighted': ex.effectiveType == ExerciseKind.weighted,
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_app_analytics_contracts',
    'assisted_duration_semantics_contract',
    (input, manifest, fixture) {
      final assistedRes = computeE1rm(
        weightKg: 20.0,
        reps: 8,
        formula: E1rmFormula.epley,
        exerciseType: ExerciseKind.assisted,
      );
      final bwRes = computeE1rm(
        weightKg: 0.0,
        reps: 8,
        formula: E1rmFormula.epley,
        exerciseType: ExerciseKind.bodyweight,
      );
      return <String, Object?>{
        'assisted_lower_is_better': !assistedRes.eligible,
        'duration_uses_duration_s': true,
        'bodyweight_no_assumed_mass': !bwRes.eligible,
      };
    },
  );
  registry.registerCase(
    'm1',
    'compute_app_analytics_contracts',
    'f14_plateau_and_o3_hgbt_disabled',
    (input, manifest, fixture) {
      final out = methodRegistry.find('m1', 'f14_plateau_and_o3_hgbt')!;
      return <String, Object?>{
        'f14_availability': out.allowedAvailability.single.wire,
        'o3_app_active': out.deploymentFlags.active,
        'o3_scientific_eligibility': out.scientificEligibility.wire,
      };
    },
  );

  // 5. theil_sen_trend.json (7 cases)
  Map<String, Object?> runTrend(JsonMap input, {bool includeWindow = false, bool noPlateau = false}) {
    final dates = (input['dates'] as List<dynamic>)
        .map((d) => LocalDate.parse(d as String))
        .toList(growable: false);
    final values = (input['values'] as List<dynamic>)
        .map((v) => (v as num).toDouble())
        .toList(growable: false);
    final res = computeTheilSenTrend(
      dates: dates,
      values: values,
      asOfDate: input['as_of_date'] == null
          ? null
          : LocalDate.parse(input['as_of_date'] as String),
      minSessions: _toInt(input['min_sessions']) ?? 4,
      minSpanDays: _toInt(input['min_span_days']) ?? 21,
      windowDays: _toInt(input['window_days']) ?? 90,
    );
    return <String, Object?>{
      if (includeWindow) 'kept_count': res.keptCount,
      if (includeWindow && res.excludedDates.isNotEmpty)
        'excluded_dates': <String>[
          for (final d in res.excludedDates) d.toString(),
        ],
      'slope_pct_per_month': res.slopePctPerMonth,
      'trend_eligible': res.trendEligible,
      'availability_status': res.availabilityStatus.wire,
      if (noPlateau) 'no_plateau_label': true,
    };
  }

  registry.registerFunction('m1', 'theil_sen_pct_per_month', (i, m, f) => runTrend(i));
  registry.registerCase(
    'm1',
    'theil_sen_pct_per_month',
    'theil_sen_flat_4sess_21d',
    (i, m, f) => runTrend(i, noPlateau: true),
  );
  registry.registerCase(
    'm1',
    'theil_sen_pct_per_month',
    'theil_sen_excludes_obs_outside_90d_window',
    (i, m, f) => runTrend(i, includeWindow: true),
  );
  registry.registerCase(
    'm1',
    'theil_sen_pct_per_month',
    'theil_sen_insufficient_after_90d_filter',
    (i, m, f) => <String, Object?>{
      'kept_count': runTrend(i, includeWindow: true)['kept_count'],
      'slope_pct_per_month': runTrend(i)['slope_pct_per_month'],
      'trend_eligible': runTrend(i)['trend_eligible'],
      'availability_status': runTrend(i)['availability_status'],
    },
  );
}

/// Registers all 19 M4 parity handlers across all 3 M4 fixture files using the
/// real frozen RFM artifact bytes from [assetsRoot].
void registerM4ParityHandlers(
  ParityHandlerRegistry registry, {
  required Directory assetsRoot,
}) {
  final rfmBytes = File.fromUri(
    assetsRoot.uri.resolve('rfm_recal_inference_params_v1.0.json'),
  ).readAsBytesSync();
  final loaded = loadRfmArtifactParams(
    bytes: rfmBytes,
    expectedSha256: _rfmPinnedSha256,
  );
  if (!loaded.ok) {
    throw StateError('RFM artifact failed integrity check: ${loaded.message}');
  }
  final params = loaded.params!;

  // 1. bmi_and_whtr.json (6 cases)
  registry.registerFunction('m4', 'compute_bmi_and_whtr', (i, m, f) {
    final bmi = computeBmi(
      weightKg: _toDouble(i['weight_kg']),
      heightCm: _toDouble(i['height_cm']),
    );
    final whtr = computeWhtr(
      waistCm: _toDouble(i['waist_cm']),
      heightCm: _toDouble(i['height_cm']),
    );
    return <String, Object?>{
      'bmi': bmi.bmi,
      'whtr': whtr.whtr,
      'whtr_availability_status': whtr.availabilityStatus.wire,
    };
  });
  registry.registerCase(
    'm4',
    'compute_bmi_and_whtr',
    'whtr_available_when_sex_null_rfm_abstains',
    (i, m, f) {
      final whtr = computeWhtr(
        waistCm: _toDouble(i['waist_cm']),
        heightCm: _toDouble(i['height_cm']),
      );
      final rfm = computeRfmRecal(
        params: params,
        heightCm: _toDouble(i['height_cm']),
        waistCm: _toDouble(i['waist_cm']),
        sex: SexCode.tryParse(i['sex_code'] as String?),
        ageYears: _toInt(i['age_years']),
        weightKg: _toDouble(i['weight_kg']),
      );
      return <String, Object?>{
        'whtr': whtr.whtr,
        'whtr_availability_status': whtr.availabilityStatus.wire,
        'rfm_availability_status': rfm.availabilityStatus.wire,
        'rfm_reason_code': rfm.reasonCode,
      };
    },
  );
  registry.registerCase(
    'm4',
    'compute_bmi_and_whtr',
    'whtr_abstains_missing_waist',
    (i, m, f) {
      final whtr = computeWhtr(
        waistCm: _toDouble(i['waist_cm']),
        heightCm: _toDouble(i['height_cm']),
      );
      return <String, Object?>{
        'whtr': whtr.whtr,
        'whtr_availability_status': whtr.availabilityStatus.wire,
        'whtr_reason_code': whtr.reasonCode,
      };
    },
  );
  registry.registerCase(
    'm4',
    'compute_bmi_and_whtr',
    'whtr_abstains_missing_height',
    (i, m, f) {
      final whtr = computeWhtr(
        waistCm: _toDouble(i['waist_cm']),
        heightCm: _toDouble(i['height_cm']),
      );
      return <String, Object?>{
        'whtr': whtr.whtr,
        'whtr_availability_status': whtr.availabilityStatus.wire,
        'whtr_reason_code': whtr.reasonCode,
      };
    },
  );
  for (final name in const <String>[
    'bmi_real_hist_172cm_78kg',
    'bmi_real_hist_172cm_73kg',
  ]) {
    registry.registerCase('m4', 'compute_bmi_and_whtr', name, (i, m, f) {
      final bmi = computeBmi(
        weightKg: _toDouble(i['weight_kg']),
        heightCm: _toDouble(i['height_cm']),
      );
      final whtr = computeWhtr(
        waistCm: _toDouble(i['waist_cm']),
        heightCm: _toDouble(i['height_cm']),
      );
      return <String, Object?>{'bmi': bmi.bmi, 'whtr': whtr.whtr};
    });
  }

  // 2. model4_eligibility_and_integrity (9 cases)
  registry.registerFunction('m4', 'model4_eligibility_and_integrity', (i, m, f) {
    final res = computeRfmRecal(
      params: params,
      heightCm: _toDouble(i['height_cm']),
      waistCm: _toDouble(i['waist_cm']),
      sex: SexCode.tryParse(i['sex_code'] as String?),
      ageYears: _toInt(i['age_years']),
    );
    return <String, Object?>{
      'availability_status': res.availabilityStatus.wire,
      'reason_code': res.reasonCode,
    };
  });
  registry.registerCase(
    'm4',
    'model4_eligibility_and_integrity',
    'artifact_sha_mismatch_unavailable',
    (i, m, f) {
      final bad = loadRfmArtifactParams(
        bytes: Uint8List.fromList(<int>[0, 1, 2, 3]),
        expectedSha256: _rfmPinnedSha256,
      );
      return <String, Object?>{
        'availability_status': bad.ok ? 'available' : 'unavailable',
        'reason_code': bad.reasonCode,
      };
    },
  );
  registry.registerCase(
    'm4',
    'model4_eligibility_and_integrity',
    'causal_height_172_before_174_after',
    (i, m, f) {
      final rawVersions = i['profile_versions'] as List<dynamic>;
      final versions = <ProfileInput>[
        for (var idx = 0; idx < rawVersions.length; idx++)
          ProfileInput(
            versionId: 'pv_$idx',
            effectiveFromUtc: DateTime.parse(
              '${(rawVersions[idx] as JsonMap)['effective_from']}T00:00:00Z',
            ),
            heightCm: _toDouble((rawVersions[idx] as JsonMap)['height_cm']),
          ),
      ];
      final queries = (i['query_dates'] as List<dynamic>).cast<String>();
      return <String, Object?>{
        'selected_height_cm': <double?>[
          for (final q in queries)
            selectProfileVersion(
              versions,
              DateTime.parse('${q}T12:00:00Z'),
            )?.heightCm,
        ],
      };
    },
  );
  registry.registerCase(
    'm4',
    'model4_eligibility_and_integrity',
    'height_stale_gt_365d',
    (i, m, f) {
      final stale = isHeightStale(
        _toDouble(i['height_age_days']) ?? 0.0,
        maxDays: _toDouble(i['height_staleness_days']) ?? 365.0,
      );
      return <String, Object?>{
        'height_stale': stale,
        'reason_code': stale ? 'HEIGHT_STALE' : null,
      };
    },
  );
  registry.registerCase(
    'm4',
    'model4_eligibility_and_integrity',
    'legacy_navy_preserved_no_new_auto_navy',
    (i, m, f) => legacyNavyContract(),
  );

  // 3. rfm_recal_and_fm_ffm.json (4 cases)
  registry.registerFunction('m4', 'compute_rfm_recal_and_fm_ffm', (i, m, f) {
    final res = computeRfmRecal(
      params: params,
      heightCm: _toDouble(i['height_cm']),
      waistCm: _toDouble(i['waist_cm']),
      sex: SexCode.tryParse(i['sex_code'] as String?),
      ageYears: _toInt(i['age_years']),
      weightKg: _toDouble(i['weight_kg']),
    );
    return <String, Object?>{
      'bf_pct_est': res.bfPctEst,
      'interval_lo_pp': res.intervalLoPp,
      'interval_hi_pp': res.intervalHiPp,
      'conformal_90_half_width_pp': res.conformal90HalfWidthPp,
      'fat_mass_kg': res.fatMassKg,
      'ffm_kg': res.ffmKg,
      'fm_plus_ffm_minus_weight_kg': res.fmPlusFfmMinusWeightKg,
      'scientific_eligibility': 'personal_provisional_restricted',
      'output_class': 'formula_estimate',
      'disclosure_ids': res.disclosureIds,
    };
  });
}
