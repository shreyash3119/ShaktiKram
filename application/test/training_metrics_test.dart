import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/training/data/training_metrics.dart';
import 'package:shaktikram/features/training/data/training_models.dart';

LoggedSet _set(String id, double kg, int reps, {String type = 'working', bool done = true}) =>
    LoggedSet(
      id: id,
      sessionExerciseId: 'se',
      setNumber: 1,
      setType: type,
      weightKg: kg,
      reps: reps,
      completed: done,
    );

ExerciseLog _log(String session, int day, String exercise, List<LoggedSet> sets) =>
    ExerciseLog(
      sessionId: session,
      startedAt: DateTime.utc(2026, 12, day),
      localDate: '2026-12-${day.toString().padLeft(2, '0')}',
      exerciseId: exercise,
      sets: sets,
    );

void main() {
  test('Epley e1RM', () {
    expect(e1rm(100, 0), 100);
    expect(e1rm(80, 6), closeTo(96, 1e-9));
  });

  test('the first time an exercise is logged is not a record', () {
    final prs = personalRecordSets([_log('a', 1, 'squat', [_set('s1', 100, 5)])]);
    expect(prs, isEmpty);
  });

  test('a heavier or more-rep set later is a record, once per exercise per workout', () {
    final prs = personalRecordSets([
      _log('a', 1, 'row', [_set('r1', 70, 8)]),
      _log('b', 3, 'row', [_set('r2', 75, 9), _set('r3', 80, 8)]),
      _log('c', 5, 'row', [_set('r4', 75, 8)]),
    ]);
    expect(prs, {'b': {'r3'}});
  });

  test('warm-ups and unfinished sets never make a record or a best', () {
    final logs = [
      _log('a', 1, 'row', [_set('w', 100, 10, type: 'warmup'), _set('x', 60, 8)]),
      _log('b', 2, 'row', [_set('u', 200, 5, done: false)]),
    ];
    expect(personalRecordSets(logs), isEmpty);
    expect(bestSets(logs)['row']!.setId, 'x');
  });

  test('best set is the highest e1RM, then the heavier weight', () {
    final best = bestSets([
      _log('a', 1, 'press', [_set('p1', 24, 8), _set('p2', 28, 4), _set('p3', 20, 12)]),
    ])['press']!;
    expect((best.weightKg, best.reps), (28, 4)); // e1RM 30.4, 31.7, 28.0
  });

  test('working set count ignores warm-ups and unfinished sets', () {
    expect(
      workingSetCount([_set('a', 50, 5), _set('b', 20, 10, type: 'warmup'), _set('c', 50, 5, done: false)]),
      1,
    );
  });

  test('movement groups', () {
    expect(movementGroupFor('chest', 'upper_chest'), MovementGroup.push);
    expect(movementGroupFor('arms', 'triceps_long_head'), MovementGroup.push);
    expect(movementGroupFor('arms', 'biceps'), MovementGroup.pull);
    expect(movementGroupFor('legs', 'glutes'), MovementGroup.legs);
    expect(movementGroupFor('other', 'x'), isNull);
  });
}
