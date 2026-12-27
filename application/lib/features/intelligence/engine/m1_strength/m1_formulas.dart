import 'dart:math' as math;

import '../common/analytic_enums.dart';
import '../common/local_date.dart';
import '../common/normalized_inputs.dart';
import '../common/numeric.dart';

/// Supported explicit e1RM formulas from the frozen IT-02 M1 contract.
///
/// Epley may be used as a presentation display default only; engine callers
/// always supply the formula explicitly.
enum E1rmFormula {
  epley('epley'),
  brzycki('brzycki'),
  lombardi('lombardi'),
  mayhew('mayhew');

  const E1rmFormula(this.wire);
  final String wire;

  static E1rmFormula? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// Deterministic F01 estimated 1RM outcome for a single working set.
class E1rmResult {
  const E1rmResult({
    required this.e1rmKg,
    required this.eligible,
    required this.lowConf,
    required this.flag,
    required this.availabilityStatus,
    this.reasonCode,
  });

  final double? e1rmKg;
  final bool eligible;
  final bool lowConf;
  final String flag;
  final AvailabilityStatus availabilityStatus;
  final String? reasonCode;
}

/// Computes F01 e1RM and eligibility for a single set using the explicit
/// [formula]. The provisional [maxRepsCap] (default 10) flags low confidence
/// (`REPS_EXCEED_PROVISIONAL_CAP`) rather than imposing a hard 12-rep cap.
///
/// Brzycki abstains for `reps >= 37` (`BRZYCKI_UNDEFINED_GE_37`).
E1rmResult computeE1rm({
  required double? weightKg,
  required int? reps,
  required E1rmFormula formula,
  int maxRepsCap = 10,
  ExerciseKind exerciseType = ExerciseKind.weighted,
  bool isWarmup = false,
}) {
  if (isWarmup) {
    return const E1rmResult(
      e1rmKg: null,
      eligible: false,
      lowConf: false,
      flag: '',
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'WARMUP_EXCLUDED',
    );
  }
  if (exerciseType == ExerciseKind.unknown) {
    return const E1rmResult(
      e1rmKg: null,
      eligible: false,
      lowConf: false,
      flag: '',
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'UNKNOWN_EXERCISE_TYPE',
    );
  }
  if (exerciseType != ExerciseKind.weighted &&
      exerciseType != ExerciseKind.weightedBodyweight) {
    return const E1rmResult(
      e1rmKg: null,
      eligible: false,
      lowConf: false,
      flag: '',
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'INVALID_WEIGHT_OR_REPS',
    );
  }
  if (weightKg == null ||
      !weightKg.isFinite ||
      weightKg <= 0 ||
      reps == null ||
      reps < 1) {
    return const E1rmResult(
      e1rmKg: null,
      eligible: false,
      lowConf: false,
      flag: '',
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'INVALID_WEIGHT_OR_REPS',
    );
  }
  if (formula == E1rmFormula.brzycki && reps >= 37) {
    return const E1rmResult(
      e1rmKg: null,
      eligible: false,
      lowConf: false,
      flag: '',
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'BRZYCKI_UNDEFINED_GE_37',
    );
  }

  final double value;
  if (reps == 1) {
    value = weightKg;
  } else {
    switch (formula) {
      case E1rmFormula.epley:
        value = weightKg * (1.0 + reps / 30.0);
      case E1rmFormula.brzycki:
        value = weightKg * (36.0 / (37.0 - reps));
      case E1rmFormula.lombardi:
        value = weightKg * math.pow(reps, 0.10).toDouble();
      case E1rmFormula.mayhew:
        value = (100.0 * weightKg) / (52.2 + 41.9 * math.exp(-0.055 * reps));
    }
  }

  if (!value.isFinite) {
    return const E1rmResult(
      e1rmKg: null,
      eligible: false,
      lowConf: false,
      flag: '',
      availabilityStatus: AvailabilityStatus.unavailable,
      reasonCode: 'INVALID_WEIGHT_OR_REPS',
    );
  }

  final lowConf = reps > maxRepsCap;
  return E1rmResult(
    e1rmKg: value,
    eligible: true,
    lowConf: lowConf,
    flag: lowConf ? 'REPS_EXCEED_PROVISIONAL_CAP' : '',
    availabilityStatus:
        lowConf ? AvailabilityStatus.limited : AvailabilityStatus.available,
  );
}

/// F04 relative strength (`strength_kg / body_mass_kg`).
class RelativeStrengthResult {
  const RelativeStrengthResult({
    required this.ratio,
    required this.availabilityStatus,
    this.reasonCode,
  });

