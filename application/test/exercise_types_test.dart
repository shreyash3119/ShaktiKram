import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/progress/data/progress_math.dart';
import 'package:shaktikram/features/training/data/exercise_sets.dart';
import 'package:shaktikram/features/training/data/exercise_type.dart';
import 'package:shaktikram/features/training/data/training_metrics.dart';
import 'package:shaktikram/features/training/data/training_models.dart';

int _n = 0;
LoggedSet _s({double? kg, int? reps, int? secs, String type = 'working', bool done = true}) => LoggedSet(
  id: 's${_n++}',
  sessionExerciseId: 'se',
  setNumber: _n,
  setType: type,
  weightKg: kg,
  reps: reps,
  durationSeconds: secs,
  completed: done,
);

ExerciseLog _log(String date, List<LoggedSet> sets, ExerciseType t, {String ex = 'x'}) => ExerciseLog(
  sessionId: 'w$date$ex',
  startedAt: DateTime.parse(date),
  localDate: date,
  exerciseId: ex,
  sets: sets,
  type: t,
);

void main() {
  group('ExerciseType', () {
    test('wire names round trip and unknown or missing is weighted', () {
      for (final t in ExerciseType.values) {
        expect(ExerciseType.fromWire(t.wire), t);
      }
      expect(ExerciseType.fromWire(null), ExerciseType.weighted);
      expect(ExerciseType.fromWire('nonsense'), ExerciseType.weighted);
    });

    test('which fields each type uses', () {
      expect(ExerciseType.weighted.usesLoad && ExerciseType.weighted.loadRequired, isTrue);
      expect(ExerciseType.bodyweight.usesLoad, isFalse);
      expect(ExerciseType.weightedBodyweight.loadRequired, isFalse);
      expect(ExerciseType.assisted.usesLoad, isTrue);
      expect(ExerciseType.duration.usesReps, isFalse);
      expect(ExerciseType.assisted.hasE1rm, isFalse);
    });

    test('Exercise reads exercise_type and defaults to weighted', () {
      final base = {'id': 'e', 'name': 'Pull-up'};
      expect(Exercise.fromRecord(base).exerciseType, ExerciseType.weighted);
      expect(Exercise.fromRecord({...base, 'exercise_type': 'bodyweight'}).exerciseType, ExerciseType.bodyweight);
    });
  });

  group('durations', () {
    test('parse seconds, m:ss and h:mm:ss', () {
      expect(parseDuration('90'), 90);
      expect(parseDuration('1:30'), 90);
      expect(parseDuration('1:02:03'), 3723);
      expect(parseDuration(' 45 '), 45);
    });
    test('rejects nonsense, zero and out-of-range parts', () {
      for (final bad in ['', '0', '0:00', '1:75', 'abc', '1:2:3:4', '-5', '90000']) {
        expect(parseDuration(bad), isNull, reason: bad);
      }
    });
    test('text', () {
      expect(durationText(90), '1:30');
      expect(durationText(5), '0:05');
      expect(durationText(3723), '1:02:03');
    });
  });

  group('set rules', () {
    test('a bodyweight set counts without a weight; a weighted one does not', () {
      expect(setCounts(_s(reps: 12), ExerciseType.bodyweight), isTrue);
      expect(setCounts(_s(reps: 12), ExerciseType.weighted), isFalse);
      expect(setCounts(_s(reps: 12, done: false), ExerciseType.bodyweight), isFalse);
      expect(setCounts(_s(secs: 45), ExerciseType.duration), isTrue);
      expect(setCounts(_s(secs: 0), ExerciseType.duration), isFalse);
      // 0 assistance is a valid, recorded value and counts.
      expect(setCounts(_s(kg: 0, reps: 5), ExerciseType.assisted), isTrue);
    });

    test('kg volume is only a real load', () {
      expect(loadVolume(_s(kg: 60, reps: 8), ExerciseType.weighted), 480);
      expect(loadVolume(_s(reps: 12), ExerciseType.bodyweight), 0);
      expect(loadVolume(_s(kg: 20, reps: 8), ExerciseType.assisted), 0); // assistance is never lifted weight
      expect(loadVolume(_s(secs: 60), ExerciseType.duration), 0);
      expect(loadVolume(_s(kg: 10, reps: 6), ExerciseType.weightedBodyweight), 60);
      expect(loadVolume(_s(reps: 6), ExerciseType.weightedBodyweight), 0);
    });

    test('scores order sets the way the type defines better', () {
      double sc(LoggedSet s, ExerciseType t) => setScore(s, t)!;
      expect(sc(_s(reps: 12), ExerciseType.bodyweight), greaterThan(sc(_s(reps: 10), ExerciseType.bodyweight)));
      // Less assistance beats more assistance even with fewer reps; equal assistance falls back to reps.
      expect(sc(_s(kg: 10, reps: 5), ExerciseType.assisted), greaterThan(sc(_s(kg: 20, reps: 12), ExerciseType.assisted)));
      expect(sc(_s(kg: 10, reps: 6), ExerciseType.assisted), greaterThan(sc(_s(kg: 10, reps: 5), ExerciseType.assisted)));
      expect(sc(_s(secs: 90), ExerciseType.duration), greaterThan(sc(_s(secs: 60), ExerciseType.duration)));
      // Any added weight beats body-only reps.
      expect(sc(_s(kg: 5, reps: 5), ExerciseType.weightedBodyweight), greaterThan(sc(_s(reps: 20), ExerciseType.weightedBodyweight)));
      expect(setScore(_s(kg: 0, reps: 8), ExerciseType.weighted), isNull);
    });

    test('text for every type', () {
      expect(setText(_s(kg: 60, reps: 8), ExerciseType.weighted), '60 kg × 8');
      expect(setText(_s(reps: 12), ExerciseType.bodyweight), '12 reps');
      expect(setText(_s(kg: 10, reps: 6), ExerciseType.weightedBodyweight), '+10 kg × 6');
      expect(setText(_s(reps: 6), ExerciseType.weightedBodyweight), 'BW × 6');
      expect(setText(_s(kg: 20, reps: 8), ExerciseType.assisted), 'assist 20 kg × 8');
      expect(setText(_s(secs: 90), ExerciseType.duration), '1:30');
    });

    test('validation: what a set needs per type', () {
      expect(setProblem(ExerciseType.weighted, reps: 5), isNotNull);
      expect(setProblem(ExerciseType.weighted, weightKg: 0, reps: 5), isNull); // zero is a value
      expect(setProblem(ExerciseType.bodyweight, reps: 5), isNull);
      expect(setProblem(ExerciseType.bodyweight), isNotNull);
      expect(setProblem(ExerciseType.assisted, reps: 5), isNull);
      expect(setProblem(ExerciseType.duration, durationSeconds: 30), isNull);
      expect(setProblem(ExerciseType.duration, reps: 30), isNotNull);
    });
  });

  group('records', () {
    test('bodyweight best set and PR are by reps; the first workout is not a PR', () {
      final logs = [
        _log('2026-12-01', [_s(reps: 10)], ExerciseType.bodyweight),
        _log('2026-12-08', [_s(reps: 12), _s(reps: 8)], ExerciseType.bodyweight),
      ];
      final best = bestSets(logs)['x']!;
      expect(best.text, '12 reps');
      final prs = personalRecordSets(logs);
      expect(prs.containsKey('w2026-12-01x'), isFalse);
      expect(prs['w2026-12-08x'], hasLength(1));
    });

    test('duration best is the longest time', () {
      final logs = [
        _log('2026-12-01', [_s(secs: 60)], ExerciseType.duration),
        _log('2026-12-08', [_s(secs: 90)], ExerciseType.duration),
      ];
      expect(bestSets(logs)['x']!.text, '1:30');
    });

    test('weighted exercises behave as before', () {
      final logs = [
        _log('2026-12-01', [_s(kg: 60, reps: 8)], ExerciseType.weighted),
        _log('2026-12-08', [_s(kg: 62.5, reps: 8)], ExerciseType.weighted),
      ];
      expect(bestSets(logs)['x']!.text, '62.5 kg × 8');
      expect(personalRecordSets(logs)['w2026-12-08x'], isNotNull);
    });
  });

  group('weighted exercises that were only ever logged without a weight', () {
    test('are read as bodyweight, so their sets count (the reported Chest dips / Pull-ups case)', () {
      final logs = [
        _log('2026-12-04', [_s(kg: 0, reps: 8), _s(kg: 0, reps: 9)], ExerciseType.weighted),
        _log('2026-12-14', [_s(kg: 0, reps: 12)], ExerciseType.weighted),
      ];
      final out = inferBodyweight(logs);
      expect(out.every((l) => l.type == ExerciseType.bodyweight && l.inferred), isTrue);
      expect(strengthSessions(out), isEmpty); // no fake 0 kg strength chart
      expect(repSessions(out), hasLength(2));
      expect(repSessions(out).last.bestReps, 12);
      final change = repChange('x', repSessions(out))!;
      expect(change.pct, closeTo((12 - 9) / 9 * 100, 0.01));
      expect(bestSets(out)['x']!.text, '12 reps');
    });
    test('a weighted exercise with any real weight is left alone', () {
      final logs = [
        _log('2026-12-04', [_s(kg: 0, reps: 8)], ExerciseType.weighted),
        _log('2026-12-14', [_s(kg: 10, reps: 8)], ExerciseType.weighted),
      ];
      expect(inferBodyweight(logs).every((l) => l.type == ExerciseType.weighted && !l.inferred), isTrue);
    });
    test('another type is never changed, and one exercise does not affect another', () {
      final logs = [
        _log('2026-12-04', [_s(secs: 60)], ExerciseType.duration, ex: 'a'),
        _log('2026-12-04', [_s(kg: 0, reps: 5)], ExerciseType.weighted, ex: 'b'),
        _log('2026-12-04', [_s(kg: 40, reps: 5)], ExerciseType.weighted, ex: 'c'),
      ];
      final out = {for (final l in inferBodyweight(logs)) l.exerciseId: l.type};
      expect(out, {'a': ExerciseType.duration, 'b': ExerciseType.bodyweight, 'c': ExerciseType.weighted});
    });
    test('with no completed set with reps nothing is inferred', () {
      expect(inferBodyweight([_log('2026-12-04', [_s(kg: 0, reps: 8, done: false)], ExerciseType.weighted)]).single.inferred, isFalse);
    });
  });

  group('analytics', () {
    test('bodyweight and timed exercises stay out of strength sessions', () {
      expect(strengthSessions([_log('2026-12-01', [_s(reps: 10)], ExerciseType.bodyweight)]), isEmpty);
      expect(strengthSessions([_log('2026-12-01', [_s(secs: 60)], ExerciseType.duration)]), isEmpty);
      expect(strengthSessions([_log('2026-12-01', [_s(kg: 60, reps: 8)], ExerciseType.weighted)]), hasLength(1));
    });

    test('bodyweight working sets count as muscle sets', () {
      final out = groupSets(
        [_log('2026-12-10', [_s(reps: 10), _s(reps: 9), _s(reps: 8, type: 'warmup')], ExerciseType.bodyweight)],
        {'x': const GroupRoles({'back'}, {'arms'})},
        '2026-12-14',
      );
      expect(out['back']!.direct, 2);
      expect(out['arms']!.indirect, 2);
    });

    test('repSessions summarise reps, time and assistance and skip weighted logs', () {
      final logs = [
        _log('2026-12-01', [_s(reps: 10), _s(reps: 8)], ExerciseType.bodyweight, ex: 'a'),
        _log('2026-12-01', [_s(secs: 60), _s(secs: 45)], ExerciseType.duration, ex: 'b'),
        _log('2026-12-01', [_s(kg: 30, reps: 6), _s(kg: 25, reps: 5)], ExerciseType.assisted, ex: 'c'),
        _log('2026-12-01', [_s(kg: 60, reps: 8)], ExerciseType.weighted, ex: 'd'),
      ];
      final out = {for (final r in repSessions(logs)) r.exerciseId: r};
      expect(out.keys.toSet(), {'a', 'b', 'c'});
      expect(out['a']!.totalReps, 18);
      expect(out['a']!.bestReps, 10);
      expect(out['b']!.bestDurationSeconds, 60);
      expect(out['b']!.totalDurationSeconds, 105);
      expect(out['c']!.leastAssistKg, 25);
    });

    test('repChange: reps up, time up, assistance down are all improvements', () {
      RepChange? change(ExerciseType t, List<List<LoggedSet>> days) => repChange(
        'x',
        repSessions([
          for (var i = 0; i < days.length; i++) _log('2026-12-0${i + 1}', days[i], t),
        ]),
      );
      expect(change(ExerciseType.bodyweight, [[_s(reps: 10)]]), isNull); // one session is not a trend
      expect(change(ExerciseType.bodyweight, [[_s(reps: 10)], [_s(reps: 12)]])!.pct, closeTo(20, 0.01));
      expect(change(ExerciseType.duration, [[_s(secs: 60)], [_s(secs: 90)]])!.pct, closeTo(50, 0.01));
      final a = change(ExerciseType.assisted, [[_s(kg: 40, reps: 6)], [_s(kg: 30, reps: 6)]])!;
      expect(a.byAssistance, isTrue);
      expect(a.pct, closeTo(25, 0.01));
    });
  });
}
