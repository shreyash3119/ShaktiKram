import '../common/causal_window.dart';
import '../common/local_date.dart';
import '../common/normalized_inputs.dart';
import '../common/numeric.dart';
import 'm3_types.dart';

/// ISO-8601 week (`YYYY-Www`) and Monday..Sunday calendar bounds matching
/// Python `date.isocalendar()`.
({String isoWeek, LocalDate start, LocalDate end}) isoWeekBounds(LocalDate d) {
  final dt = DateTime.utc(d.year, d.month, d.day);
  final weekday = dt.weekday; // 1 = Monday .. 7 = Sunday
  final weekStart = d.addDays(-(weekday - 1));
  final weekEnd = weekStart.addDays(6);
  // Thursday of this ISO week fixes the ISO week-numbering year.
  final thursday = weekStart.addDays(3);
  final jan4 = LocalDate(thursday.year, 1, 4);
  final jan4Weekday = DateTime.utc(jan4.year, jan4.month, jan4.day).weekday;
  final week1Start = jan4.addDays(-(jan4Weekday - 1));
  final weekNum = (week1Start.daysUntil(weekStart) ~/ 7) + 1;
  final isoWeek =
      '${thursday.year.toString().padLeft(4, '0')}-W${weekNum.toString().padLeft(2, '0')}';
  return (isoWeek: isoWeek, start: weekStart, end: weekEnd);
}

/// Separate M01 direct and M02 indirect working-set counts plus M05/M06
/// weekly aggregates. Direct and indirect exposure are never blended.
class M3WeeklyStimulus {
  const M3WeeklyStimulus({
    required this.regionId,
    required this.isoWeek,
    required this.weekStart,
    required this.weekEnd,
    required this.partialWeekFlag,
    required this.breakOverlapFlag,
    required this.m01DirectWorkingSets,
    required this.m02IndirectWorkingSets,
    required this.m05DirectFrequency,
    required this.m05AnyFrequency,
    required this.m06DistinctDirectExercises,
    required this.m06DistinctIndirectExercises,
    required this.unmappedWorkingSetsUserWeek,
    required this.unmappedDistinctExercisesUserWeek,
  });

  final String regionId;
  final String isoWeek;
  final LocalDate weekStart;
  final LocalDate weekEnd;
  final bool partialWeekFlag;
  final bool breakOverlapFlag;
  final int m01DirectWorkingSets;
  final int m02IndirectWorkingSets;
  final int m05DirectFrequency;
  final int m05AnyFrequency;
  final int m06DistinctDirectExercises;
  final int m06DistinctIndirectExercises;
  final int unmappedWorkingSetsUserWeek;
  final int unmappedDistinctExercisesUserWeek;

  Map<String, Object?> toJson() => <String, Object?>{
        'region_id': regionId,
        'iso_week': isoWeek,
        'week_start': weekStart.toString(),
        'week_end': weekEnd.toString(),
        'partial_week_flag': partialWeekFlag,
        'break_overlap_flag': breakOverlapFlag,
        'm01_direct_working_sets': m01DirectWorkingSets,
        'm02_indirect_working_sets': m02IndirectWorkingSets,
        'm05_direct_frequency': m05DirectFrequency,
        'm05_any_frequency': m05AnyFrequency,
        'm06_distinct_direct_exercises': m06DistinctDirectExercises,
        'm06_distinct_indirect_exercises': m06DistinctIndirectExercises,
        'unmapped_working_sets_user_week': unmappedWorkingSetsUserWeek,
        'unmapped_distinct_exercises_user_week':
            unmappedDistinctExercisesUserWeek,
      };
}

