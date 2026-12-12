import 'package:flutter_test/flutter_test.dart';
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
}
