import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_models.dart';
import 'package:shaktikram/features/progress/data/progress_math.dart';
import 'package:shaktikram/features/training/data/training_metrics.dart';
import 'package:shaktikram/features/training/data/training_models.dart';

int _n = 0;
LoggedSet _s(double kg, int reps, {String type = 'working'}) => LoggedSet(
  id: 's${_n++}',
  sessionExerciseId: 'se',
  setNumber: _n,
  setType: type,
  weightKg: kg,
  reps: reps,
);

ExerciseLog _log(String date, List<LoggedSet> sets, {String ex = 'bench', String? id}) => ExerciseLog(
  sessionId: id ?? 'w$date',
  startedAt: DateTime.parse(date),
  localDate: date,
  exerciseId: ex,
  sets: sets,
);

/// The Dec 5 session of the chart document: two warm-ups, then 77.5 x 6, 5, 4, 2.
List<LoggedSet> _dec5() => [
  _s(40, 10),
  _s(60, 6),
  _s(77.5, 6),
  _s(77.5, 5),
  _s(77.5, 4),
  _s(77.5, 2),
];

void main() {
  group('Exercise strength (top 2 working sets)', () {
    test('matches the chart document: Working e1RM 91.7, the 2-rep set is dropped', () {
      final s = strengthSessions([_log('2026-12-05', _dec5())]).single;
      expect(s.workingE1rm, closeTo(91.7, 0.05));
      final cls = s.sets.map((c) => c.cls).toList();
      expect(cls, [
        SetClass.warmup,
        SetClass.warmup,
        SetClass.working,
        SetClass.working,
        SetClass.counted,
        SetClass.dropped,
      ]);
    });

    test('more than 12 reps never counts', () {
      final s = strengthSessions([_log('2026-12-05', [_s(80, 5), _s(40, 20)])]).single;
      expect(s.sets.where((c) => c.set.reps == 20).single.cls, SetClass.warmup); // before the first heavy set
      final t = strengthSessions([_log('2026-12-05', [_s(80, 5), _s(80, 15)])]).single;
      expect(t.sets.last.cls, SetClass.dropped);
    });

    test('a set logged as a warm-up is a warm-up', () {
      final s = strengthSessions([_log('2026-12-05', [_s(80, 5, type: 'warmup'), _s(80, 5)])]).single;
      expect(s.sets.first.cls, SetClass.warmup);
      expect(s.workingE1rm, closeTo(80 * (1 + 5 / 30), 1e-6));
    });
  });

  group('Exercise progress (all sets)', () {
    test('credit of the Dec 5 session is about 1,139 points and raw volume 2,078 kg', () {
      final s = strengthSessions([_log('2026-12-05', _dec5())]).single;
      expect(s.credit, closeTo(1139, 1));
      expect(s.rawKg, closeTo(2078, 1));
      // warm-ups earn little: 40 x 10 is worth about 74 points
      expect(s.sets.first.credit, closeTo(74, 0.5));
    });

    test('the best e1RM in view sets the scale', () {
      final a = _log('2026-12-01', [_s(100, 5)]);
      final b = _log('2026-12-05', [_s(50, 10)]);
      final both = strengthSessions([a, b]);
      final onlyB = strengthSessions([b]);
      expect(both.last.credit, lessThan(onlyB.last.credit));
    });
  });

  group('Strength change', () {
    List<StrengthSession> sessions(List<double> kgs) => strengthSessions([
      for (var i = 0; i < kgs.length; i++) _log('2026-12-${(i + 1).toString().padLeft(2, '0')}', [_s(kgs[i], 5)]),
    ]);

    test('thresholds', () {
      expect(liftStatus(1.1), LiftStatus.gaining);
      expect(liftStatus(1.0), LiftStatus.holding);
      expect(liftStatus(-0.5), LiftStatus.holding);
      expect(liftStatus(-0.6), LiftStatus.slipping);
    });

    test('first 2 against last 2 sessions', () {
      final c = liftChange('bench', sessions([100, 100, 105, 110]))!;
      expect(c.startKg, closeTo(100 * (1 + 5 / 30), 1e-6));
      expect(c.endKg, closeTo(107.5 * (1 + 5 / 30), 1e-6));
      expect(c.pct, closeTo(7.5, 1e-6));
    });

    test('two sessions compare the first with the last; one session gives nothing', () {
      expect(liftChange('b', sessions([100, 110]))!.pct, closeTo(10, 1e-6));
      expect(liftChange('b', sessions([100])), isNull);
    });

    test('median of the tracked lifts over the window', () {
      final r = strengthChange(
        {
          'a': [_log('2026-12-01', [_s(100, 5)]), _log('2026-12-10', [_s(110, 5)])],
          'b': [_log('2026-12-01', [_s(100, 5)]), _log('2026-12-10', [_s(100, 5)])],
          'c': [_log('2026-12-01', [_s(100, 5)]), _log('2026-12-10', [_s(120, 5)])],
        },
        ['a', 'b', 'c'],
        '2026-12-10',
      );
      expect(r.median, closeTo(10, 1e-6));
      expect(r.lifts.length, 3);
    });

    test('a session outside the 30 days is ignored', () {
      final r = strengthChange(
        {'a': [_log('2026-10-01', [_s(100, 5)]), _log('2026-12-10', [_s(110, 5)])]},
        ['a'],
        '2026-12-10',
      );
      expect(r.lifts, isEmpty);
      expect(r.median, isNull);
    });
  });

  group('Muscles', () {
    test('primary counts 1.0 and secondary 0.5 over 28 days, once per group', () {
      final roles = {
        'bench': const GroupRoles({'chest'}, {'triceps', 'shoulders'}),
        'dip': const GroupRoles({'triceps'}, {'chest'}),
      };
      final r = groupSets(
        [
          _log('2026-12-09', [_s(80, 5), _s(80, 5), _s(80, 5)]),
          _log('2026-12-09', [_s(0.5, 1)], ex: 'ignored'),
          _log('2026-12-10', [_s(20, 8), _s(20, 8)], ex: 'dip'),
          _log('2026-10-01', [_s(80, 5)]), // too old
          _log('2026-12-09', [_s(40, 10, type: 'warmup')]), // warm-ups do not count
        ],
        roles,
        '2026-12-10',
      );
      expect(r['chest']!.direct, 3);
      expect(r['chest']!.indirect, 2);
      expect(r['chest']!.effective, 4.0);
      expect(r['triceps']!.effective, 2 + 3 * 0.5);
      expect(r['chest']!.weekly.reduce((a, b) => a + b), 4.0);
      expect(r['chest']!.weekly[3], 4.0); // the last week
    });

    test('tiers', () {
      expect(tierOf(0, 24), MuscleTier.idle);
      expect(tierOf(11, 24), MuscleTier.underworked);
      expect(tierOf(12, 24), MuscleTier.building);
      expect(tierOf(24, 24), MuscleTier.optimal);
    });
  });

  group('Rep zones and session load', () {
    test('zones', () {
      expect([1, 5, 6, 8, 9, 12, 13, 20].map(repZone), [0, 0, 1, 1, 2, 2, 3, 3]);
    });

    test('weekly share per zone', () {
      final w = repZoneWeeks([_log('2026-12-09', [_s(100, 5), _s(80, 10), _s(80, 10), _s(80, 15)])]).single;
      expect(w.share, [0.25, 0, 0.5, 0.25]);
    });

    test('spikes and drops against the last four sessions', () {
      final f = loadFlags([100, 100, 100, 130, 100, 60]);
      expect(f[0], LoadFlag.normal);
      expect(f[3], LoadFlag.spike);
      expect(f[5], LoadFlag.drop);
    });
  });

  group('Body and goals', () {
    test('Navy body fat, male: 176 cm, neck 38.5, waist 81.5', () {
      final v = navyBodyFat(female: false, heightCm: 176, neckCm: 38.5, waistCm: 81.5)!;
      expect(v, inInclusiveRange(10, 16));
    });

    test('Navy needs hip for women and sensible numbers', () {
      expect(navyBodyFat(female: true, heightCm: 165, neckCm: 33, waistCm: 75), isNull);
      expect(navyBodyFat(female: false, heightCm: 176, neckCm: 90, waistCm: 80), isNull);
    });

    test('weekly rate needs two weeks of data', () {
      final d0 = DateTime(2026, 11, 1);
      expect(weeklyRate([WeightPoint(d0, 75), WeightPoint(d0.add(const Duration(days: 7)), 74.5)]), isNull);
      final points = [for (var i = 0; i <= 21; i++) WeightPoint(d0.add(Duration(days: i)), 75 - i * 0.1)];
      expect(weeklyRate(points), closeTo(-0.7, 0.05));
    });

    test('goal progress and time elapsed', () {
      expect(goalProgress(75, 73, 71), 0.5);
      expect(goalProgress(70, 70, 70), isNull);
      expect(timeElapsed('2026-10-18', '2026-12-18', '2026-11-18'), closeTo(31 / 61, 1e-9));
    });
  });

  group('Saved muscle targets', () {
    test('read from a map or from JSON text; bad entries are ignored', () {
      final fromMap = MuscleTarget.mapFrom({
        'chest': {'min': 40, 'max': 64, 'mode': 'priority'},
        'back': {'min': 50, 'max': 40}, // max below min
        'abs': 'nonsense',
      });
      expect(fromMap.keys, ['chest']);
      expect(fromMap['chest']!.mode, MuscleMode.priority);
      final fromText = MuscleTarget.mapFrom('{"traps":{"min":16,"max":40,"mode":"not_a_goal"}}');
      expect(fromText['traps']!.mode, MuscleMode.notAGoal);
      expect(MuscleTarget.mapFrom('not json'), isEmpty);
      expect(MuscleTarget.mapFrom(null), isEmpty);
    });

    test('an unknown mode is Normal and the value round-trips', () {
      final t = MuscleTarget.mapFrom({'chest': {'min': 24, 'max': 48, 'mode': 'weird'}})['chest']!;
      expect(t.mode, MuscleMode.normal);
      expect(MuscleTarget.mapFrom({'chest': t.toJson()})['chest']!.max, 48);
    });
  });
}