  final double? ratio;
  final AvailabilityStatus availabilityStatus;
  final String? reasonCode;
}

RelativeStrengthResult computeRelativeStrength({
  required double? strengthKg,
  required double? bodyMassKg,
}) {
  if (bodyMassKg == null) {
    return const RelativeStrengthResult(
      ratio: null,
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'MISSING_BODY_MASS',
    );
  }
  if (!bodyMassKg.isFinite ||
      bodyMassKg <= 0 ||
      strengthKg == null ||
      !strengthKg.isFinite ||
      strengthKg <= 0) {
    return const RelativeStrengthResult(
      ratio: null,
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'INVALID_DENOMINATOR',
    );
  }
  final ratio = safeDivide(strengthKg, bodyMassKg);
  if (ratio == null) {
    return const RelativeStrengthResult(
      ratio: null,
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'INVALID_DENOMINATOR',
    );
  }
  return RelativeStrengthResult(
    ratio: ratio,
    availabilityStatus: AvailabilityStatus.available,
  );
}

/// F11 Theil-Sen strength trend outcome (percentage per month).
class TheilSenTrendResult {
  const TheilSenTrendResult({
    required this.slopePctPerMonth,
    required this.trendEligible,
    required this.availabilityStatus,
    required this.keptCount,
    required this.excludedDates,
    required this.spanDays,
    this.reasonCode,
  });

  final double? slopePctPerMonth;
  final bool trendEligible;
  final AvailabilityStatus availabilityStatus;
  final int keptCount;
  final List<LocalDate> excludedDates;
  final int spanDays;
  final String? reasonCode;
}

/// Average days per month (`365.25 / 12`) matching the frozen Python reference.
const double _daysPerMonth = 30.4375;

/// Computes F11 Theil-Sen slope in `% / month` using the shared [theilSen]
/// primitive. Never emits a plateau label or gym performance forecast.
TheilSenTrendResult computeTheilSenTrend({
  required List<LocalDate> dates,
  required List<double> values,
  LocalDate? asOfDate,
  int minSessions = 4,
  int minSpanDays = 21,
  int windowDays = 90,
}) {
  if (dates.length != values.length) {
    throw ArgumentError('dates and values must have the same length');
  }

  final keptDates = <LocalDate>[];
  final keptValues = <double>[];
  final excludedDates = <LocalDate>[];
  final cutoff = asOfDate?.addDays(-windowDays);

  for (var i = 0; i < dates.length; i++) {
    final d = dates[i];
    final v = values[i];
    if (!v.isFinite || v <= 0) {
      excludedDates.add(d);
      continue;
    }
    if (asOfDate != null &&
        (d.isAfter(asOfDate) || (cutoff != null && d.isBefore(cutoff)))) {
      excludedDates.add(d);
      continue;
    }
    keptDates.add(d);
    keptValues.add(v);
  }

  if (keptDates.length < minSessions) {
    return TheilSenTrendResult(
      slopePctPerMonth: null,
      trendEligible: false,
      availabilityStatus: AvailabilityStatus.insufficient,
      keptCount: keptDates.length,
      excludedDates: excludedDates,
      spanDays: 0,
      reasonCode: 'INSUFFICIENT_SESSIONS',
    );
  }

  final order = stableSorted<int>(
    List<int>.generate(keptDates.length, (i) => i),
    (a, b) => keptDates[a].compareTo(keptDates[b]),
  );
  final sortedDates = <LocalDate>[for (final i in order) keptDates[i]];
  final sortedValues = <double>[for (final i in order) keptValues[i]];

  final spanDays = sortedDates.first.daysUntil(sortedDates.last);
  if (spanDays < minSpanDays) {
    return TheilSenTrendResult(
      slopePctPerMonth: null,
      trendEligible: false,
      availabilityStatus: AvailabilityStatus.insufficient,
      keptCount: sortedDates.length,
      excludedDates: excludedDates,
      spanDays: spanDays,
      reasonCode: 'INSUFFICIENT_SPAN_DAYS',
    );
  }

  final x = <double>[
    for (final d in sortedDates) sortedDates.first.daysUntil(d).toDouble(),
  ];
  final fit = theilSen(x, sortedValues);
  final med = median(sortedValues);
  if (fit == null || med == null || med <= 0) {
    return TheilSenTrendResult(
      slopePctPerMonth: null,
      trendEligible: false,
      availabilityStatus: AvailabilityStatus.insufficient,
      keptCount: sortedDates.length,
      excludedDates: excludedDates,
      spanDays: spanDays,
      reasonCode: 'INSUFFICIENT_SPAN_DAYS',
    );
  }

  final pctPerMonth = (fit.slope / med) * _daysPerMonth * 100.0;
  if (!pctPerMonth.isFinite) {
    return TheilSenTrendResult(
      slopePctPerMonth: null,
      trendEligible: false,
      availabilityStatus: AvailabilityStatus.insufficient,
      keptCount: sortedDates.length,
      excludedDates: excludedDates,
      spanDays: spanDays,
      reasonCode: 'INSUFFICIENT_SPAN_DAYS',
    );
  }

  return TheilSenTrendResult(
    slopePctPerMonth: pctPerMonth,
    trendEligible: true,
    availabilityStatus: AvailabilityStatus.available,
    keptCount: sortedDates.length,
    excludedDates: excludedDates,
    spanDays: spanDays,
  );
}
