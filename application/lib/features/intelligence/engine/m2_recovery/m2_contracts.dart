import '../common/analytic_enums.dart';
import '../common/causal_window.dart';
import '../common/normalized_inputs.dart';

/// Native 1-5 questionnaire metadata for Model 2 descriptive-only check-ins.
/// No crosswalk to external SoccerMon (1-10/1-5) or PMData (0-10/0-5) scales.
const List<int> m2NativeScale = <int>[1, 5];
const List<String> m2HigherIsBetter = <String>[
  'energy',
  'sleep_quality',
  'motivation',
];
const List<String> m2HigherIsWorse = <String>[
  'soreness',
  'fatigue',
  'stress',
];

/// Frozen scientific baseline contract parameters (reference only — NOT active
/// on the current application questionnaire).
const int m2B2MinLoggedOutcomes = 3;
const List<int> m2WindowGridDays = <int>[7, 14, 28];
const int m2StalenessDays = 7;

/// SoccerMon/PMData contract reconciliation metadata (per Phase F Addendum §2).
const String m2SoccerMonDayFatigueEvidenceClassNote = 'secondary';

/// Outcome of causal eligibility evaluation for one check-in observation.
class CheckinEligibility {
  const CheckinEligibility({
    required this.eligible,
    required this.reasonCode,
    this.comparison,
    this.rule,
  });

  final bool eligible;
  final String? reasonCode;
  final String? comparison;
  final String? rule;
}

/// Evaluates causal eligibility of [checkin] at [asOf] using the finalized
/// IT-03a R1 causal policy:
/// - Timestamped rows (`occurredAtUtc != null`): `occurred_at <= as_of_utc`.
/// - Historical day-resolution rows (`occurredAtUtc == null`): strictly prior
///   local day (`as_of_local_date > record.local_date`). Same-day and future
///   records are excluded; `created_at` is never used.
CheckinEligibility evaluateCheckinEligibility(
  CheckinInput checkin,
  AsOf asOf,
) {
  final stamp = checkin.observation;
  final at = stamp.occurredAtUtc;
  if (at != null) {
    final eligible = isObservedBy(stamp, asOf, const PriorDaysOnlyPolicy());
    return CheckinEligibility(
      eligible: eligible,
      reasonCode: eligible ? null : 'FUTURE_OBSERVATION_EXCLUDED',
      comparison: 'occurred_at <= as_of_utc',
    );
  }

  if (checkin.localDate.isAfter(asOf.localDate)) {
    return const CheckinEligibility(
      eligible: false,
      reasonCode: 'FUTURE_OBSERVATION_EXCLUDED',
    );
  }
  if (checkin.localDate == asOf.localDate) {
    return const CheckinEligibility(
      eligible: false,
      reasonCode: 'SAME_DAY_DAY_RESOLUTION_EXCLUDED',
      rule: 'as_of_local_date > record.local_date',
    );
  }
  return const CheckinEligibility(
    eligible: true,
    reasonCode: 'HISTORICAL_DAY_RESOLUTION_ONLY',
  );
}

/// Descriptive polarity metadata contract (no composite readiness score).
Map<String, Object?> m2PolarityMetadata() => const <String, Object?>{
      'scale': m2NativeScale,
      'higher_is_better': m2HigherIsBetter,
      'higher_is_worse': m2HigherIsWorse,
      'scientific_eligibility': 'descriptive_only',
      'crosswalk_to_soccermon_or_pmdata': false,
    };

/// Historical day-resolution contract (never backfills timestamps or reads `created_at`).
Map<String, Object?> m2HistoricalDayContract(CheckinInput checkin) =>
    <String, Object?>{
      'observation_date': checkin.localDate.toString(),
      'occurred_at_backfilled': checkin.occurredAtUtc?.toUtc().toIso8601String(),
      'use_created_at_as_observation_time': false,
      'reason_code': 'HISTORICAL_DAY_RESOLUTION_ONLY',
    };

/// New timestamped check-in canonical field contract.
Map<String, Object?> m2CanonicalTimestampContract(CheckinInput checkin) =>
    <String, Object?>{
      'canonical_field': 'occurred_at',
      'tz_offset_minutes': checkin.tzOffsetMinutes,
      'duplicate_observed_at_field': false,
      'questionnaire_version_deferred': true,
    };

/// B1/B2 disabled baseline stub contract (`S0` abstain, `S1`/`S2` inactive, `S3` disabled).
Map<String, Object?> m2DisabledBaselineContract() => <String, Object?>{
      'availability_status': AvailabilityStatus.disabled.wire,
      'output_class': OutputClass.statisticalBaseline.wire,
      's0_abstention': true,
      's1_active': false,
      's2_active': false,
      's3_disabled': true,
      'reason_code': 'NO_ELIGIBLE_APP_CHECKIN_FIELD',
    };

/// S0 below-history abstention contract.
Map<String, Object?> m2S0AbstentionContract({
  required int distinctObservationDays,
  int minLoggedOutcomes = m2B2MinLoggedOutcomes,
}) {
  final below = distinctObservationDays < minLoggedOutcomes;
  return <String, Object?>{
    'availability_status':
        below ? AvailabilityStatus.abstained.wire : AvailabilityStatus.disabled.wire,
    'fallback': below ? 'S0_INSUFFICIENT_HISTORY' : 'NO_ELIGIBLE_APP_CHECKIN_FIELD',
    'b3_descriptive_only': true,
  };
}

/// Legacy readiness dial replacement contract (`OD-05` / `D-F10`).
Map<String, Object?> m2LegacyReadinessReplacementContract() =>
    const <String, Object?>{
      'show_in_intelligence': false,
      'manual_planning_preserved': true,
      'disclosure_id': 'DIS_M2_DESCRIPTIVE_ONLY',
    };
