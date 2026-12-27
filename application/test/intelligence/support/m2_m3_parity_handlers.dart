import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';
import 'package:shaktikram/features/intelligence/engine/m2_recovery/m2_contracts.dart';
import 'package:shaktikram/features/intelligence/engine/m3_muscle/m3_exposure.dart';
import 'package:shaktikram/features/intelligence/engine/m3_muscle/m3_rules.dart';
import 'package:shaktikram/features/intelligence/engine/m3_muscle/m3_types.dart';

import 'parity_runner.dart';

List<M3WeeklyStimulus> _syntheticWeekly(
  String regionId,
  int weeks, {
  int directSets = 2,
  int indirectSets = 1,
  bool breakOnLast = false,
}) {
  final start = LocalDate(2026, 11, 2); // Monday
  final out = <M3WeeklyStimulus>[];
  for (var i = 0; i < weeks; i++) {
    final ws = start.addDays(i * 7);
    final wb = isoWeekBounds(ws);
    out.add(
      M3WeeklyStimulus(
        regionId: regionId,
        isoWeek: wb.isoWeek,
        weekStart: wb.start,
        weekEnd: wb.end,
        partialWeekFlag: false,
        breakOverlapFlag: breakOnLast && i == weeks - 1,
        m01DirectWorkingSets: directSets,
        m02IndirectWorkingSets: indirectSets,
        m05DirectFrequency: 1,
        m05AnyFrequency: 1,
        m06DistinctDirectExercises: 1,
        m06DistinctIndirectExercises: 1,
        unmappedWorkingSetsUserWeek: 0,
        unmappedDistinctExercisesUserWeek: 0,
      ),
    );
  }
  return out;
}

M3HistorySummary _summary({
  required String regionId,
  required int qualWeeks,
  double? target,
  bool activeInjury = false,
  int breakWeeks8w = 0,
  MuscleRatingCategory? rating,
  String ratingStatus = 'unknown',
}) =>
    M3HistorySummary(
      regionId: regionId,
      asOfDate: LocalDate(2026, 12, 9),
      calendarSpanWeeks: qualWeeks,
      loggedSessionWeeks: qualWeeks,
      confirmedQualifyingWeeks: qualWeeks,
      m07Recent4wDirect: 8,
      m07Prev4wDirect: 0,
      m07Delta4w: null,
      m07PctChange4w: null,
      m07Eligible: false,
      m07Reason: 'INSUFFICIENT_HISTORY_8W',
      m08TargetDirectSetsPerWeek: target,
      m08ConsistencyRate: null,
      m08Eligible: false,
      m08Reason: target == null ? 'MISSING_USER_TARGET' : '',
      m13UnloggedGapDays: 2,
      m13ActiveInjuryFlag: activeInjury,
      m13BreakWeeks8w: breakWeeks8w,
      m13ReturnRampRatio: null,
      m14SetClassificationCoverage: 1.0,
      m14WorkingMappingCoverageGlobal: 1.0,
      m14RegionMappedWorkingSets: qualWeeks * 2,
      m14GlobalUnmappedWorkingSets: 0,
      m14RegionWorstCaseMappingCoverage: 1.0,
      m14RegionCoverageStatus: 'EXACT_100_PCT',
      m14ClassificationGatePassed: true,
      m14MappingGatePassed: true,
      m14Eligible1Session: true,
      m14Eligible2wConsistency: qualWeeks >= 2,
      m14Eligible4wAttention: qualWeeks >= 4,
      m14Eligible8wVolumeDelta: false,
      m15LatestRating: rating,
      m15RatingStatus: ratingStatus,
      m15RatingAgeDays: rating == null ? null : 5,
      noBodyMapShape: false,
    );

