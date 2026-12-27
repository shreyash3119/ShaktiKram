import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_providers.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_repository.dart';
import 'package:shaktikram/features/intelligence/engine/common/causal_window.dart';
import 'package:shaktikram/features/intelligence/engine/common/local_date.dart';

void main() {
  test('currentIntelligenceAsOfUtc is minute-stable and never future-dated', () {
    final now = DateTime.utc(2026, 12, 27, 5, 42, 58, 999);
    final anchor = currentIntelligenceAsOfUtc(now);
    expect(anchor, DateTime.utc(2026, 12, 27, 5, 42));
    expect(anchor.isUtc, isTrue);
    expect(anchor.isAfter(now), isFalse);
    // Minute-stable so Riverpod provider keys stay steady within the same minute.
    expect(
      currentIntelligenceAsOfUtc(DateTime.utc(2026, 12, 27, 5, 42, 1)),
      anchor,
    );
  });

  test('selectEffectiveMuscleTargets picks latest causal version, not list.first', () {
    final rows = <Map<String, dynamic>>[
      <String, dynamic>{
        'version': 1,
        'effective_from': '2026-10-01T00:00:00Z',
        'muscle_targets': <String, dynamic>{
          'chest': <String, dynamic>{'min': 40, 'max': 60, 'mode': 'normal'},
        },
      },
      <String, dynamic>{
        'version': 2,
        'effective_from': '2026-12-01T00:00:00Z',
        'muscle_targets': <String, dynamic>{
          'chest': <String, dynamic>{'min': 48, 'max': 72, 'mode': 'priority'},
        },
      },
      <String, dynamic>{
        'version': 3,
        'effective_from': '2027-01-01T00:00:00Z',
        'muscle_targets': <String, dynamic>{
          'chest': <String, dynamic>{'min': 60, 'max': 80, 'mode': 'priority'},
        },
      },
    ];

    final asOfDec = AsOf(
      instantUtc: DateTime.utc(2026, 12, 27, 10, 0),
      localDate: LocalDate(2026, 12, 27),
    );
    final picked = IntelligenceRepository.selectEffectiveMuscleTargets(
      rows,
      asOf: asOfDec,
    );
    expect(picked?['chest']?['min'], 48);
    expect(picked?['chest']?['mode'], 'priority');

    final asOfJan = AsOf(
      instantUtc: DateTime.utc(2027, 1, 2, 0, 0),
      localDate: LocalDate(2027, 1, 2),
    );
    final pickedJan = IntelligenceRepository.selectEffectiveMuscleTargets(
      rows,
      asOf: asOfJan,
    );
    expect(pickedJan?['chest']?['min'], 60);
  });

  test('selectEffectiveMuscleTargets returns null when latest version clears muscle_targets', () {
    final rows = <Map<String, dynamic>>[
      <String, dynamic>{
        'version': 1,
        'effective_from': '2026-10-01T00:00:00Z',
        'muscle_targets': <String, dynamic>{
          'back': <String, dynamic>{'min': 40, 'max': 60, 'mode': 'normal'},
        },
      },
      <String, dynamic>{
        'version': 2,
        'effective_from': '2026-12-10T00:00:00Z',
        'muscle_targets': null,
      },
    ];
    expect(IntelligenceRepository.selectEffectiveMuscleTargets(rows), isNull);
  });
}
