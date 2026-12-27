// Evidence primitives (RULES 3, 5): qualifying sets, dates, windows, dated bodyweight, Epley e1RM.
// Pure Dart, deterministic: the same input always gives the same pool, whatever the input order.
import 'assessment_models.dart';
import 'kb_models.dart';

// ---- dates (ISO local_date strings) -------------------------------------------------------------

DateTime _utc(String iso) {
  final p = iso.split('-');
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String shiftDate(String iso, int days) {
  final d = _utc(iso).add(Duration(days: days));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

/// Whole days from [b] to [a] (a - b).
int daysBetween(String a, String b) => _utc(a).difference(_utc(b)).inDays;

// ---- exercise type names ------------------------------------------------------------------------

String exerciseTypeName(ExerciseType t) {
  switch (t) {
    case ExerciseType.weighted:
      return 'weighted';
    case ExerciseType.bodyweight:
      return 'bodyweight';
    case ExerciseType.weightedBodyweight:
      return 'weighted_bodyweight';
    case ExerciseType.assisted:
      return 'assisted';
    case ExerciseType.duration:
      return 'duration';
  }
}

// ---- e1RM ---------------------------------------------------------------------------------------

/// Epley, the same rule as the app (`e1rm()` in training_metrics.dart) and the server (`pfs_e1rm`):
/// weight x (1 + reps / 30), rounded to 2 decimals. A2 2.1 constraints: a completed working set,
/// weight > 0, integer reps 1..12 (reps above 12 give NO estimate, never a capped value),
/// one rep gives the weight itself. Returns null when there is no estimate.
double? epleyE1rm(num? weightKg, num? reps) {
  if (weightKg == null || reps == null) return null;
  final w = weightKg.toDouble();
  final r = reps.toDouble();
  if (!w.isFinite || w <= 0 || r != r.truncateToDouble() || r < 1 || r > 12) return null;
  final v = r == 1 ? w : w * (1 + r / 30.0);
  return (v * 100).round() / 100;
}

// ---- qualifying sets ----------------------------------------------------------------------------

/// A set that passed RULES 3.1 for its exercise type. Values are already validated.
class QSet {
  QSet({
    required this.setId,
    required this.sessionId,
    required this.date,
    required this.exerciseKey,
    this.reps,
    this.durationS,
    this.weightKg,
    this.beforeReset = false,
  });
  final String setId;
  final String sessionId;
  final String date;
  final String exerciseKey;
  final int? reps;
  final int? durationS;
  final double? weightKg; // as logged; its meaning depends on the exercise type
  final bool beforeReset; // excluded from CURRENT evaluation only (owner reset override)

  EvidenceRef get ref => EvidenceRef(sessionId, setId);
}

int compareSetOrder(QSet a, QSet b) {
  final c = a.date.compareTo(b.date);
  return c != 0 ? c : a.setId.compareTo(b.setId);
}

bool _isInt(num n) => n.toDouble().isFinite && n == n.truncate();

class EvidencePool {
  EvidencePool._(this._byKey, this.ignored, this.resetOn, this.asOf);

  final Map<String, List<QSet>> _byKey;
  final List<IgnoredSet> ignored;
  final String? resetOn;
  final String asOf;

  /// [relevantKeys] limits the pool to exercise keys a skill reads; [types] is the KB type per key.
  factory EvidencePool.build({
    required AssessInput input,
    required Set<String> relevantKeys,
    required Map<String, ExerciseType> types,
  }) {
    String? resetOn;
    for (final o in input.overrides) {
      if (o.kind == 'reset' && o.on.compareTo(input.asOf) <= 0 && (resetOn == null || o.on.compareTo(resetOn) > 0)) resetOn = o.on;
    }
    final byKey = <String, List<QSet>>{};
    final ignored = <IgnoredSet>[];
    final seenSets = <String>{};
    for (final h in input.history) {
      if (!relevantKeys.contains(h.exerciseKey)) continue;
      final kbType = types[h.exerciseKey];
      if (kbType == null) continue; // unknown key: ignored silently (RULES 2)
      final mismatch = h.type != exerciseTypeName(kbType);
      for (final s in h.sessions) {
        for (final set in s.sets) {
          if (!seenSets.add('${h.exerciseKey}|${set.setId}')) continue; // never count one set twice
          if (mismatch) {
            ignored.add(IgnoredSet(set.setId, 'TYPE_MISMATCH'));
            continue;
          }
          if (s.localDate.compareTo(input.asOf) > 0) {
            ignored.add(IgnoredSet(set.setId, 'FUTURE_DATED'));
            continue;
          }
          if (set.setType != 'working') {
            ignored.add(IgnoredSet(set.setId, 'NOT_WORKING'));
            continue;
          }
          if (!set.completed) {
            ignored.add(IgnoredSet(set.setId, 'NOT_COMPLETED'));
            continue;
          }
          int? reps;
          int? dur;
          if (kbType == ExerciseType.duration) {
            final d = set.durationS;
            if (d == null || !_isInt(d) || d < 1 || d > 86400) {
              ignored.add(IgnoredSet(set.setId, 'INVALID_VALUE'));
              continue;
            }
            dur = d.toInt();
          } else {
            final r = set.reps;
            if (r == null || !_isInt(r) || r < 1) {
              ignored.add(IgnoredSet(set.setId, 'INVALID_VALUE'));
              continue;
            }
            reps = r.toInt();
          }
          final w = set.weightKg;
          final before = resetOn != null && s.localDate.compareTo(resetOn) <= 0;
          if (before) ignored.add(IgnoredSet(set.setId, 'BEFORE_RESET'));
          byKey.putIfAbsent(h.exerciseKey, () => []).add(QSet(
                setId: set.setId,
                sessionId: s.sessionId,
                date: s.localDate,
                exerciseKey: h.exerciseKey,
                reps: reps,
                durationS: dur,
                // weight on a duration set is never read (A2 2.2)
                weightKg: kbType == ExerciseType.duration || w == null || !w.toDouble().isFinite ? null : w.toDouble(),
                beforeReset: before,
              ));
        }
      }
    }
    for (final l in byKey.values) {
      l.sort(compareSetOrder);
    }
    return EvidencePool._(byKey, ignored, resetOn, input.asOf);
  }

  /// Qualifying sets of one exercise key, ordered by (date, set_id).
  /// [historical] = all time and no reset; otherwise the CURRENT view (window and reset applied).
  List<QSet> sets(String key, {int? withinDays, required bool historical}) {
    final all = _byKey[key] ?? const <QSet>[];
    if (historical) return all;
    final from = withinDays == null ? null : shiftDate(asOf, -withinDays);
    return [
      for (final s in all)
        if (!s.beforeReset && (from == null || s.date.compareTo(from) >= 0)) s,
    ];
  }

  bool hasCurrent(String key, int? withinDays) => sets(key, withinDays: withinDays, historical: false).isNotEmpty;
  bool hasHistorical(String key) => sets(key, historical: true).isNotEmpty;
}

// ---- bodyweight ---------------------------------------------------------------------------------

/// Dated bodyweight lookup (RULES 5): the latest VALID entry (finite kg > 0) on or before the set's date.
/// Duplicate dates: the later input entry wins. The undated [fallbackKg] is an implicit entry dated
/// [asOf] and is used only when the series is empty; it is never applied to an earlier set.
class BodyweightLookup {
  BodyweightLookup(List<BodyweightEntry> series, num? fallbackKg, String asOf) {
    final byDate = <String, double>{};
    for (final e in series) {
      final kg = e.kg?.toDouble();
      if (kg != null && kg.isFinite && kg > 0) byDate[e.localDate] = kg;
    }
    if (series.isEmpty && fallbackKg != null) {
      final kg = fallbackKg.toDouble();
      if (kg.isFinite && kg > 0) byDate[asOf] = kg;
    }
    _dates = byDate.keys.toList()..sort();
    _kg = byDate;
  }
  late final List<String> _dates;
  late final Map<String, double> _kg;

  double? on(String date) {
    String? best;
    for (final d in _dates) {
      if (d.compareTo(date) <= 0) {
        best = d;
      } else {
        break;
      }
    }
    return best == null ? null : _kg[best];
  }
}