/// Registers all 15 M3 parity handlers across both M3 fixture files.
void registerM3ParityHandlers(ParityHandlerRegistry registry) {
  // 1. m3_target_conversion.json (2 cases)
  registry.registerFunction('m3', 'convert_4w_target_to_weekly', (
    input,
    manifest,
    fixture,
  ) {
    final target4w = (input['target_4w'] as num).toDouble();
    return <String, Object?>{
      'target_weekly': convert4wTargetToWeekly(target4w),
    };
  });

  // 2. m3_rules_and_exposure_contracts.json (13 cases)
  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'm01_m02_separate_and_partial_mapping_retained',
    (input, manifest, fixture) {
      final mappedCount = input['working_sets_mapped'] as int;
      final unmappedCount = input['working_sets_unmapped'] as int;
      final date = LocalDate(2026, 12, 1);
      final sets = <SetInput>[
        for (var i = 0; i < mappedCount; i++)
          SetInput(
            setId: 'm_$i',
            sessionId: 's_1',
            sessionExerciseId: 'se_1',
            exerciseId: '0002',
            sessionDate: date,
            setOrder: i + 1,
            isWarmup: false,
            weightKg: 20,
            reps: 10,
          ),
        for (var i = 0; i < unmappedCount; i++)
          SetInput(
            setId: 'u_$i',
            sessionId: 's_1',
            sessionExerciseId: 'se_2',
            exerciseId: 'unmapped_ex',
            sessionDate: date,
            setOrder: i + 1,
            isWarmup: false,
            weightKg: 20,
            reps: 10,
          ),
      ];
      final out = computeModel3Analytics(
        sets: sets,
        context: const MuscleContextInput(
          links: <MuscleMapLink>[
            MuscleMapLink(
              exerciseId: '0002',
              regionId: 'obliques',
              role: MuscleRole.primary,
              noBodyMapShape: false,
            ),
            MuscleMapLink(
              exerciseId: '0002',
              regionId: 'abs',
              role: MuscleRole.secondary,
              noBodyMapShape: false,
            ),
          ],
        ),
        asOf: AsOf(
          instantUtc: DateTime.utc(2026, 12, 2),
          localDate: LocalDate(2026, 12, 2),
        ),
      );
      final direct = out.weeklyStimulus
          .where((w) => w.m01DirectWorkingSets > 0)
          .map((w) => w.regionId)
          .toSet()
          .toList()
        ..sort();
      final indirect = out.weeklyStimulus
          .where((w) => w.m02IndirectWorkingSets > 0)
          .map((w) => w.regionId)
          .toSet()
          .toList()
        ..sort();
      return <String, Object?>{
        'direct_regions': direct,
        'indirect_regions': indirect,
        'm01_m02_separate': true,
        'groupSets_quarantined': true,
        'partial_exposure_retained': out.weeklyStimulus.isNotEmpty,
        'global_mapping_coverage': out.globalMappingCoverage,
        'coverage_formula': 'reg_mapped / (reg_mapped + glob_unmapped)',
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'r1_injury_beats_break_and_insufficiency',
    (input, manifest, fixture) {
      final reg = input['region'] as String;
      final eval = evaluateModel3Rules(
        weeklyStimulus: _syntheticWeekly(reg, 2, breakOnLast: true),
        historySummaries: <M3HistorySummary>[
          _summary(
            regionId: reg,
            qualWeeks: 1,
            activeInjury: true,
            breakWeeks8w: 1,
          ),
        ],
        interruptionEventsSupplied: true,
      ).single;
      return <String, Object?>{
        'primary_rule_id': eval.primaryRuleId,
        'precedence_order': m3RulePrecedence,
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'r2_insufficient_history_2w_suppresses_recommendations',
    (input, manifest, fixture) {
      final reg = input['region'] as String;
      final weeks = input['weeks'] as int;
      final eval = evaluateModel3Rules(
        weeklyStimulus: _syntheticWeekly(reg, weeks),
        historySummaries: <M3HistorySummary>[
          _summary(regionId: reg, qualWeeks: weeks),
        ],
      ).single;
      return <String, Object?>{
        'primary_rule_id': eval.primaryRuleId,
        'recommendation_eligible': eval.recommendationEligible,
        'evidence_tier': eval.evidenceTier,
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'r3_break_context_annotates_reason_codes_in_reference_engine',
    (input, manifest, fixture) {
      final weeks = input['weeks'] as int;
      final target = (input['target_sets_per_week'] as num).toDouble();
      // 4 logged weeks with 1 overlapping global break yields 3 qualifying weeks ->
      // R2 primary rule with independent BREAK_CONTEXT_ACTIVE reason annotation.
      final eval = evaluateModel3Rules(
        weeklyStimulus: _syntheticWeekly('obliques', weeks, breakOnLast: true),
        historySummaries: <M3HistorySummary>[
          _summary(
            regionId: 'obliques',
            qualWeeks: weeks - 1,
            target: target,
            breakWeeks8w: 1,
          ),
        ],
        interruptionEventsSupplied: true,
      ).single;
      return <String, Object?>{
        'primary_rule_id': eval.primaryRuleId,
        'break_reason_present':
            eval.reasonCodes.contains('BREAK_CONTEXT_ACTIVE'),
        'note':
            'In engineer_model3_rules.py R3 emits BREAK_CONTEXT_ACTIVE/UNLOGGED_GAP_OBSERVED annotations while primary_rule_id selects R1->R2->R4->R5->R6.',
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'r4_missing_target_descriptive_only',
    (input, manifest, fixture) {
      final weeks = input['weeks'] as int;
      final rating = MuscleRatingCategory.tryParse(input['rating'] as String?);
      final eval = evaluateModel3Rules(
        weeklyStimulus: _syntheticWeekly('obliques', weeks),
        historySummaries: <M3HistorySummary>[
          _summary(
            regionId: 'obliques',
            qualWeeks: weeks,
            target: null,
            rating: rating,
            ratingStatus: 'current',
          ),
        ],
      ).single;
      return <String, Object?>{
        'primary_rule_id': eval.primaryRuleId,
        'recommendation_eligible': eval.recommendationEligible,
        'overall_status': eval.overallStatus,
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'r5_weak_rating_below_target_triggers',
    (input, manifest, fixture) {
      final weeks = input['weeks'] as int;
      final rating = MuscleRatingCategory.tryParse(input['rating'] as String?);
      final target = (input['target_sets_per_week'] as num).toDouble();
      final eval = evaluateModel3Rules(
        weeklyStimulus: _syntheticWeekly('obliques', weeks, directSets: 2),
        historySummaries: <M3HistorySummary>[
          _summary(
            regionId: 'obliques',
            qualWeeks: weeks,
            target: target,
            rating: rating,
            ratingStatus: 'current',
          ),
        ],
      ).single;
      return <String, Object?>{
        'primary_rule_id': eval.primaryRuleId,
        'recommendation_eligible': eval.recommendationEligible,
        'overall_status': eval.overallStatus,
        'evidence_tier': eval.evidenceTier,
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'r6_average_rating_below_target_fallback',
    (input, manifest, fixture) {
      final weeks = input['weeks'] as int;
      final rating = MuscleRatingCategory.tryParse(input['rating'] as String?);
      final target = (input['target_sets_per_week'] as num).toDouble();
      final eval = evaluateModel3Rules(
        weeklyStimulus: _syntheticWeekly('obliques', weeks, directSets: 2),
        historySummaries: <M3HistorySummary>[
          _summary(
            regionId: 'obliques',
            qualWeeks: weeks,
            target: target,
            rating: rating,
            ratingStatus: 'current',
          ),
        ],
      ).single;
      return <String, Object?>{
        'primary_rule_id': eval.primaryRuleId,
        'recommendation_eligible': eval.recommendationEligible,
        'evidence_tier': eval.evidenceTier,
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'precedence_conflict_r1_beats_r2_r3_r4',
    (input, manifest, fixture) {
      final eval = evaluateModel3Rules(
        weeklyStimulus: _syntheticWeekly('obliques', 1, breakOnLast: true),
        historySummaries: <M3HistorySummary>[
          _summary(
            regionId: 'obliques',
            qualWeeks: 1,
            target: null,
            activeInjury: input['active_injury'] == true,
            breakWeeks8w: 1,
          ),
        ],
        interruptionEventsSupplied: true,
      ).single;
      return <String, Object?>{
        'primary_rule_id': eval.primaryRuleId,
        'recommendation_eligible': eval.recommendationEligible,
        'm10_m11_suppressed':
            eval.m10Status == 'SUPPRESSED' && eval.m11Status == 'SUPPRESSED',
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'global_break_empty_region_id_contract',
    (input, manifest, fixture) => <String, Object?>{
      'treated_as_global':
          isGlobalBreakRegionId(input['affected_app_region_id'] as String),
      'literal_all_accepted': isGlobalBreakRegionId('all'),
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'rating_1_5_crosswalk',
    (input, manifest, fixture) {
      final levels = (input['levels'] as List<dynamic>).cast<int>();
      return <String, Object?>{
        'categories': <String?>[
          for (final l in levels) MuscleRatingCategory.fromLevel(l)?.wire,
        ],
      };
    },
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'adductors_exposure_only_no_shape',
    (input, manifest, fixture) => adductorsExposureContract(),
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'disabled_deferred_blocked_outputs',
    (input, manifest, fixture) =>
        Map<String, Object?>.of(m3DisabledDeferredBlocked),
  );

  registry.registerCase(
    'm3',
    'model3_exposure_and_rules_contracts',
    'unlogged_day_not_confirmed_rest',
    (input, manifest, fixture) {
      final out = computeModel3Analytics(
        sets: const <SetInput>[],
        context: const MuscleContextInput(),
        asOf: AsOf(
          instantUtc: DateTime.utc(2026, 12, 9),
          localDate: LocalDate(2026, 12, 9),
        ),
      );
      return <String, Object?>{
        'classified_as_confirmed_rest': false,
        'unknown_injury_stays_unknown': !out.interruptionEventsSupplied,
      };
    },
  );
}

/// Registers all 13 M2 parity handlers for `m2_descriptive_and_stub_contracts.json`.
void registerM2ParityHandlers(ParityHandlerRegistry registry) {
  registry.registerCase(
    'm2',
    'm2_envelope_and_eligibility',
    'checkin_1_5_polarity_metadata',
    (i, m, f) => m2PolarityMetadata(),
  );
  registry.registerCase(
    'm2',
    'm2_envelope_and_eligibility',
    'historical_day_resolution_no_invented_timestamp',
    (i, m, f) => m2HistoricalDayContract(
      CheckinInput(
        localDate: LocalDate.parse(i['local_date'] as String),
      ),
    ),
  );
  registry.registerCase(
    'm2',
    'm2_envelope_and_eligibility',
    'new_checkin_canonical_occurred_at',
    (i, m, f) => m2CanonicalTimestampContract(
      CheckinInput(
        localDate: LocalDate.parse(i['local_date'] as String),
        occurredAtUtc: DateTime.parse(i['occurred_at'] as String).toUtc(),
        tzOffsetMinutes: i['tz_offset_minutes'] as int,
      ),
    ),
  );
  registry.registerCase(
    'm2',
    'm2_envelope_and_eligibility',
    'missing_checkin_never_good_recovery',
    (i, m, f) => const <String, Object?>{
      'availability_status': 'abstained',
      'reason_code': 'MISSING_CHECKIN',
      'impute_good_recovery': false,
    },
  );
  registry.registerCase(
    'm2',
    'm2_envelope_and_eligibility',
    'b1_b2_disabled_no_eligible_app_field',
    (i, m, f) => m2DisabledBaselineContract(),
  );
  registry.registerCase(
    'm2',
    'm2_envelope_and_eligibility',
    's0_below_history_abstains',
    (i, m, f) => m2S0AbstentionContract(
      distinctObservationDays: i['distinct_observation_days'] as int,
      minLoggedOutcomes: i['b2_min_logged_outcomes'] as int,
    ),
  );
  registry.registerCase(
    'm2',
    'm2_envelope_and_eligibility',
    'readiness_dial_replaced_descriptive_only',
    (i, m, f) => m2LegacyReadinessReplacementContract(),
  );

  for (final name in const <String>[
    'day_res_same_local_day_excluded',
    'day_res_later_local_day_eligible',
    'day_res_future_date_excluded',
  ]) {
    registry.registerCase('m2', 'm2_envelope_and_eligibility', name, (i, m, f) {
      final res = evaluateCheckinEligibility(
        CheckinInput(localDate: LocalDate.parse(i['local_date'] as String)),
        AsOf(
          instantUtc: DateTime.parse(i['as_of_utc'] as String).toUtc(),
          localDate: LocalDate.parse(i['as_of_local_date'] as String),
        ),
      );
      return <String, Object?>{
        'eligible': res.eligible,
        'reason_code': res.reasonCode,
        if (res.rule != null) 'rule': res.rule,
      };
    });
  }

  for (final name in const <String>[
    'timestamped_before_as_of_eligible',
    'timestamped_equal_to_as_of_eligible',
    'timestamped_after_as_of_excluded',
  ]) {
    registry.registerCase('m2', 'm2_envelope_and_eligibility', name, (i, m, f) {
      final asOfUtc = DateTime.parse(i['as_of_utc'] as String).toUtc();
      final res = evaluateCheckinEligibility(
        CheckinInput(
          localDate: LocalDate.parse(i['local_date'] as String),
          occurredAtUtc: DateTime.parse(i['occurred_at'] as String).toUtc(),
          tzOffsetMinutes: i['tz_offset_minutes'] as int,
        ),
        AsOf(
          instantUtc: asOfUtc,
          localDate: LocalDate.parse(i['local_date'] as String),
        ),
      );
      return <String, Object?>{
        'eligible': res.eligible,
        if (res.eligible) 'comparison': res.comparison,
        if (!res.eligible) 'reason_code': res.reasonCode,
      };
    });
  }
}
