import '../common/local_date.dart';
import '../common/normalized_inputs.dart';
import '../common/numeric.dart';
import 'm1_formulas.dart';

/// Enriched set row used internally by M1 session aggregation.
class M1SetRecord {
  const M1SetRecord({
    required this.set,
    required this.exerciseType,
    required this.equipmentType,
  });

  final SetInput set;
  final ExerciseKind exerciseType;
  final String equipmentType;

  String get equipmentKey => '$equipmentType@${set.sessionDate}';
}

/// Relative-intensity distribution shares across eligible working sets.
class IntensityShares {
  const IntensityShares({
    required this.lt60,
    required this.b60to75,
    required this.b75to85,
    required this.ge85,
  });

  final double lt60;
  final double b60to75;
  final double b75to85;
  final double ge85;

  Map<String, Object?> toJson() => <String, Object?>{
        'lt_60': lt60,
        '60_75': b60to75,
        '75_85': b75to85,
        'ge_85': ge85,
      };
}

/// Causal deterministic aggregates for one `(sessionId, exerciseId, equipmentType)`.
/// Distinct same-day sessions are never merged.
class M1SessionAggregate {
  const M1SessionAggregate({
    required this.sessionId,
    required this.exerciseId,
    required this.equipmentType,
    required this.sessionDate,
    required this.workingSetCount,
    required this.warmupSetCount,
    required this.lowConfSetCount,
    required this.f02SessionBestE1rmKg,
    required this.f02LowConf,
    required this.f03PriorBestKg,
    required this.f03CumulativeBestKg,
    required this.f03Rolling28dKg,
    required this.f05AbsStrength90dKg,
    required this.f06RepPrFlag,
    required this.f06MaxRepsGe80Pct,
    required this.f07SessionVolumeLoadKg,
    required this.f08RelIntensitySets,
    required this.f08MeanRelIntensity,
    required this.f08MaxRelIntensity,
    required this.f08Shares,
    required this.f09Exposures7d,
    required this.f09Exposures28d,
    required this.f09DaysSinceLastExposure,
    required this.f10E1rmPrFlag,
    required this.f10PrPctGain,
    required this.f10PrCount8w,
    required this.f10PrCount12w,
  });

  final String sessionId;
  final String exerciseId;
  final String equipmentType;
  final LocalDate sessionDate;
  final int workingSetCount;
  final int warmupSetCount;
  final int lowConfSetCount;
  final double? f02SessionBestE1rmKg;
  final bool f02LowConf;
  final double? f03PriorBestKg;
  final double? f03CumulativeBestKg;
  final double? f03Rolling28dKg;
  final double? f05AbsStrength90dKg;
  final int? f06RepPrFlag;
  final int? f06MaxRepsGe80Pct;
  final double f07SessionVolumeLoadKg;
  final List<double> f08RelIntensitySets;
  final double? f08MeanRelIntensity;
  final double? f08MaxRelIntensity;
  final IntensityShares? f08Shares;
  final int f09Exposures7d;
  final int f09Exposures28d;
  final int? f09DaysSinceLastExposure;
  final bool f10E1rmPrFlag;
  final double? f10PrPctGain;
  final int f10PrCount8w;
  final int f10PrCount12w;
}

class _SessionBucket {
  _SessionBucket(this.sessionId, this.exerciseId, this.equipmentType, this.sessionDate);

  final String sessionId;
  final String exerciseId;
  final String equipmentType;
  final LocalDate sessionDate;
  final List<M1SetRecord> rows = <M1SetRecord>[];
}