class M3HistorySummary {
  const M3HistorySummary({
    required this.regionId,
    required this.asOfDate,
    required this.calendarSpanWeeks,
    required this.loggedSessionWeeks,
    required this.confirmedQualifyingWeeks,
    required this.m07Recent4wDirect,
    required this.m07Prev4wDirect,
    required this.m07Delta4w,
    required this.m07PctChange4w,
    required this.m07Eligible,
    required this.m07Reason,
    required this.m08TargetDirectSetsPerWeek,
    required this.m08ConsistencyRate,
    required this.m08Eligible,
    required this.m08Reason,
    required this.m13UnloggedGapDays,
    required this.m13ActiveInjuryFlag,
    required this.m13BreakWeeks8w,
    required this.m13ReturnRampRatio,
    required this.m14SetClassificationCoverage,
    required this.m14WorkingMappingCoverageGlobal,
    required this.m14RegionMappedWorkingSets,
    required this.m14GlobalUnmappedWorkingSets,
    required this.m14RegionWorstCaseMappingCoverage,
    required this.m14RegionCoverageStatus,
    required this.m14ClassificationGatePassed,
    required this.m14MappingGatePassed,
    required this.m14Eligible1Session,
    required this.m14Eligible2wConsistency,
    required this.m14Eligible4wAttention,
    required this.m14Eligible8wVolumeDelta,
    required this.m15LatestRating,
    required this.m15RatingStatus,
    required this.m15RatingAgeDays,
    required this.noBodyMapShape,
  });

  final String regionId;
  final LocalDate asOfDate;
  final int calendarSpanWeeks;
  final int loggedSessionWeeks;
  final int confirmedQualifyingWeeks;
  final int m07Recent4wDirect;
  final int m07Prev4wDirect;
  final int? m07Delta4w;
  final double? m07PctChange4w;
  final bool m07Eligible;
  final String m07Reason;
  final double? m08TargetDirectSetsPerWeek;
  final double? m08ConsistencyRate;
  final bool m08Eligible;
  final String m08Reason;
  final int? m13UnloggedGapDays;
  final bool m13ActiveInjuryFlag;
  final int m13BreakWeeks8w;
  final double? m13ReturnRampRatio;
  final double? m14SetClassificationCoverage;
  final double? m14WorkingMappingCoverageGlobal;
  final int m14RegionMappedWorkingSets;
  final int m14GlobalUnmappedWorkingSets;
  final double? m14RegionWorstCaseMappingCoverage;
  final String m14RegionCoverageStatus;
  final bool m14ClassificationGatePassed;
  final bool m14MappingGatePassed;
  final bool m14Eligible1Session;
  final bool m14Eligible2wConsistency;
  final bool m14Eligible4wAttention;
  final bool m14Eligible8wVolumeDelta;
  final MuscleRatingCategory? m15LatestRating;
  final String m15RatingStatus;
  final int? m15RatingAgeDays;
  final bool noBodyMapShape;
}

class M3BalanceDescriptive {
  const M3BalanceDescriptive({
    required this.pairLabel,
    required this.regionA,
    required this.regionB,
    required this.regionA4wDirect,
    required this.regionB4wDirect,
    required this.m09BalanceRatio,
    required this.eligible,
    required this.reason,
  });

  final String pairLabel;
  final String regionA;
  final String regionB;
  final int regionA4wDirect;
  final int regionB4wDirect;
  final double? m09BalanceRatio;
  final bool eligible;
  final String reason;

  Map<String, Object?> toJson() => <String, Object?>{
        'pair_label': pairLabel,
        'region_a': regionA,
        'region_b': regionB,
        'region_a_4w_direct': regionA4wDirect,
        'region_b_4w_direct': regionB4wDirect,
        'm09_balance_ratio': m09BalanceRatio,
        'eligible': eligible,
        'reason': reason,
      };
}

class M3AnalyticsOutput {
  const M3AnalyticsOutput({
    required this.weeklyStimulus,
    required this.historySummaries,
    required this.balanceDescriptive,
    required this.interruptionEventsSupplied,
    required this.mappingSupplied,
    required this.globalClassificationCoverage,
    required this.globalMappingCoverage,
    required this.globalUnmappedWorkingSets,
    required this.unmappedExercises,
    required this.hasNoShapeExposure,
  });

