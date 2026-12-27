import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';
import 'package:shaktikram/features/intelligence/engine/common/numeric.dart';
import 'package:shaktikram/features/intelligence/engine/common/set_ordering.dart';

void main() {
  group('numeric', () {
    test('median odd, even, empty', () {
      expect(median([3, 1, 2]), 2);
      expect(median([4, 1, 2, 3]), 2.5);
      expect(median(<double>[]), isNull);
    });
    test('median rejects non-finite', () {
      expect(() => median([1, double.nan]), throwsArgumentError);
    });
    test('safeDivide', () {
      expect(safeDivide(1, 4), 0.25);
      expect(safeDivide(1, 0), isNull);
      expect(safeDivide(null, 2), isNull);
      expect(safeDivide(double.infinity, 2), isNull);
      expect(safeDivide(0, 5), 0);
    });
    test('theilSen exact line', () {
      final fit = theilSen([0, 1, 2, 3], [1, 3, 5, 7])!;
      expect(fit.slope, closeTo(2, 1e-12));
      expect(fit.intercept, closeTo(1, 1e-12));
    });
    test('theilSen negative slope and robustness to an outlier', () {
      final fit = theilSen([0, 1, 2, 3, 4], [10, 8, 6, 100, 2])!;
      expect(fit.slope, closeTo(-2, 1e-12));
    });
    test('theilSen needs two distinct x values', () {
      expect(theilSen([1], [1]), isNull);
      expect(theilSen([2, 2], [1, 5]), isNull);
    });
    test('stableSorted keeps ties in input order', () {
      final out = stableSorted<List<int>>([
        [1, 0],
        [0, 1],
        [1, 2],
        [0, 3],
      ], (a, b) => a[0].compareTo(b[0]));
      expect(out.map((e) => e[1]), [1, 3, 0, 2]);
    });
  });

  group('LocalDate', () {
    test('parse is strict', () {
      expect(LocalDate.tryParse('2026-12-24'), isNotNull);
      expect(LocalDate.tryParse('2026-2-4'), isNull);
      expect(LocalDate.tryParse('2026-02-30'), isNull);
      expect(LocalDate.tryParse('2026-12-24T00:00:00Z'), isNull);
    });
    test('arithmetic crosses month and leap boundaries', () {
      expect(LocalDate.parse('2028-02-28').addDays(1).toString(), '2028-02-29');
      expect(LocalDate.parse('2026-12-31').addDays(1).toString(), '2027-01-01');
      expect(LocalDate.parse('2026-12-01').daysUntil(LocalDate.parse('2026-12-24')), 23);
    });
    test('ageInYears respects the birthday', () {
      final dob = LocalDate.parse('2005-12-10');
      expect(ageInYears(dob, LocalDate.parse('2026-12-09')), 20);
      expect(ageInYears(dob, LocalDate.parse('2026-12-10')), 21);
    });
  });

  group('sequentialSetOrders', () {
    test('warm-ups first, then set number, time, id; sessions not merged', () {
      final t = DateTime.utc(2026, 12, 1, 8);
      final orders = sequentialSetOrders([
        const SetOrderRow(setId: 'w2', sessionId: 's1', sessionExerciseId: 'e1', isWarmup: false, setNumber: 2),
        const SetOrderRow(setId: 'w1', sessionId: 's1', sessionExerciseId: 'e1', isWarmup: false, setNumber: 1),
        const SetOrderRow(setId: 'wu', sessionId: 's1', sessionExerciseId: 'e1', isWarmup: true, setNumber: 1),
        SetOrderRow(setId: 'nn', sessionId: 's1', sessionExerciseId: 'e1', isWarmup: false, recordedAtUtc: t),
        const SetOrderRow(setId: 'x1', sessionId: 's2', sessionExerciseId: 'e9', isWarmup: false, setNumber: 5),
      ]);
      expect(orders['wu'], 1);
      expect(orders['w1'], 2);
      expect(orders['w2'], 3);
      expect(orders['nn'], 4);
      expect(orders['x1'], 1);
    });
    test('duplicate set id throws', () {
      expect(
        () => sequentialSetOrders([
          const SetOrderRow(setId: 'a', sessionId: 's', sessionExerciseId: 'e', isWarmup: false),
          const SetOrderRow(setId: 'a', sessionId: 's', sessionExerciseId: 'e', isWarmup: false),
        ]),
        throwsArgumentError,
      );
    });
  });
}
