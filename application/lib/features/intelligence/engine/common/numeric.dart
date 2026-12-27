// Generic numeric primitives. No model-specific decisions live here.

/// True for a non-null, finite number (not NaN, not infinite).
bool isFiniteNumber(num? value) => value != null && value.isFinite;

/// Returns [value] as a double, or throws [ArgumentError] when it is NaN or infinite.
double requireFinite(num value, String name) {
  if (!value.isFinite) throw ArgumentError.value(value, name, 'must be a finite number');
  return value.toDouble();
}

/// Null stays null (missing); a non-null NaN/infinity throws. Zero is a real value and is kept.
double? requireFiniteOrNull(num? value, String name) => value == null ? null : requireFinite(value, name);

bool allFinite(Iterable<num> values) {
  for (final v in values) {
    if (!v.isFinite) return false;
  }
  return true;
}

/// Median; the mean of the two middle values for an even count. Null for an empty input.
/// Throws [ArgumentError] when any value is not finite (callers decide what to drop).
double? median(Iterable<num> values) {
  final sorted = <double>[];
  for (final v in values) {
    sorted.add(requireFinite(v, 'values'));
  }
  if (sorted.isEmpty) return null;
  sorted.sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2.0;
}

/// numerator / denominator, or null when either is missing or not finite, the denominator is 0,
/// or the result is not finite. Never returns NaN or infinity.
double? safeDivide(num? numerator, num? denominator) {
  if (numerator == null || denominator == null) return null;
  if (!numerator.isFinite || !denominator.isFinite || denominator == 0) return null;
  final result = numerator / denominator;
  return result.isFinite ? result : null;
}

/// Result of [theilSen].
class LineFit {
  const LineFit({required this.slope, required this.intercept, required this.pairCount});

  /// Median of the pairwise slopes, in y-units per x-unit.
  final double slope;

  /// Median of `y - slope * x`.
  final double intercept;

  /// Number of point pairs that contributed (pairs with equal x are skipped).
  final int pairCount;
}

/// Theil-Sen estimator: median of pairwise slopes. Only the mathematics; units (for example percent per
/// month), minimum sessions, minimum span and windows are model decisions made by the caller.
/// Returns null when fewer than one usable pair exists. Throws [ArgumentError] for unequal lengths or
/// non-finite values.
LineFit? theilSen(List<double> x, List<double> y) {
  if (x.length != y.length) throw ArgumentError('x and y must have the same length');
  if (!allFinite(x) || !allFinite(y)) throw ArgumentError('x and y must be finite');
  final slopes = <double>[];
  for (var i = 0; i < x.length; i++) {
    for (var j = i + 1; j < x.length; j++) {
      final dx = x[j] - x[i];
      if (dx == 0) continue;
      slopes.add((y[j] - y[i]) / dx);
    }
  }
  final slope = median(slopes);
  if (slope == null) return null;
  final intercepts = <double>[for (var i = 0; i < x.length; i++) y[i] - slope * x[i]];
  final intercept = median(intercepts)!;
  return LineFit(slope: slope, intercept: intercept, pairCount: slopes.length);
}

class _Indexed<T> {
  _Indexed(this.item, this.index);
  final T item;
  final int index;
}

/// A stable sort (equal elements keep their input order). `List.sort` makes no such guarantee.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final list = items.toList();
  final indexed = <_Indexed<T>>[for (var i = 0; i < list.length; i++) _Indexed<T>(list[i], i)];
  indexed.sort((a, b) {
    final c = compare(a.item, b.item);
    return c != 0 ? c : a.index.compareTo(b.index);
  });
  return [for (final e in indexed) e.item];
}
