import '../common/analytic_enums.dart';
import '../common/analytic_result.dart';
import '../common/canonical_json.dart';
import '../common/causal_window.dart';
import '../common/normalized_inputs.dart';
import '../common/numeric.dart';
import '../config/method_registry.dart';
import 'm2_contracts.dart';

/// Pure Dart Model 2 (Restricted Recovery Foundation) engine.
///
/// Emits R2 [AnalyticResult] envelopes for:
/// - `checkin_descriptive_summary` (descriptive native 1-5 logs only; no readiness score)
/// - `b1_b2_recovery_baselines` (strictly disabled/abstained stub; `S1`/`S2` inactive, `S3` disabled)
///
/// Never invents composite scores, deload signals, medical claims, or crosswalks
/// to SoccerMon/PMData.
class M2RecoveryEngine {
  const M2RecoveryEngine({required this.registry});

  final MethodRegistry registry;

  List<AnalyticResult> evaluate({
    required Iterable<CheckinInput> checkins,
    required AsOf asOf,
    required DateTime calculatedAtUtc,
    int? pendingChanges,
    DateTime? lastFullSync,
    bool? syncIncomplete,
  }) {
    final eligible = <CheckinInput>[];
    var sawHistorical = false;
    for (final c in checkins) {
      final check = evaluateCheckinEligibility(c, asOf);
      if (check.eligible) {
        eligible.add(c);
        if (c.occurredAtUtc == null) sawHistorical = true;
      }
    }

    final sorted = stableSorted<CheckinInput>(eligible, (a, b) {
      final byDate = a.localDate.compareTo(b.localDate);
      if (byDate != 0) return byDate;
      final ta = a.occurredAtUtc?.toUtc();
      final tb = b.occurredAtUtc?.toUtc();
      if (ta == null && tb == null) return 0;
      if (ta == null) return -1;
      if (tb == null) return 1;
      return ta.compareTo(tb);
    });

    final distinctDays = sorted.map((c) => c.localDate).toSet().length;
    final latest = sorted.isEmpty ? null : sorted.last;
    final firstDate = sorted.isEmpty ? null : sorted.first.localDate.toString();
    final lastDate = latest?.localDate.toString();

    final hashPayload = <String, Object?>{
      'as_of_date': asOf.localDate.toString(),
      'checkins': <Map<String, Object?>>[for (final c in sorted) c.toJson()],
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
            'daily_checkins': sorted.length,
            'distinct_days': distinctDays,
          },
          firstObservationDate: firstDate,
          lastObservationDate: lastDate,
        );

    final summaryOut = registry.find('m2', 'checkin_descriptive_summary');
    if (summaryOut == null) {
      throw StateError('Missing M2 registry entry m2/checkin_descriptive_summary');
    }
    final baselineOut = registry.find('m2', 'b1_b2_recovery_baselines');
    if (baselineOut == null) {
      throw StateError('Missing M2 registry entry m2/b1_b2_recovery_baselines');
    }

    final results = <AnalyticResult>[];

    // 1. checkin_descriptive_summary (native 1-5 descriptive log summary only)
    if (latest == null) {
      results.add(
        summaryOut.newResult(
          availability: AvailabilityStatus.insufficient,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(summaryOut),
          value: null,
          reasonCodesOut: const <String>['MISSING_CHECKIN'],
          dataSufficiency: const <String, Object?>{
            'distinct_observation_days': 0,
          },
        ),
      );
    } else {
      results.add(
        summaryOut.newResult(
          availability: sawHistorical
              ? AvailabilityStatus.limited
              : AvailabilityStatus.available,
          calculatedAtUtc: calculatedAtUtc,
          provenance: provenanceFor(summaryOut),
          value: <String, Object?>{
            'local_date': latest.localDate.toString(),
            'occurred_at': latest.occurredAtUtc?.toUtc().toIso8601String(),
            'tz_offset_minutes': latest.tzOffsetMinutes,
            'energy': latest.energy,
            'sleep_quality': latest.sleepQuality,
            'motivation': latest.motivation,
            'soreness': latest.soreness,
            'fatigue': latest.fatigue,
            'stress': latest.stress,
            'pain_flag': latest.painFlag,
            'scale': m2NativeScale,
            'higher_is_better': m2HigherIsBetter,
            'higher_is_worse': m2HigherIsWorse,
            'crosswalk_to_soccermon_or_pmdata': false,
          },
          observationTimestamp: latest.occurredAtUtc?.toUtc(),
          reasonCodesOut: <String>[
            if (sawHistorical) 'HISTORICAL_DAY_RESOLUTION_ONLY',
          ],
          dataSufficiency: <String, Object?>{
            'distinct_observation_days': distinctDays,
          },
        ),
      );
    }

    // 2. b1_b2_recovery_baselines (strictly disabled stub; never active)
    results.add(
      baselineOut.newResult(
        availability: AvailabilityStatus.disabled,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenanceFor(baselineOut),
        value: null,
        reasonCodesOut: <String>[
          'NO_ELIGIBLE_APP_CHECKIN_FIELD',
          if (distinctDays < m2B2MinLoggedOutcomes) 'S0_INSUFFICIENT_HISTORY',
        ],
        dataSufficiency: <String, Object?>{
          'distinct_observation_days': distinctDays,
          'b2_min_logged_outcomes': m2B2MinLoggedOutcomes,
          'window_grid_days': m2WindowGridDays,
          'staleness_days': m2StalenessDays,
          's0_abstention': true,
          's1_active': false,
          's2_active': false,
          's3_disabled': true,
          'b3_descriptive_only': true,
        },
      ),
    );

    return results;
  }
}
