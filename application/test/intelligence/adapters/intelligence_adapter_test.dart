import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/sync/server_capabilities.dart';
import 'package:shaktikram/features/intelligence/adapters/intelligence_input_adapter.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_cache.dart';
import 'package:shaktikram/features/intelligence/engine/common/normalized_inputs.dart';

void main() {
  test('unconfirmed legacy weighted exercise resolves to unknown', () {
    final ex = IntelligenceInputAdapter.adaptExercise(<String, dynamic>{
      'id': 'ex_1',
      'exercise_type': 'weighted',
      'type_confirmed_at': null,
    });
    expect(ex.typeConfirmed, isFalse);
    expect(ex.effectiveType, ExerciseKind.unknown);

    final confirmed = IntelligenceInputAdapter.adaptExercise(<String, dynamic>{
      'id': 'ex_2',
      'exercise_type': 'weighted',
      'type_confirmed_at': '2026-12-23T10:00:00Z',
    });
    expect(confirmed.effectiveType, ExerciseKind.weighted);
  });

  test('checkin adapter preserves paired nulls and ignores created_at', () {
    final hist = IntelligenceInputAdapter.adaptCheckin(<String, dynamic>{
      'local_date': '2026-12-01',
      'energy': 4,
      'created_at': '2026-12-05T08:00:00Z',
    })!;
    expect(hist.occurredAtUtc, isNull);
    expect(hist.tzOffsetMinutes, isNull);

    final live = IntelligenceInputAdapter.adaptCheckin(<String, dynamic>{
      'local_date': '2026-12-24',
      'energy': 4,
      'occurred_at': '2026-12-24T06:30:00Z',
      'tz_offset_minutes': 330,
    })!;
    expect(live.occurredAtUtc, DateTime.utc(2026, 12, 24, 6, 30));
    expect(live.tzOffsetMinutes, 330);
  });

  test('profile adapter preserves explicit sex and never infers', () {
    final p1 = IntelligenceInputAdapter.adaptProfileVersion(<String, dynamic>{
      'id': 'pv_1',
      'effective_from': '2026-09-01T00:00:00Z',
      'height_cm': 172,
      'preferences': <String, dynamic>{'name': 'User'},
    })!;
    expect(p1.sex, isNull);

    final p2 = IntelligenceInputAdapter.adaptProfileVersion(<String, dynamic>{
      'id': 'pv_2',
      'effective_from': '2026-12-09T09:59:13Z',
      'height_cm': 174,
      'preferences': <String, dynamic>{'name': 'User', 'sex': 'M'},
    })!;
    expect(p2.sex, SexCode.male);
  });

  test('ServerCapabilities strips additive keys for unmigrated servers', () {
    const legacy = ServerCapabilities.legacy;
    final gatedEx = legacy.gatePayload('exercises', <String, dynamic>{
      'name': 'Bench',
      'type_confirmed_at': '2026-12-24T00:00:00Z',
    });
    expect(gatedEx.containsKey('type_confirmed_at'), isFalse);

    final gatedCi = legacy.gatePayload('daily_checkins', <String, dynamic>{
      'local_date': '2026-12-24',
      'occurred_at': '2026-12-24T06:00:00Z',
      'tz_offset_minutes': 330,
    });
    expect(gatedCi.containsKey('occurred_at'), isFalse);
    expect(gatedCi.containsKey('tz_offset_minutes'), isFalse);

    expect(
      IntelligenceCache.cacheKey(
        modelId: 'm4',
        outputId: 'rfm_recal_bf_fm_ffm',
        subject: 'owner',
      ),
      'intel:v1:m4:rfm_recal_bf_fm_ffm:owner',
    );
  });
}
