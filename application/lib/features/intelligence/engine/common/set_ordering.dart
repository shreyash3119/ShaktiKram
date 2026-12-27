import 'numeric.dart';

/// What the canonical set ordering needs from a raw set row.
class SetOrderRow {
  const SetOrderRow({
    required this.setId,
    required this.sessionId,
    required this.sessionExerciseId,
    required this.isWarmup,
    this.setNumber,
    this.recordedAtUtc,
  });

  final String setId;
  final String sessionId;
  final String sessionExerciseId;
  final bool isWarmup;

  /// The application numbers warm-up and working sets separately (1..k and 1..m).
  final int? setNumber;
  final DateTime? recordedAtUtc;
}

int _nullsLast<T extends Comparable<Object>>(T? a, T? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

/// Canonical sequential `set_order` (1..k+m) per (sessionId, sessionExerciseId), matching the verified Phase D
/// adapter: warm-up sets first, then `setNumber`, then `recordedAtUtc`, then `setId`; missing values sort last.
/// Sets of different sessions or exercise-sessions are never merged. Returns `setId -> setOrder`.
/// Throws [ArgumentError] on a duplicate `setId`.
Map<String, int> sequentialSetOrders(Iterable<SetOrderRow> rows) {
  final groups = <String, List<SetOrderRow>>{};
  final seen = <String>{};
  for (final row in rows) {
    if (!seen.add(row.setId)) throw ArgumentError('Duplicate setId ${row.setId}');
    final key = '${row.sessionId}\u0000${row.sessionExerciseId}';
    (groups[key] ??= <SetOrderRow>[]).add(row);
  }
  final result = <String, int>{};
  for (final group in groups.values) {
    final ordered = stableSorted<SetOrderRow>(group, (a, b) {
      if (a.isWarmup != b.isWarmup) return a.isWarmup ? -1 : 1;
      final byNumber = _nullsLast<int>(a.setNumber, b.setNumber);
      if (byNumber != 0) return byNumber;
      final byTime = _nullsLast<DateTime>(a.recordedAtUtc?.toUtc(), b.recordedAtUtc?.toUtc());
      if (byTime != 0) return byTime;
      return a.setId.compareTo(b.setId);
    });
    for (var i = 0; i < ordered.length; i++) {
      result[ordered[i].setId] = i + 1;
    }
  }
  return result;
}
