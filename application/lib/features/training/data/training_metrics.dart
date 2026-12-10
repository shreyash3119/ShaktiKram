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
  });

  final String sessionId;
  final DateTime startedAt;
  final String localDate;
  final String exerciseId;
  final List<LoggedSet> sets;
}

/// The best completed working set: the highest estimated 1RM, then the heavier weight.
class BestSet {
  const BestSet(this.weightKg, this.reps, this.setId);
  final double weightKg;
  final int reps;
  final String setId;
}

bool _counts(LoggedSet s) =>
    s.isWorking && s.completed && (s.weightKg ?? 0) > 0 && (s.reps ?? 0) > 0;

/// The best set of each exercise over everything in [logs].
Map<String, BestSet> bestSets(Iterable<ExerciseLog> logs) {
  final out = <String, BestSet>{};
  for (final log in logs) {
    for (final s in log.sets.where(_counts)) {
      final best = out[log.exerciseId];
      if (best == null || _better(s.weightKg!, s.reps!, best)) {
        out[log.exerciseId] = BestSet(s.weightKg!, s.reps!, s.id);
      }
    }
  }
  return out;
}

bool _better(double w, int r, BestSet best) {
  final a = e1rm(w, r);
  final b = e1rm(best.weightKg, best.reps);
  if ((a - b).abs() > 1e-9) return a > b;
  return w > best.weightKg;
}

/// Personal records: for every exercise, a working set whose estimated 1RM beats every working set done before it,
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
    for (final s in log.sets.where(_counts)) {
      final v = e1rm(s.weightKg!, s.reps!);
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
