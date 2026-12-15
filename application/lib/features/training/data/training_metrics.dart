import 'exercise_sets.dart';
import 'exercise_type.dart';
import 'training_models.dart';

/// Estimated one-rep max (Epley): weight x (1 + reps / 30). The same formula the Progress charts use.
double e1rm(double weightKg, int reps) => weightKg * (1 + reps / 30);

/// One exercise as it was done in one finished workout: its completed working sets, in set order.
class ExerciseLog {
  const ExerciseLog({
    required this.sessionId,
    required this.startedAt,
    required this.localDate,
    required this.exerciseId,
    required this.sets,
    this.type = ExerciseType.weighted,
    this.inferred = false,
  });

  /// True when [type] was worked out from the sets (see [inferBodyweight]) rather than chosen for the exercise.
  final bool inferred;

  /// How the exercise is logged; it decides what counts as a set and what a record is. Older exercises are weighted.
  final ExerciseType type;
  final String sessionId;
  final DateTime startedAt;
  final String localDate;
  final String exerciseId;
  final List<LoggedSet> sets;

  ExerciseLog withType(ExerciseType t, {bool inferred = false}) => ExerciseLog(
    sessionId: sessionId,
    startedAt: startedAt,
    localDate: localDate,
    exerciseId: exerciseId,
    sets: sets,
    type: t,
    inferred: inferred,
  );
}

/// Exercises that were saved as weighted but have only ever been logged without a weight (nothing, or 0 kg) are read as
/// bodyweight exercises: their sets would otherwise count for nothing. This changes no stored data and no stored type; it
/// is dropped by itself the first time a weight above 0 is logged, and the owner can make it permanent by choosing the
/// type. Needs at least one completed set with reps. Exercises that already have another type are never touched.
List<ExerciseLog> inferBodyweight(List<ExerciseLog> logs) {
  final unloaded = <String, bool>{};
  for (final l in logs) {
    if (l.type != ExerciseType.weighted) continue;
    for (final s in l.sets) {
      if (!s.completed || (s.reps ?? 0) < 1) continue;
      final none = (s.weightKg ?? 0) == 0;
      unloaded[l.exerciseId] = (unloaded[l.exerciseId] ?? true) && none;
    }
  }
  if (!unloaded.values.any((v) => v)) return logs;
  return [
    for (final l in logs)
      l.type == ExerciseType.weighted && (unloaded[l.exerciseId] ?? false) ? l.withType(ExerciseType.bodyweight, inferred: true) : l,
  ];
}

/// The best completed working set of an exercise by its own measure: the highest estimated 1RM (then the heavier weight)
/// for weighted exercises, the most reps for bodyweight, the least assistance for assisted, the longest time for duration.
class BestSet {
  const BestSet(this.weightKg, this.reps, this.setId, {this.type = ExerciseType.weighted, this.set});
  final double weightKg;
  final int reps;
  final String setId;
  final ExerciseType type;
  final LoggedSet? set;

  /// For example `100 kg × 5`, `12 reps`, `1:30`.
  String get text => set == null ? '${weightKg == weightKg.roundToDouble() ? weightKg.toStringAsFixed(0) : weightKg} kg × $reps' : setText(set!, type);
}

bool _counts(LoggedSet s, ExerciseType t) => s.isWorking && setCounts(s, t);

/// The best set of each exercise over everything in [logs].
Map<String, BestSet> bestSets(Iterable<ExerciseLog> logs) {
  final out = <String, BestSet>{};
  final scores = <String, double>{};
  for (final log in logs) {
    for (final s in log.sets.where((s) => _counts(s, log.type))) {
      final v = setScore(s, log.type)!;
      final id = log.exerciseId;
      final best = out[id];
      final better = best == null || v > scores[id]! + 1e-9 || ((v - scores[id]!).abs() <= 1e-9 && (s.weightKg ?? 0) > best.weightKg);
      if (better) {
        scores[id] = v;
        out[id] = BestSet(s.weightKg ?? 0, s.reps ?? 0, s.id, type: log.type, set: s);
      }
    }
  }
  return out;
}

/// Personal records: for every exercise, a working set whose measure (estimated 1RM, reps, least assistance or time, by exercise type) beats every working set done before it,
/// oldest first, so the first time an exercise is ever logged is not a record. Only the best such set of an exercise in
/// one workout is marked, so a workout shows one record per exercise at most.
/// Returns the ids of the record sets, by workout.
Map<String, Set<String>> personalRecordSets(Iterable<ExerciseLog> logs) {
  final ordered = logs.toList()
    ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  final running = <String, double>{};
  final out = <String, Set<String>>{};
  for (final log in ordered) {
    final before = running[log.exerciseId];
    LoggedSet? top;
    var topValue = 0.0;
    for (final s in log.sets.where((s) => _counts(s, log.type))) {
      final v = setScore(s, log.type)!;
      if (v > topValue + 1e-9) {
        top = s;
        topValue = v;
      }
    }
    if (top == null) continue;
    if (before != null && topValue > before + 1e-9) {
      out.putIfAbsent(log.sessionId, () => <String>{}).add(top.id);
    }
    if (before == null || topValue > before) running[log.exerciseId] = topValue;
  }
  return out;
}

/// Completed working sets of a workout (warm-ups and unfinished sets left out).
int workingSetCount(Iterable<LoggedSet> sets) =>
    sets.where((s) => s.isWorking && s.completed).length;

/// Push / Pull / Legs / Core, the four groups the Splits balance bar uses, from a muscle group key of the reference
/// table (`chest`, `shoulders`, `back`, `arms`, `legs`, `core`). Arms are split by the muscle: triceps push, the rest
/// pull.
enum MovementGroup { push, pull, legs, core }

MovementGroup? movementGroupFor(String muscleGroupKey, String muscleKey) {
  switch (muscleGroupKey) {
    case 'chest':
    case 'shoulders':
      return MovementGroup.push;
    case 'back':
      return MovementGroup.pull;
    case 'arms':
      return muscleKey.startsWith('triceps')
          ? MovementGroup.push
          : MovementGroup.pull;
    case 'legs':
      return MovementGroup.legs;
    case 'core':
      return MovementGroup.core;
  }
  return null;
}
