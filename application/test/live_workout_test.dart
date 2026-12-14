import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/notifications/notification_gateway.dart';
import 'package:shaktikram/features/training/data/live_workout.dart';

import 'support/memory_local_store.dart';

void main() {
  group('LiveWorkout.restLeft', () {
    final now = DateTime.utc(2026, 12, 14, 10);
    LiveWorkout rest(DateTime? end) => LiveWorkout(sessionId: 's', restEndAt: end);

    test('is worked out from the saved end time', () {
      expect(rest(now.add(const Duration(seconds: 90))).restLeft(now), 90);
      expect(rest(now.add(const Duration(minutes: 10))).restLeft(now.add(const Duration(minutes: 9))), 60);
    });

    test('rounds up, so 0:01 shows until the rest is really over', () {
      expect(rest(now.add(const Duration(milliseconds: 300))).restLeft(now), 1);
      expect(rest(now.add(const Duration(milliseconds: 1001))).restLeft(now), 2);
    });

    test('is zero with no rest, at the end time and after it (the phone was away)', () {
      expect(rest(null).restLeft(now), 0);
      expect(rest(now).restLeft(now), 0);
      expect(rest(now.subtract(const Duration(hours: 3))).restLeft(now), 0);
    });
  });

  group('LiveWorkoutService', () {
    test('keeps the pause, rest, open exercise and draft between runs, and clears them', () async {
      final store = MemoryLocalStore();
      final service = LiveWorkoutService(store);
      final paused = DateTime.utc(2026, 12, 14, 9, 30);
      final end = DateTime.utc(2026, 12, 14, 9, 45);

      await service.setCurrentExercise('s', 'ex-2');
      await service.setPausedAt('s', paused);
      await service.setRest('s', end, 90);
      await service.saveDraft('s', kg: '62.5', reps: '7', warmup: true);

      final live = (await LiveWorkoutService(store).load('s'))!; // a new service on the same store: "after a restart"
      expect(live.currentExerciseId, 'ex-2');
      expect(live.pausedAt!.toUtc(), paused);
      expect(live.restEndAt!.toUtc(), end);
      expect(live.restTotalSeconds, 90);
      expect(live.draftKg, '62.5');
      expect(live.draftReps, '7');
      expect(live.draftWarmup, isTrue);

      await service.setPausedAt('s', null);
      await service.setRest('s', null, null);
      final after = (await service.load('s'))!;
      expect(after.pausedAt, isNull);
      expect(after.restEndAt, isNull);
      expect(after.restTotalSeconds, isNull);
      expect(after.currentExerciseId, 'ex-2');

      await service.clear('s');
      expect(await service.load('s'), isNull);
    });

    test('a confirmed set starts the rest and replaces the draft in one write', () async {
      final store = MemoryLocalStore();
      final service = LiveWorkoutService(store);
      await service.saveDraft('s', kg: '60', reps: '8');
      final end = DateTime.utc(2026, 12, 14, 10, 2);
      await service.afterSet('s', restEndAt: end, restTotalSeconds: 120, kg: '60');
      final live = (await service.load('s'))!;
      expect(live.restEndAt!.toUtc(), end);
      expect(live.restTotalSeconds, 120);
      expect(live.draftKg, '60');
      expect(live.draftReps, isNull);
    });
  });

  group('rest alert', () {
    test('has a channel for each sound and vibration choice, and none when both are off', () {
      expect(restChannelId(sound: true, vibrate: true), 'rest_timer');
      expect(restChannelId(sound: true, vibrate: false), 'rest_timer_sound');
      expect(restChannelId(sound: false, vibrate: true), 'rest_timer_vibrate');
      expect(restChannelId(sound: false, vibrate: false), isNull);
    });

    test('its id is above every reminder id, so replacing the reminders never removes it', () {
      expect(restNotificationId, greaterThanOrEqualTo(reservedNotificationIdStart));
      expect(reservedNotificationIdStart, greaterThan(6200));
    });
  });
}
