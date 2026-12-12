import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_models.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_readiness.dart';

void main() {
  test('sleep quality is the share of the 8 h goal out of 5', () {
    expect(sleepQualityFor(7 * 3600 + 24 * 60), 4.6);
    expect(sleepQualityFor(9 * 3600), 5.0);
    expect(sleepQualityFor(0), isNull);
  });

  test('readiness is the mean of the factors as a percentage', () {
    expect(readinessPercent(factors: List.filled(5, 4)), 80);
    expect(readinessPercent(sleepQuality: 4.6, factors: List.filled(5, 4)), 82);
    expect(readinessPercent(factors: List.filled(5, 5)), 100);
    expect(readinessLabel(82), 'Prime');
    expect(readinessLabel(65), 'Steady');
    expect(readinessLabel(40), 'Take it easy');
  });

  test('soreness, fatigue and stress are stored flipped for the server', () {
    expect(storedFactor(0, 4), 4); // energy
    expect(storedFactor(1, 5), 1); // soreness: 5 = none -> stored 1
    expect(storedFactor(4, 2), 4); // stress
    for (var i = 0; i < 5; i++) {
      for (var v = 1; v <= 5; v++) {
        expect(uiFactor(i, storedFactor(i, v)), v);
      }
    }
  });

  test('the timing tag is read from supplement notes', () {
    expect(supplementTiming('Timing: Evening'), 'Evening');
    expect(supplementTiming('other\ntiming: Morning'), 'Morning');
    expect(supplementTiming(null), isNull);
  });

  group('last night sleep', () {
    final now = DateTime(2026, 12, 12, 11, 0);
    SleepLog night(DateTime bed, DateTime wake, {bool nap = false}) => SleepLog(
      id: '${bed.millisecondsSinceEpoch}',
      localDate: '${wake.year}-${wake.month.toString().padLeft(2, '0')}-${wake.day.toString().padLeft(2, '0')}',
      durationSeconds: wake.difference(bed).inSeconds,
      sleepAt: bed,
      wakeAt: wake,
      isNap: nap,
    );

    test('a session that ended this morning counts, even though it started yesterday', () {
      final r = lastNightSleep([night(DateTime(2026, 12, 11, 23, 0), DateTime(2026, 12, 12, 6, 24))], now);
      expect(r.seconds, 7 * 3600 + 24 * 60);
      expect(r.bed, DateTime(2026, 12, 11, 23, 0));
    });

    test('naps and sessions still in the future are ignored', () {
      final r = lastNightSleep([
        night(DateTime(2026, 12, 12, 9, 0), DateTime(2026, 12, 12, 9, 40), nap: true),
        night(DateTime(2026, 12, 12, 23, 0), DateTime(2026, 12, 13, 6, 0)),
      ], now);
      expect(r.seconds, 0);
    });

    test('falls back to the most recent completed night', () {
      final r = lastNightSleep([night(DateTime(2026, 12, 10, 23, 0), DateTime(2026, 12, 11, 6, 0))], now);
      expect(r.seconds, 7 * 3600);
    });

    test('nothing recent gives none', () {
      expect(lastNightSleep(const [], now).seconds, 0);
    });
  });
}