/// Computes causally ordered per-session aggregates isolated by
/// `(exerciseId, equipmentType)` while keeping distinct `sessionId`s separate.
List<M1SessionAggregate> computeSessionAggregates(
  Iterable<M1SetRecord> records, {
  required E1rmFormula formula,
  int maxRepsCap = 10,
}) {
  // Group strictly by (sessionId, exerciseId, equipmentType).
  final bySession = <String, _SessionBucket>{};
  for (final rec in records) {
    final key =
        '${rec.set.sessionId}\u0000${rec.set.exerciseId}\u0000${rec.equipmentType}';
    final bucket = bySession.putIfAbsent(
      key,
      () => _SessionBucket(
        rec.set.sessionId,
        rec.set.exerciseId,
        rec.equipmentType,
        rec.set.sessionDate,
      ),
    );
    bucket.rows.add(rec);
  }

  // Partition session buckets by (exerciseId, equipmentType) for isolation.
  final bySeries = <String, List<_SessionBucket>>{};
  for (final bucket in bySession.values) {
    final key = '${bucket.exerciseId}\u0000${bucket.equipmentType}';
    (bySeries[key] ??= <_SessionBucket>[]).add(bucket);
  }

  final out = <M1SessionAggregate>[];
  for (final series in bySeries.values) {
    final ordered = stableSorted<_SessionBucket>(series, (a, b) {
      final byDate = a.sessionDate.compareTo(b.sessionDate);
      return byDate != 0 ? byDate : a.sessionId.compareTo(b.sessionId);
    });

    final priorBestByDate = <({LocalDate date, String sessionId, double best})>[];
    final priorExposureSessions = <({LocalDate date, String sessionId})>[];
    final prDates = <LocalDate>[];
    final maxRepsByPrior = <int, double>{};
    double? runningCumulative;
    LocalDate? lastDate;

    for (final bucket in ordered) {
      final orderedRows = stableSorted<M1SetRecord>(
        bucket.rows,
        (a, b) => a.set.setOrder.compareTo(b.set.setOrder),
      );

      var warmupCount = 0;
      var workingCount = 0;
      var lowConfCount = 0;
      var volumeLoad = 0.0;
      double? bestStandardE1rm;
      double? bestAnyE1rm;
      var bestLowConf = false;
      final relIntensities = <double>[];
      int? maxRepsGe80;
      var repPrReps = 0;
      var hasRepPr = false;

      // Prior best strictly before this session (earlier date or earlier sessionId on same date).
      final priorEntries = priorBestByDate
          .where((p) =>
              p.date.isBefore(bucket.sessionDate) ||
              (p.date == bucket.sessionDate &&
                  p.sessionId.compareTo(bucket.sessionId) < 0))
          .toList(growable: false);
      final priorBest = priorEntries.isEmpty
          ? null
          : priorEntries
              .map((p) => p.best)
              .reduce((a, b) => a >= b ? a : b);

      for (final rec in orderedRows) {
        if (rec.set.isWarmup) {
          warmupCount++;
          continue;
        }
        final w = rec.set.weightKg;
        final r = rec.set.reps;
        final e1rm = computeE1rm(
          weightKg: w,
          reps: r,
          formula: formula,
          maxRepsCap: maxRepsCap,
          exerciseType: rec.exerciseType,
        );
        if (w != null && w > 0 && r != null && r >= 1 && e1rm.eligible) {
          workingCount++;
          volumeLoad += w * r;
          final v = e1rm.e1rmKg!;
          if (bestAnyE1rm == null || v > bestAnyE1rm) {
            bestAnyE1rm = v;
          }
          if (e1rm.lowConf) {
            lowConfCount++;
          } else if (bestStandardE1rm == null || v > bestStandardE1rm) {
            bestStandardE1rm = v;
          }
          if (priorBest != null && priorBest > 0) {
            final ri = w / priorBest;
            relIntensities.add(ri);
            if (ri >= 0.80 && (maxRepsGe80 == null || r > maxRepsGe80)) {
              maxRepsGe80 = r;
            }
          }
          final prevAtReps = maxRepsByPrior[r];
          if (prevAtReps != null && w > prevAtReps) {
            hasRepPr = true;
            if (r > repPrReps) repPrReps = r;
          }
        }
      }

      // Prefer standard-confidence (reps <= maxRepsCap) working sets for session best;
      // fall back to low-confidence sets only when no standard-confidence set exists.
      final bestE1rm = bestStandardE1rm ?? bestAnyE1rm;
      bestLowConf = bestStandardE1rm == null && bestAnyE1rm != null;

      if (bestE1rm != null) {
        runningCumulative = runningCumulative == null
            ? bestE1rm
            : (bestE1rm > runningCumulative ? bestE1rm : runningCumulative);
      }

      final isE1rmPr =
          priorBest != null && bestE1rm != null && bestE1rm > priorBest;
      final pctGain = isE1rmPr
          ? ((bestE1rm - priorBest) / priorBest) * 100.0
          : null;
      if (isE1rmPr) {
        prDates.add(bucket.sessionDate);
      }

      // Rolling 28d and 90d maxima including this session.
      double? maxInDays(int days) {
        final start = bucket.sessionDate.addDays(-(days - 1));
        double? best;
        for (final p in priorBestByDate) {
          if (!p.date.isBefore(start) && !p.date.isAfter(bucket.sessionDate)) {
            best = best == null ? p.best : (p.best > best ? p.best : best);
          }
        }
        if (bestE1rm != null) {
          best = best == null
              ? bestE1rm
              : (bestE1rm > best ? bestE1rm : best);
        }
        return best;
      }

      // Exposure counts strictly within trailing 7d / 28d windows inclusive of current session.
      // Uses priorExposureSessions (not priorBestByDate) so confirmed bodyweight/assisted/duration
      // sessions without e1RM are still counted.
      int exposuresInDays(int days) {
        final start = bucket.sessionDate.addDays(-(days - 1));
        var count = 1; // this session
        for (final p in priorExposureSessions) {
          if (!p.date.isBefore(start) && !p.date.isAfter(bucket.sessionDate)) {
            count++;
          }
        }
        return count;
      }

      int countPrsInDays(int days) {
        final start = bucket.sessionDate.addDays(-(days - 1));
        return prDates
            .where((d) => !d.isBefore(start) && !d.isAfter(bucket.sessionDate))
            .length;
      }

      final daysSinceLast = lastDate?.daysUntil(bucket.sessionDate);

      double? meanRi;
      double? maxRi;
      IntensityShares? shares;
      if (relIntensities.isNotEmpty) {
        final sum = relIntensities.fold<double>(0.0, (a, b) => a + b);
        meanRi = sum / relIntensities.length;
        maxRi = relIntensities.reduce((a, b) => a >= b ? a : b);
        var lt60 = 0, b60 = 0, b75 = 0, ge85 = 0;
        for (final ri in relIntensities) {
          if (ri < 0.60) {
            lt60++;
          } else if (ri < 0.75) {
            b60++;
          } else if (ri < 0.85) {
            b75++;
          } else {
            ge85++;
          }
        }
        final n = relIntensities.length.toDouble();
        shares = IntensityShares(
          lt60: lt60 / n,
          b60to75: b60 / n,
          b75to85: b75 / n,
          ge85: ge85 / n,
        );
      }

      final rolling28d = maxInDays(28);
      final rolling90d = maxInDays(90);
      final exp7d = exposuresInDays(7);
      final exp28d = exposuresInDays(28);

      // Record this session for subsequent causal sessions.
      priorExposureSessions.add((
        date: bucket.sessionDate,
        sessionId: bucket.sessionId,
      ));
      if (bestE1rm != null) {
        priorBestByDate.add((
          date: bucket.sessionDate,
          sessionId: bucket.sessionId,
          best: bestE1rm,
        ));
      }
      for (final rec in orderedRows) {
        if (rec.set.isWarmup) continue;
        final w = rec.set.weightKg;
        final r = rec.set.reps;
        if (w != null && w > 0 && r != null && r >= 1) {
          final prev = maxRepsByPrior[r];
          if (prev == null || w > prev) maxRepsByPrior[r] = w;
        }
      }
      lastDate = bucket.sessionDate;

      out.add(
        M1SessionAggregate(
          sessionId: bucket.sessionId,
          exerciseId: bucket.exerciseId,
          equipmentType: bucket.equipmentType,
          sessionDate: bucket.sessionDate,
          workingSetCount: workingCount,
          warmupSetCount: warmupCount,
          lowConfSetCount: lowConfCount,
          f02SessionBestE1rmKg: bestE1rm,
          f02LowConf: bestLowConf,
          f03PriorBestKg: priorBest,
          f03CumulativeBestKg: runningCumulative,
          f03Rolling28dKg: rolling28d,
          f05AbsStrength90dKg: rolling90d,
          f06RepPrFlag: hasRepPr ? repPrReps : (maxRepsGe80 ?? 0),
          f06MaxRepsGe80Pct: maxRepsGe80,
          f07SessionVolumeLoadKg: volumeLoad,
          f08RelIntensitySets: relIntensities,
          f08MeanRelIntensity: meanRi,
          f08MaxRelIntensity: maxRi,
          f08Shares: shares,
          f09Exposures7d: exp7d,
          f09Exposures28d: exp28d,
          f09DaysSinceLastExposure: daysSinceLast,
          f10E1rmPrFlag: isE1rmPr,
          f10PrPctGain: pctGain,
          f10PrCount8w: countPrsInDays(56),
          f10PrCount12w: countPrsInDays(84),
        ),
      );
    }
  }

  return stableSorted<M1SessionAggregate>(out, (a, b) {
    final byDate = a.sessionDate.compareTo(b.sessionDate);
    if (byDate != 0) return byDate;
    final byEx = a.exerciseId.compareTo(b.exerciseId);
    if (byEx != 0) return byEx;
    final byEq = a.equipmentType.compareTo(b.equipmentType);
    return byEq != 0 ? byEq : a.sessionId.compareTo(b.sessionId);
  });
}