  final List<M3WeeklyStimulus> weeklyStimulus;
  final List<M3HistorySummary> historySummaries;
  final List<M3BalanceDescriptive> balanceDescriptive;
  final bool interruptionEventsSupplied;
  final bool mappingSupplied;
  final double? globalClassificationCoverage;
  final double? globalMappingCoverage;
  final int globalUnmappedWorkingSets;
  final Set<String> unmappedExercises;
  final bool hasNoShapeExposure;
}

({String status, int? ageDays}) evaluateRatingStatus(
  DateTime? ratedAtUtc,
  LocalDate asOfDate, {
  int currentDays = 14,
  int agingDays = 28,
}) {
  if (ratedAtUtc == null) return (status: 'unknown', ageDays: null);
  final utc = ratedAtUtc.toUtc();
  final ratedDate = LocalDate(utc.year, utc.month, utc.day);
  final age = ratedDate.daysUntil(asOfDate);
  if (age <= currentDays) return (status: 'current', ageDays: age);
  if (age <= agingDays) return (status: 'aging', ageDays: age);
  return (status: 'stale', ageDays: age);
}

/// Evaluates whether [event] acts as a global break (`affectedRegionId == ''`).
/// Literal `'all'` is never accepted per the frozen contract.
bool isGlobalBreakRegionId(String affectedRegionId) => affectedRegionId.isEmpty;

