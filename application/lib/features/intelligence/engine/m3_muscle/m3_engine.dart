import '../common/analytic_enums.dart';
import '../common/analytic_result.dart';
import '../common/canonical_json.dart';
import '../common/causal_window.dart';
import '../common/normalized_inputs.dart';
import '../config/method_registry.dart';
import 'm3_exposure.dart';
import 'm3_rules.dart';
import 'm3_types.dart';

/// Pure Dart Model 3 (Muscle Development) engine.
///
/// Emits R2 [AnalyticResult] envelopes for all 5 registered M3 output families
/// using registry metadata verbatim. Implementation does not activate
/// recommendations or close the conditional D-F06 semantic audit.
class M3MuscleEngine {
  const M3MuscleEngine({
    required this.registry,
    this.config = const M3Config(),
  });

  final MethodRegistry registry;
  final M3Config config;

  List<AnalyticResult> evaluate({
    required Iterable<SetInput> sets,
    required MuscleContextInput context,
    required AsOf asOf,
    required DateTime calculatedAtUtc,
    int? pendingChanges,
    DateTime? lastFullSync,
    bool? syncIncomplete,
  }) {
    final analytics = computeModel3Analytics(
      sets: sets,
      context: context,
      asOf: asOf,
      config: config,
    );
    final rules = evaluateModel3Rules(
      weeklyStimulus: analytics.weeklyStimulus,
      historySummaries: analytics.historySummaries,
      config: config,
      interruptionEventsSupplied: analytics.interruptionEventsSupplied,
    );

    final causalSets = causalFilter<SetInput>(
      sets,
      asOf: asOf,
      dayResolutionPolicy: const ThroughAsOfDatePolicy(),
    );
    String? firstDate;
    String? lastDate;
    if (causalSets.isNotEmpty) {
      final dates = causalSets.map((s) => s.sessionDate).toList()..sort();
      firstDate = dates.first.toString();
      lastDate = dates.last.toString();
    }

    final hashPayload = <String, Object?>{
      'as_of_date': asOf.localDate.toString(),
      'sets': <Map<String, Object?>>[for (final s in causalSets) s.toJson()],
      'context': context.toJson(),
      'parameter_version': config.parameterVersion,
    };

    Provenance provenanceFor(RegistryOutput out) => Provenance(
          inputsHash: computeInputsHash(
            methodId: out.methodId,
            methodVersion: out.methodVersion,
            configVersion: out.configVersion,
            inputs: hashPayload,
          ),
          pendingChanges: pendingChanges,
          lastFullSync: lastFullSync,
          syncIncomplete: syncIncomplete,
          sourceCounts: <String, int>{
            'sets': causalSets.length,
            'regions': analytics.historySummaries.length,
          },
          firstObservationDate: firstDate,
          lastObservationDate: lastDate,
        );

    RegistryOutput req(String id) {
      final out = registry.find('m3', id);
      if (out == null) throw StateError('Missing M3 registry entry m3/$id');
      return out;
    }

    final hasPartial = analytics.globalUnmappedWorkingSets > 0;
    final hasAnyHistory = analytics.historySummaries.isNotEmpty;
    final baseReasons = <String>[
      if (hasPartial) 'PARTIAL_MAPPING',
      if (analytics.unmappedExercises.isNotEmpty) 'UNMAPPED_EXERCISE',
      if (analytics.hasNoShapeExposure) 'NO_BODY_MAP_SHAPE',
    ];

    final expStatus = !analytics.mappingSupplied
        ? AvailabilityStatus.abstained
        : (!hasAnyHistory && causalSets.isEmpty
            ? AvailabilityStatus.insufficient
            : (hasPartial
                ? AvailabilityStatus.limited
                : AvailabilityStatus.available));

    final results = <AnalyticResult>[];

    // 1. m01_direct_m02_indirect_exposure
    final m01Out = req('m01_direct_m02_indirect_exposure');
    results.add(
      m01Out.newResult(
        availability: expStatus,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(m01Out),
        value: <String, Object?>{
          'weekly': <Map<String, Object?>>[
            for (final w in analytics.weeklyStimulus) w.toJson(),
          ],
          'global_classification_coverage':
              analytics.globalClassificationCoverage,
          'global_mapping_coverage': analytics.globalMappingCoverage,
          'global_unmapped_working_sets': analytics.globalUnmappedWorkingSets,
        },
        reasonCodesOut: baseReasons,
      ),
    );

    // 2. m05_m06_frequency_diversity
    final m05Out = req('m05_m06_frequency_diversity');
    results.add(
      m05Out.newResult(
        availability: expStatus,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(m05Out),
        value: <String, Object?>{
          'weekly': <Map<String, Object?>>[
            for (final w in analytics.weeklyStimulus)
              <String, Object?>{
                'region_id': w.regionId,
                'iso_week': w.isoWeek,
                'm05_direct_frequency': w.m05DirectFrequency,
                'm05_any_frequency': w.m05AnyFrequency,
                'm06_distinct_direct_exercises': w.m06DistinctDirectExercises,
                'm06_distinct_indirect_exercises':
                    w.m06DistinctIndirectExercises,
              },
          ],
        },
        reasonCodesOut: baseReasons,
      ),
    );

    // 3. m07_m08_delta_consistency
    final m07Out = req('m07_m08_delta_consistency');
    final m07Reasons = <String>{
      if (analytics.historySummaries.any((h) => !h.m07Eligible))
        'INSUFFICIENT_HISTORY_8W',
      if (analytics.historySummaries
          .any((h) => h.m08Reason == 'INSUFFICIENT_HISTORY_2W'))
        'INSUFFICIENT_HISTORY_2W',
      if (analytics.historySummaries
          .any((h) => h.m08Reason == 'MISSING_USER_TARGET'))
        'MISSING_USER_TARGET',
    };
    final anyM07OrM08 = analytics.historySummaries
        .any((h) => h.m07Eligible || h.m08Eligible);
    results.add(
      m07Out.newResult(
        availability: !hasAnyHistory
            ? AvailabilityStatus.insufficient
            : (anyM07OrM08
                ? AvailabilityStatus.limited
                : AvailabilityStatus.insufficient),
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(m07Out),
        value: <String, Object?>{
          'regions': <Map<String, Object?>>[
            for (final h in analytics.historySummaries)
              <String, Object?>{
                'region_id': h.regionId,
                'm07_recent_4w_direct': h.m07Recent4wDirect,
                'm07_prev_4w_direct': h.m07Prev4wDirect,
                'm07_delta_4w': h.m07Delta4w,
                'm07_pct_change_4w': h.m07PctChange4w,
                'm07_eligible': h.m07Eligible,
                'm08_target_direct_sets_per_week': h.m08TargetDirectSetsPerWeek,
                'm08_consistency_rate': h.m08ConsistencyRate,
                'm08_eligible': h.m08Eligible,
              },
          ],
          'balance_descriptive': <Map<String, Object?>>[
            for (final b in analytics.balanceDescriptive) b.toJson(),
          ],
        },
        reasonCodesOut: m07Reasons.toList(growable: false),
      ),
    );

    // 4. m13_m14_context_sufficiency
    final m13Out = req('m13_m14_context_sufficiency');
    final m13Reasons = <String>{
      if (!analytics.interruptionEventsSupplied) 'INJURY_STATUS_UNKNOWN',
      if (analytics.historySummaries.any((h) => h.m13BreakWeeks8w > 0))
        'BREAK_CONTEXT_ACTIVE',
      if (analytics.historySummaries
          .any((h) => (h.m13UnloggedGapDays ?? 0) > 7))
        'UNLOGGED_GAP_OBSERVED',
      if (analytics.historySummaries.any((h) => !h.m14ClassificationGatePassed))
        'LOW_CLASSIFICATION_COVERAGE',
      if (analytics.historySummaries.any((h) => !h.m14MappingGatePassed))
        'UNCERTAIN_OR_LOW_MAPPING_COVERAGE',
    };
    results.add(
      m13Out.newResult(
        availability: !hasAnyHistory
            ? AvailabilityStatus.insufficient
            : (m13Reasons.isEmpty
                ? AvailabilityStatus.available
                : AvailabilityStatus.limited),
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(m13Out),
        value: <String, Object?>{
          'regions': <Map<String, Object?>>[
            for (final h in analytics.historySummaries)
              <String, Object?>{
                'region_id': h.regionId,
                'm13_unlogged_gap_days': h.m13UnloggedGapDays,
                'm13_active_injury_flag': h.m13ActiveInjuryFlag,
                'm13_break_weeks_8w': h.m13BreakWeeks8w,
                'm13_return_ramp_ratio': h.m13ReturnRampRatio,
                'm14_set_classification_coverage':
                    h.m14SetClassificationCoverage,
                'm14_working_mapping_coverage_global':
                    h.m14WorkingMappingCoverageGlobal,
                'm14_region_mapped_working_sets': h.m14RegionMappedWorkingSets,
                'm14_global_unmapped_working_sets':
                    h.m14GlobalUnmappedWorkingSets,
                'm14_region_worst_case_mapping_coverage':
                    h.m14RegionWorstCaseMappingCoverage,
                'm14_region_coverage_status': h.m14RegionCoverageStatus,
                'm14_classification_gate_passed': h.m14ClassificationGatePassed,
                'm14_mapping_gate_passed': h.m14MappingGatePassed,
                'm15_latest_rating': h.m15LatestRating?.wire,
                'm15_rating_status': h.m15RatingStatus,
                'm15_rating_age_days': h.m15RatingAgeDays,
              },
          ],
        },
        reasonCodesOut: m13Reasons.toList(growable: false),
      ),
    );

    // 5. r1_r6_muscle_rules (registry keeps eligible=false, active=false;
    // primary_rule_id lives inside object value; BREAK_CONTEXT_ACTIVE lives in reason_codes).
    final rOut = req('r1_r6_muscle_rules');
    final allRuleReasons = <String>{
      for (final r in rules) ...r.reasonCodes,
    };
    final topPrimary = rules.isEmpty ? null : rules.first.primaryRuleId;
    results.add(
      rOut.newResult(
        availability: rules.isEmpty
            ? AvailabilityStatus.insufficient
            : AvailabilityStatus.limited,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(rOut),
        value: <String, Object?>{
          'primary_rule_id': topPrimary,
          'precedence_order': m3RulePrecedence,
          'evaluations': <Map<String, Object?>>[
            for (final r in rules) r.toJson(),
          ],
        },
        reasonCodesOut: allRuleReasons.toList(growable: false),
      ),
    );

    return results;
  }
}
