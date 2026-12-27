import '../common/analytic_enums.dart';
import '../common/local_date.dart';
import '../common/normalized_inputs.dart';
import '../common/numeric.dart';
import 'm4_params.dart';

class BmiResult {
  const BmiResult({
    required this.bmi,
    required this.availabilityStatus,
    this.reasonCode,
  });

  final double? bmi;
  final AvailabilityStatus availabilityStatus;
  final String? reasonCode;
}

class WhtrResult {
  const WhtrResult({
    required this.whtr,
    required this.availabilityStatus,
    this.reasonCode,
  });

  final double? whtr;
  final AvailabilityStatus availabilityStatus;
  final String? reasonCode;
}

class WeightTrendResult {
  const WeightTrendResult({
    required this.slopeKgPerMonth,
    required this.availabilityStatus,
    required this.obsCount,
    required this.spanDays,
    this.reasonCode,
  });

  final double? slopeKgPerMonth;
  final AvailabilityStatus availabilityStatus;
  final int obsCount;
  final int spanDays;
  final String? reasonCode;
}

class RfmRecalResult {
  const RfmRecalResult({
    required this.availabilityStatus,
    this.bfPctEst,
    this.intervalLoPp,
    this.intervalHiPp,
    this.conformal90HalfWidthPp,
    this.fatMassKg,
    this.ffmKg,
    this.fmPlusFfmMinusWeightKg,
    this.reasonCode,
    this.disclosureIds = const <String>[],
  });

  final AvailabilityStatus availabilityStatus;
  final double? bfPctEst;
  final double? intervalLoPp;
  final double? intervalHiPp;
  final double? conformal90HalfWidthPp;
  final double? fatMassKg;
  final double? ffmKg;
  final double? fmPlusFfmMinusWeightKg;
  final String? reasonCode;
  final List<String> disclosureIds;
}

/// Standard RFM estimate disclosures matching IT-02 registry and fixtures.
const List<String> rfmEstimateDisclosures = <String>[
  'DIS_M4_ESTIMATED',
  'DIS_M4_RFM',
  'DIS_M4_RANGE',
  'DIS_M4_FFM',
  'DIS_M4_SCALE_VS_DXA',
];

/// Domain checks from `method_registry_v1.0.json`.
bool _validHeightCm(double? h) => h != null && h.isFinite && h >= 50.0 && h <= 260.0;
bool _validWaistCm(double? w) => w != null && w.isFinite && w >= 20.0 && w <= 250.0;
bool _validWeightKg(double? w) => w != null && w.isFinite && w > 0.0;

/// Deterministic BMI (`weight_kg / (height_m^2)`). Does not require sex.
BmiResult computeBmi({
  required double? weightKg,
  required double? heightCm,
}) {
  if (!_validHeightCm(heightCm)) {
    return const BmiResult(
      bmi: null,
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'MISSING_HEIGHT',
    );
  }
  if (!_validWeightKg(weightKg)) {
    return const BmiResult(
      bmi: null,
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'INVALID_WEIGHT',
    );
  }
  final heightM = heightCm! / 100.0;
  final bmi = safeDivide(weightKg, heightM * heightM);
  if (bmi == null) {
    return const BmiResult(
      bmi: null,
      availabilityStatus: AvailabilityStatus.unavailable,
      reasonCode: 'INVALID_WEIGHT',
    );
  }
  return BmiResult(bmi: bmi, availabilityStatus: AvailabilityStatus.available);
}

/// Deterministic WHtR (`waist_cm / height_cm`).
///
/// Missing profile sex MUST NEVER suppress WHtR.
WhtrResult computeWhtr({
  required double? waistCm,
  required double? heightCm,
}) {
  if (waistCm == null || !_validWaistCm(waistCm)) {
    return const WhtrResult(
      whtr: null,
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'MISSING_WAIST',
    );
  }
  if (heightCm == null || !_validHeightCm(heightCm)) {
    return const WhtrResult(
      whtr: null,
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'MISSING_HEIGHT',
    );
  }
  final whtr = safeDivide(waistCm, heightCm);
  if (whtr == null) {
    return const WhtrResult(
      whtr: null,
      availabilityStatus: AvailabilityStatus.unavailable,
      reasonCode: 'MISSING_HEIGHT',
    );
  }
  return WhtrResult(whtr: whtr, availabilityStatus: AvailabilityStatus.available);
}

