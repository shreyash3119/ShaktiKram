/// How an exercise is logged and what counts as progress in it.
///
/// The wire names are the server's `exercise_type` values (a column with default `weighted`, so every exercise that
/// existed before this is `weighted`). What `sets.weight_kg` means depends on the type:
///
/// | type | weight_kg | reps | duration_s |
/// |---|---|---|---|
/// | weighted | the load | required | none |
/// | bodyweight | none (not applicable) | required | none |
/// | weighted_bodyweight | the load added to the body; none or 0 means none | required | none |
/// | assisted | the assistance (counterweight or band), lower is better | required | none |
/// | duration | none | optional | required, seconds |
///
/// "None" (the field is left out) is never the same as 0: 0 means it was recorded as zero.
enum ExerciseType {
  weighted('weighted', 'Weighted', 'A load you lift: weight and reps.'),
  bodyweight('bodyweight', 'Bodyweight', 'Your own body: reps only.'),
  weightedBodyweight(
    'weighted_bodyweight',
    'Weighted bodyweight',
    'Your body plus added weight: added kg (optional) and reps.',
  ),
  assisted(
    'assisted',
    'Assisted',
    'A machine or band takes some load off: assistance (kg) and reps.',
  ),
  duration('duration', 'Duration', 'Held or timed: how long.');

  const ExerciseType(this.wire, this.label, this.help);

  final String wire;
  final String label;
  final String help;

  /// Unknown or missing values are `weighted`, which is how every older exercise behaves.
  static ExerciseType fromWire(String? v) {
    for (final t in values) {
      if (t.wire == v) return t;
    }
    return ExerciseType.weighted;
  }

  /// Takes a weight field (the load, the added weight or the assistance).
  bool get usesLoad =>
      this == weighted || this == weightedBodyweight || this == assisted;

  /// The weight must be given (a weighted set without a weight is incomplete).
  bool get loadRequired => this == weighted;

  bool get usesReps => this != duration;
  bool get usesDuration => this == duration;

  /// An estimated one-rep max means something (a real load is lifted).
  bool get hasE1rm => this == weighted || this == weightedBodyweight;

  /// The hint in the weight field.
  String get loadHint {
    switch (this) {
      case ExerciseType.weightedBodyweight:
        return '+ kg';
      case ExerciseType.assisted:
        return 'assist kg';
      default:
        return 'kg';
    }
  }
}

/// `1:30`, or `1:02:03` from an hour up. Negative counts as 0.
String durationText(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  String two(int n) => n.toString().padLeft(2, '0');
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// Reads a duration typed as seconds (`90`), minutes and seconds (`1:30`) or hours, minutes and seconds (`1:02:03`).
/// Returns null for anything else, and for 0 (a held exercise of no time is not a set).
int? parseDuration(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final parts = t.split(':');
  if (parts.length > 3) return null;
  final nums = <int>[];
  for (final p in parts) {
    final n = int.tryParse(p.trim());
    if (n == null || n < 0) return null;
    nums.add(n);
  }
  if (nums.length > 1 && nums.skip(1).any((n) => n > 59)) return null;
  var total = 0;
  for (final n in nums) {
    total = total * 60 + n;
  }
  return total > 0 && total <= 86400 ? total : null;
}
