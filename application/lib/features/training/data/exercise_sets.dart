import 'exercise_type.dart';
import 'training_models.dart';

/// The rules for a logged set that depend on the exercise type. Plain functions, so every screen and calculation reads
/// the same rule. The same rules are the contract with the server side (see docs/P4_EXERCISE_TYPES.md).

/// Whether [s] is a completed set that carries the measure of its exercise type.
bool setCounts(LoggedSet s, ExerciseType t) {
  if (!s.completed) return false;
  switch (t) {
    case ExerciseType.weighted:
      return (s.weightKg ?? 0) > 0 && (s.reps ?? 0) > 0;
    case ExerciseType.bodyweight:
    case ExerciseType.weightedBodyweight:
    case ExerciseType.assisted:
      return (s.reps ?? 0) > 0;
    case ExerciseType.duration:
      return (s.durationSeconds ?? 0) > 0;
  }
}

/// Weight lifted in a set, in kg x reps. Only a real load counts: weighted sets, and the weight added to the body.
/// Bodyweight reps, assistance and time are other measures and never become kg.
double loadVolume(LoggedSet s, ExerciseType t) {
  if (t != ExerciseType.weighted && t != ExerciseType.weightedBodyweight) return 0;
  return (s.weightKg ?? 0) * (s.reps ?? 0);
}

/// A number that is higher for a better set of the same exercise, used for personal records. Weighted sets (and bodyweight
/// sets with weight added) are scored by estimated 1RM of the load, so 6 pull-ups are never compared with 12 in kg;
/// bodyweight by reps; assisted by less assistance first, then more reps; duration by time. Null when the set carries no
/// measure.
double? setScore(LoggedSet s, ExerciseType t) {
  if (!setCounts(s, t)) return null;
  switch (t) {
    case ExerciseType.weighted:
      return s.weightKg! * (1 + s.reps! / 30);
    case ExerciseType.weightedBodyweight:
      final w = s.weightKg ?? 0;
      // With weight added it is the e1RM of that weight (added load only); without, it is reps (a body-only set).
      return w > 0 ? w * (1 + s.reps! / 30) : s.reps!.toDouble() * 1e-3;
    case ExerciseType.bodyweight:
      return s.reps!.toDouble();
    case ExerciseType.assisted:
      final assist = (s.weightKg ?? 0).clamp(0, 999).toDouble();
      return (1000 - assist) * 1000 + s.reps!;
    case ExerciseType.duration:
      return s.durationSeconds!.toDouble();
  }
}

String _kg(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// One set as text, for lists: `60 kg × 8`, `12 reps`, `+10 kg × 6`, `assist 20 kg × 8`, `1:30`.
String setText(LoggedSet s, ExerciseType t) {
  switch (t) {
    case ExerciseType.weighted:
      return '${s.weightKg == null ? '–' : _kg(s.weightKg!)} kg × ${s.reps ?? '–'}';
    case ExerciseType.bodyweight:
      return '${s.reps ?? '–'} reps';
    case ExerciseType.weightedBodyweight:
      final w = s.weightKg;
      return w == null || w == 0 ? 'BW × ${s.reps ?? '–'}' : '+${_kg(w)} kg × ${s.reps ?? '–'}';
    case ExerciseType.assisted:
      final a = s.weightKg;
      return a == null ? '${s.reps ?? '–'} reps' : 'assist ${_kg(a)} kg × ${s.reps ?? '–'}';
    case ExerciseType.duration:
      return s.durationSeconds == null ? '–' : durationText(s.durationSeconds!);
  }
}

/// The short form used in a row of sets: `60×8`, `12`, `+10×6`, `-20×8`, `1:30`.
String setShort(LoggedSet s, ExerciseType t) {
  switch (t) {
    case ExerciseType.weighted:
      return '${s.weightKg == null ? '–' : _kg(s.weightKg!)}×${s.reps ?? '–'}';
    case ExerciseType.bodyweight:
      return '${s.reps ?? '–'}';
    case ExerciseType.weightedBodyweight:
      final w = s.weightKg;
      return w == null || w == 0 ? '${s.reps ?? '–'}' : '+${_kg(w)}×${s.reps ?? '–'}';
    case ExerciseType.assisted:
      final a = s.weightKg;
      return a == null ? '${s.reps ?? '–'}' : '-${_kg(a)}×${s.reps ?? '–'}';
    case ExerciseType.duration:
      return s.durationSeconds == null ? '–' : durationText(s.durationSeconds!);
  }
}

/// What is wrong with a set about to be saved for an exercise of type [t], in words for the person, or null when it is
/// fine. Missing (the field left empty) and zero are different: a weighted set needs a weight; a bodyweight set needs none
/// and sends none; added weight and assistance are optional and an empty field means "not recorded".
String? setProblem(ExerciseType t, {double? weightKg, int? reps, int? durationSeconds}) {
  switch (t) {
    case ExerciseType.weighted:
      if (weightKg == null) return 'Enter the weight.';
      if (reps == null || reps <= 0) return 'Enter the reps.';
    case ExerciseType.bodyweight:
    case ExerciseType.weightedBodyweight:
    case ExerciseType.assisted:
      if (reps == null || reps <= 0) return 'Enter the reps.';
    case ExerciseType.duration:
      if (durationSeconds == null || durationSeconds <= 0) return 'Enter the time, like 45 or 1:30.';
  }
  return null;
}