/// Descriptive weight trend via shared [theilSen]. Never forecasts future weight.
WeightTrendResult computeWeightTrend({
  required List<LocalDate> dates,
  required List<double> weightsKg,
  int minObs = 4,
  int minSpanDays = 21,
}) {
  if (dates.length != weightsKg.length) {
    throw ArgumentError('dates and weightsKg must have the same length');
  }
  final valid = <({LocalDate date, double kg})>[];
  for (var i = 0; i < dates.length; i++) {
    final w = weightsKg[i];
    if (w.isFinite && w > 0) {
      valid.add((date: dates[i], kg: w));
    }
  }
  if (valid.length < minObs) {
    return WeightTrendResult(
      slopeKgPerMonth: null,
      availabilityStatus: AvailabilityStatus.insufficient,
      obsCount: valid.length,
      spanDays: 0,
      reasonCode: 'INSUFFICIENT_TREND_OBS',
    );
  }
  final ordered = stableSorted(valid, (a, b) => a.date.compareTo(b.date));
  final span = ordered.first.date.daysUntil(ordered.last.date);
  if (span < minSpanDays) {
    return WeightTrendResult(
      slopeKgPerMonth: null,
      availabilityStatus: AvailabilityStatus.insufficient,
      obsCount: ordered.length,
      spanDays: span,
      reasonCode: 'INSUFFICIENT_TREND_OBS',
    );
  }
  final x = <double>[
    for (final p in ordered) ordered.first.date.daysUntil(p.date).toDouble(),
  ];
  final y = <double>[for (final p in ordered) p.kg];
  final fit = theilSen(x, y);
  if (fit == null) {
    return WeightTrendResult(
      slopeKgPerMonth: null,
      availabilityStatus: AvailabilityStatus.insufficient,
      obsCount: ordered.length,
      spanDays: span,
      reasonCode: 'INSUFFICIENT_TREND_OBS',
    );
  }
  return WeightTrendResult(
    slopeKgPerMonth: fit.slope * 30.4375,
    availabilityStatus: AvailabilityStatus.available,
    obsCount: ordered.length,
    spanDays: span,
  );
}

/// Evaluates whether a height observation exceeds the 365-day staleness limit.
bool isHeightStale(double heightAgeDays, {double maxDays = 365.0}) =>
    heightAgeDays.isFinite && heightAgeDays > maxDays;

/// Recalibrated RFM body-fat estimate and deterministic FM/FFM derivation.
///
/// Uses [params] decoded from the verified frozen artifact. Never imputes sex,
/// never applies South Asian correction factors, and never equates FFM with
/// skeletal muscle mass.
RfmRecalResult computeRfmRecal({
  required RfmArtifactParams params,
  required double? heightCm,
  required double? waistCm,
  required SexCode? sex,
  required int? ageYears,
  double? weightKg,
}) {
  if (sex == null) {
    return const RfmRecalResult(
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'MISSING_SEX',
    );
  }
  if (!_validWaistCm(waistCm)) {
    return const RfmRecalResult(
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'MISSING_WAIST',
    );
  }
  if (!_validHeightCm(heightCm)) {
    return const RfmRecalResult(
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'MISSING_HEIGHT',
    );
  }
  if (ageYears == null || ageYears < 18 || ageYears > 59) {
    return const RfmRecalResult(
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'AGE_OUT_OF_RANGE_18_59',
    );
  }

  final sexBinary = sex == SexCode.female ? 1.0 : 0.0;
  final rfmRaw = 64.0 - 20.0 * (heightCm! / waistCm!) + 12.0 * sexBinary;
  final bfPct = params.intercept + params.slope * rfmRaw;

  if (!bfPct.isFinite || bfPct < 0.0 || bfPct > 80.0) {
    return const RfmRecalResult(
      availabilityStatus: AvailabilityStatus.abstained,
      reasonCode: 'IMPLAUSIBLE_BF_PCT',
    );
  }

  final hw = params.conformal90HalfWidthPp;
  double? fatMassKg;
  double? ffmKg;
  double? residual;
  if (_validWeightKg(weightKg)) {
    fatMassKg = weightKg! * bfPct / 100.0;
    ffmKg = weightKg - fatMassKg;
    residual = (fatMassKg + ffmKg) - weightKg;
  }

  return RfmRecalResult(
    availabilityStatus: AvailabilityStatus.available,
    bfPctEst: bfPct,
    intervalLoPp: bfPct - hw,
    intervalHiPp: bfPct + hw,
    conformal90HalfWidthPp: hw,
    fatMassKg: fatMassKg,
    ffmKg: ffmKg,
    fmPlusFfmMinusWeightKg: residual,
    disclosureIds: rfmEstimateDisclosures,
  );
}

/// Legacy Navy body-fat record contract: historical rows stay preserved and
/// separated; no new automatic Navy estimates are generated.
Map<String, Object?> legacyNavyContract() => const <String, Object?>{
      'preserve_historical_row': true,
      'pool_with_rfm_trend': false,
      'generate_new_auto_navy': false,
      'disclosure_id': 'DIS_M4_LEGACY_BF',
    };