/// Computes exact M01, M02, M05–M09, M13–M15 outputs matching
/// `engineer_model3_app.py` with strict causal cutoffs.
M3AnalyticsOutput computeModel3Analytics({
  required Iterable<SetInput> sets,
  required MuscleContextInput context,
  required AsOf asOf,
  M3Config config = const M3Config(),
}) {
  final mappingSupplied = context.links != null;
  final interruptionEventsSupplied = context.events != null;
  final mappings = indexExerciseMappings(context.links);

  // Causal filter strictly before aggregation.
  final causalSets = causalFilter<SetInput>(
    sets,
    asOf: asOf,
    dayResolutionPolicy: const ThroughAsOfDatePolicy(),
  );

  final workingSets = <SetInput>[];
  final mappedWorkingSets = <SetInput>[];
  final unmappedWorkingSets = <SetInput>[];
  final unmappedExercises = <String>{};
  final noShapeRegions = <String>{};

  for (final m in mappings.values) {
    noShapeRegions.addAll(m.noBodyMapShapeRegions);
  }

  for (final s in causalSets) {
    if (s.isWarmup) continue;
    workingSets.add(s);
    final mapped = mappings[s.exerciseId];
    if (mapped != null && mapped.regionRoles.isNotEmpty) {
      mappedWorkingSets.add(s);
    } else {
      unmappedWorkingSets.add(s);
      unmappedExercises.add(s.exerciseId);
    }
  }

  // Normalized SetInput guarantees every row has a concrete boolean `isWarmup`.
  final globalClsCov = causalSets.isEmpty ? null : 1.0;
  final globalMapCov = workingSets.isEmpty
      ? null
      : (mappedWorkingSets.length / workingSets.length);

  final loggedWeeks = <String>{};
  final weekBoundsMap = <String, ({LocalDate start, LocalDate end})>{};
  final weekUnmappedCnt = <String, int>{};
  final weekUnmappedExs = <String, Set<String>>{};

  final regWkDirect = <(String, String), int>{};
  final regWkIndirect = <(String, String), int>{};
  final regWkDirectDates = <(String, String), Set<LocalDate>>{};
  final regWkAnyDates = <(String, String), Set<LocalDate>>{};
  final regWkDirectExs = <(String, String), Set<String>>{};
  final regWkIndirectExs = <(String, String), Set<String>>{};
  final regMappedTotal = <String, int>{};
  final regLastDirectDate = <String, LocalDate>{};

  LocalDate? firstLogDate;
  for (final s in causalSets) {
    if (firstLogDate == null || s.sessionDate.isBefore(firstLogDate)) {
      firstLogDate = s.sessionDate;
    }
    final wb = isoWeekBounds(s.sessionDate);
    loggedWeeks.add(wb.isoWeek);
    weekBoundsMap[wb.isoWeek] = (start: wb.start, end: wb.end);

    if (s.isWarmup) continue;
    final mapped = mappings[s.exerciseId];
    if (mapped == null || mapped.regionRoles.isEmpty) {
      weekUnmappedCnt[wb.isoWeek] = (weekUnmappedCnt[wb.isoWeek] ?? 0) + 1;
      (weekUnmappedExs[wb.isoWeek] ??= <String>{}).add(s.exerciseId);
      continue;
    }
    for (final entry in mapped.regionRoles.entries) {
      final reg = entry.key;
      final role = entry.value;
      final key = (reg, wb.isoWeek);
      regMappedTotal[reg] = (regMappedTotal[reg] ?? 0) + 1;
      (regWkAnyDates[key] ??= <LocalDate>{}).add(s.sessionDate);
      if (role == 'direct') {
        regWkDirect[key] = (regWkDirect[key] ?? 0) + 1;
        (regWkDirectDates[key] ??= <LocalDate>{}).add(s.sessionDate);
        (regWkDirectExs[key] ??= <String>{}).add(s.exerciseId);
        final prev = regLastDirectDate[reg];
        if (prev == null || s.sessionDate.isAfter(prev)) {
          regLastDirectDate[reg] = s.sessionDate;
        }
      } else {
        regWkIndirect[key] = (regWkIndirect[key] ?? 0) + 1;
        (regWkIndirectExs[key] ??= <String>{}).add(s.exerciseId);
      }
    }
  }

  // Filter causal ratings and targets.
  final ratingsByRegion = <String, List<MuscleRatingInput>>{};
  for (final r in context.ratings ?? const <MuscleRatingInput>[]) {
    final t = r.ratedAtUtc?.toUtc();
    if (t != null && t.isAfter(asOf.instantUtc)) continue;
    (ratingsByRegion[r.regionId] ??= <MuscleRatingInput>[]).add(r);
  }
  for (final list in ratingsByRegion.values) {
    list.sort((a, b) {
      final ta = a.ratedAtUtc?.toUtc();
      final tb = b.ratedAtUtc?.toUtc();
      if (ta == null && tb == null) return 0;
      if (ta == null) return -1;
      if (tb == null) return 1;
      return ta.compareTo(tb);
    });
  }

  final targetsByRegion = <String, double>{};
  for (final t in context.targets ?? const <MuscleTargetInput>[]) {
    final v = t.targetDirectSetsPerWeek;
    if (v != null && v.isFinite && v > 0) {
      targetsByRegion[t.regionId] = v;
    }
  }

  final events = (context.events ?? const <InterruptionEvent>[])
      .where((e) => !e.startDate.isAfter(asOf.localDate))
      .toList(growable: false);

  bool isBreakWeek(LocalDate ws, LocalDate we, String reg) {
    for (final ev in events) {
      final isBreak = ev.eventType == 'break' ||
          ev.eventType == 'planned_break' ||
          ev.eventType == 'deload';
      if (!isBreak) continue;
      // Global break ONLY when affectedRegionId == '' (never literal 'all').
      final applies = isGlobalBreakRegionId(ev.affectedRegionId) ||
          ev.affectedRegionId == reg;
      if (!applies) continue;
      final evEnd = ev.endDate ?? asOf.localDate;
      if (!ev.startDate.isAfter(we) && !evEnd.isBefore(ws)) return true;
    }
    return false;
  }

  bool hasActiveInjury(String reg) {
    for (final ev in events) {
      if (ev.eventType != 'injury') continue;
      final applies = isGlobalBreakRegionId(ev.affectedRegionId) ||
          ev.affectedRegionId == reg;
      if (!applies) continue;
      final evEnd = ev.endDate;
      if (!ev.startDate.isAfter(asOf.localDate) &&
          (evEnd == null || !evEnd.isBefore(asOf.localDate))) {
        return true;
      }
    }
    return false;
  }

  // Trailing 8 ISO weeks ending at asOf week.
  final asOfWb = isoWeekBounds(asOf.localDate);
  final trailing8 = <({String isoWeek, LocalDate start, LocalDate end})>[
    for (var offset = 7; offset >= 0; offset--)
      isoWeekBounds(asOfWb.start.addDays(-7 * offset)),
  ];

  final regionSet = <String>{
    ...regMappedTotal.keys,
    ...ratingsByRegion.keys,
    ...targetsByRegion.keys,
  };
  for (final (_, r1, r2) in config.balancePairs) {
    if ((regMappedTotal[r1] ?? 0) > 0 || (regMappedTotal[r2] ?? 0) > 0) {
      regionSet.add(r1);
      regionSet.add(r2);
    }
  }
  final allRegions = regionSet.toList()..sort();
  final allWeeks = weekBoundsMap.keys.toList()..sort();
  final calSpanWeeks =
      firstLogDate == null ? 0 : (firstLogDate.daysUntil(asOf.localDate) ~/ 7) + 1;

  final weeklyOut = <M3WeeklyStimulus>[];
  final historyOut = <M3HistorySummary>[];
  final recent4ByReg = <String, int>{};
  final qualWeeksByReg = <String, int>{};

  for (final reg in allRegions) {
    for (final wk in allWeeks) {
      final bounds = weekBoundsMap[wk]!;
      final partialWk =
          (firstLogDate != null && firstLogDate.isAfter(bounds.start)) ||
              asOf.localDate.isBefore(bounds.end);
      final brk = isBreakWeek(bounds.start, bounds.end, reg);
      final dSets = regWkDirect[(reg, wk)] ?? 0;
      final iSets = regWkIndirect[(reg, wk)] ?? 0;
      final unmappedWk = weekUnmappedCnt[wk] ?? 0;
      if (dSets == 0 && iSets == 0 && unmappedWk == 0) continue;
      weeklyOut.add(
        M3WeeklyStimulus(
          regionId: reg,
          isoWeek: wk,
          weekStart: bounds.start,
          weekEnd: bounds.end,
          partialWeekFlag: partialWk,
          breakOverlapFlag: brk,
          m01DirectWorkingSets: dSets,
          m02IndirectWorkingSets: iSets,
          m05DirectFrequency: regWkDirectDates[(reg, wk)]?.length ?? 0,
          m05AnyFrequency: regWkAnyDates[(reg, wk)]?.length ?? 0,
          m06DistinctDirectExercises: regWkDirectExs[(reg, wk)]?.length ?? 0,
          m06DistinctIndirectExercises: regWkIndirectExs[(reg, wk)]?.length ?? 0,
          unmappedWorkingSetsUserWeek: unmappedWk,
          unmappedDistinctExercisesUserWeek: weekUnmappedExs[wk]?.length ?? 0,
        ),
      );
    }

    final qualWeeks8w = trailing8
        .where(
          (w) =>
              loggedWeeks.contains(w.isoWeek) &&
              !isBreakWeek(w.start, w.end, reg),
        )
        .toList(growable: false);
    final allQualWeeks = allWeeks
        .where(
          (wk) => !isBreakWeek(
            weekBoundsMap[wk]!.start,
            weekBoundsMap[wk]!.end,
            reg,
          ),
        )
        .toList(growable: false);

    final nQualTotal = allQualWeeks.length;
    qualWeeksByReg[reg] = nQualTotal;

    final recent4 = trailing8
        .skip(4)
        .fold<int>(0, (sum, w) => sum + (regWkDirect[(reg, w.isoWeek)] ?? 0));
    final prev4 = trailing8
        .take(4)
        .fold<int>(0, (sum, w) => sum + (regWkDirect[(reg, w.isoWeek)] ?? 0));
    recent4ByReg[reg] = recent4;

    final m07Elig = qualWeeks8w.length >= config.volumeDeltaMinWeeks;
    final m07Delta = m07Elig ? recent4 - prev4 : null;
    final m07Pct = (m07Elig && prev4 > 0) ? (m07Delta! / prev4) * 100.0 : null;
    final m07Reason = m07Elig ? '' : 'INSUFFICIENT_HISTORY_8W';

    final target = targetsByRegion[reg];
    bool m08Elig;
    double? m08Rate;
    String m08Reason;
    if (target == null) {
      m08Elig = false;
      m08Rate = null;
      m08Reason = 'MISSING_USER_TARGET';
    } else if (nQualTotal < config.consistencyMinWeeks) {
      m08Elig = false;
      m08Rate = null;
      m08Reason = 'INSUFFICIENT_HISTORY_2W';
    } else {
      final met = allQualWeeks
          .where((wk) => (regWkDirect[(reg, wk)] ?? 0) >= target)
          .length;
      m08Rate = met / allQualWeeks.length;
      m08Elig = true;
      m08Reason = '';
    }

    final lastDir = regLastDirectDate[reg];
    final gapDays = lastDir?.daysUntil(asOf.localDate);
    final activeInj = hasActiveInjury(reg);
    final brkWks8w = trailing8
        .where((w) => isBreakWeek(w.start, w.end, reg))
        .length;
    double? rampRatio;
    if (brkWks8w > 0) {
      final preVals = trailing8
          .where(
            (w) =>
                !isBreakWeek(w.start, w.end, reg) && w.isoWeek != asOfWb.isoWeek,
          )
          .map((w) => regWkDirect[(reg, w.isoWeek)] ?? 0)
          .toList(growable: false);
      if (preVals.isNotEmpty) {
        final preMean = preVals.fold<int>(0, (a, b) => a + b) / preVals.length;
        if (preMean > 0) {
          rampRatio = (regWkDirect[(reg, asOfWb.isoWeek)] ?? 0) / preMean;
        }
      }
    }

    // Exact M14 regional worst-case mapping coverage:
    // reg_mapped / (reg_mapped + glob_unmapped)
    final regMapped = regMappedTotal[reg] ?? 0;
    final globUnmapped = unmappedWorkingSets.length;
    final denomWorst = regMapped + globUnmapped;
    final worstCaseCov = denomWorst > 0 ? (regMapped / denomWorst) : null;
    final String regCovStatus;
    if (globUnmapped == 0 && regMapped > 0) {
      regCovStatus = 'EXACT_100_PCT';
    } else if (globUnmapped == 0 && regMapped == 0) {
      regCovStatus = 'NO_MAPPED_SETS_FOR_REGION';
    } else if (worstCaseCov != null &&
        worstCaseCov >= config.minMappingCoverage) {
      regCovStatus = 'BOUNDED_PASS';
    } else {
      regCovStatus = 'UNCERTAIN_UNMAPPED_EXERCISES';
    }

    final clsGate =
        globalClsCov != null && globalClsCov >= config.minClassificationCoverage;
    final mapGate = globalMapCov != null &&
        globalMapCov >= config.minMappingCoverage &&
        worstCaseCov != null &&
        worstCaseCov >= config.minMappingCoverage;

    final rHist = ratingsByRegion[reg] ?? const <MuscleRatingInput>[];
    final latestR = rHist.isEmpty ? null : rHist.last;
    final rCat = MuscleRatingCategory.fromLevel(latestR?.level);
    final rEval = evaluateRatingStatus(
      latestR?.ratedAtUtc,
      asOf.localDate,
      currentDays: config.ratingCurrentDays,
      agingDays: config.ratingAgingDays,
    );

    historyOut.add(
      M3HistorySummary(
        regionId: reg,
        asOfDate: asOf.localDate,
        calendarSpanWeeks: calSpanWeeks,
        loggedSessionWeeks: loggedWeeks.length,
        confirmedQualifyingWeeks: nQualTotal,
        m07Recent4wDirect: recent4,
        m07Prev4wDirect: prev4,
        m07Delta4w: m07Delta,
        m07PctChange4w: m07Pct,
        m07Eligible: m07Elig,
        m07Reason: m07Reason,
        m08TargetDirectSetsPerWeek: target,
        m08ConsistencyRate: m08Rate,
        m08Eligible: m08Elig,
        m08Reason: m08Reason,
        m13UnloggedGapDays: gapDays,
        m13ActiveInjuryFlag: activeInj,
        m13BreakWeeks8w: brkWks8w,
        m13ReturnRampRatio: rampRatio,
        m14SetClassificationCoverage: globalClsCov,
        m14WorkingMappingCoverageGlobal: globalMapCov,
        m14RegionMappedWorkingSets: regMapped,
        m14GlobalUnmappedWorkingSets: globUnmapped,
        m14RegionWorstCaseMappingCoverage: worstCaseCov,
        m14RegionCoverageStatus: regCovStatus,
        m14ClassificationGatePassed: clsGate,
        m14MappingGatePassed: mapGate,
        m14Eligible1Session: regMapped > 0 || globUnmapped > 0,
        m14Eligible2wConsistency: m08Elig && clsGate && mapGate,
        m14Eligible4wAttention:
            nQualTotal >= config.attentionMinWeeks && clsGate && mapGate,
        m14Eligible8wVolumeDelta: m07Elig && clsGate && mapGate,
        m15LatestRating: rCat,
        m15RatingStatus: rEval.status,
        m15RatingAgeDays: rEval.ageDays,
        noBodyMapShape: noShapeRegions.contains(reg),
      ),
    );
  }

  final balances = <M3BalanceDescriptive>[];
  for (final (label, regA, regB) in config.balancePairs) {
    final valA = recent4ByReg[regA] ?? 0;
    final valB = recent4ByReg[regB] ?? 0;
    final qa = qualWeeksByReg[regA] ?? 0;
    final qb = qualWeeksByReg[regB] ?? 0;
    final minQ = qa < qb ? qa : qb;
    final elig = minQ >= config.attentionMinWeeks && valB > 0;
    balances.add(
      M3BalanceDescriptive(
        pairLabel: label,
        regionA: regA,
        regionB: regB,
        regionA4wDirect: valA,
        regionB4wDirect: valB,
        m09BalanceRatio: elig ? valA / valB : null,
        eligible: elig,
        reason: elig
            ? ''
            : (minQ < config.attentionMinWeeks
                ? 'INSUFFICIENT_HISTORY'
                : 'ZERO_DENOMINATOR_REGION_B'),
      ),
    );
  }

  return M3AnalyticsOutput(
    weeklyStimulus: stableSorted<M3WeeklyStimulus>(weeklyOut, (a, b) {
      final byR = a.regionId.compareTo(b.regionId);
      return byR != 0 ? byR : a.isoWeek.compareTo(b.isoWeek);
    }),
    historySummaries: historyOut,
    balanceDescriptive: balances,
    interruptionEventsSupplied: interruptionEventsSupplied,
    mappingSupplied: mappingSupplied,
    globalClassificationCoverage: globalClsCov,
    globalMappingCoverage: globalMapCov,
    globalUnmappedWorkingSets: unmappedWorkingSets.length,
    unmappedExercises: unmappedExercises,
    hasNoShapeExposure: noShapeRegions.isNotEmpty,
  );
}
