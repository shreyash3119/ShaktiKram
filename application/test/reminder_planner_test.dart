import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/notifications/reminder_planner.dart';
import 'package:shaktikram/core/notifications/reminder_settings.dart';

void main() {
  final now = DateTime(2026, 11, 19, 10, 0); // a Thursday
  const off = ReminderSettings(
    workout: false,
    leaveForGym: false,
    supplements: false,
    water: false,
    reassessment: false,
    syncReminder: false,
  );

  group('planReminders', () {
    test(
      'training days repeat weekly at the chosen time, with a leave-for-gym nudge 45 minutes before',
      () {
        final r = planReminders(
          settings: const ReminderSettings(
            supplements: false,
            reassessment: false,
            syncReminder: false,
          ),
          now: now,
        );
        final train = r.where((e) => e.title == 'Time to train').toList();
        expect(train.map((e) => e.at.weekday).toSet(), {
          DateTime.monday,
          DateTime.wednesday,
          DateTime.friday,
        });
        expect(train.every((e) => e.repeat == ReminderRepeat.weekly), isTrue);
        expect(
          train.firstWhere((e) => e.at.weekday == DateTime.friday).at,
          DateTime(2026, 11, 20, 18, 0),
        );
        final leave = r.firstWhere(
          (e) =>
              e.title == 'Time to leave for the gym' &&
              e.at.weekday == DateTime.friday,
        );
        expect(leave.at, DateTime(2026, 11, 20, 17, 15));
      },
    );

    test('a changed workout time moves every workout reminder', () {
      final r = planReminders(
        settings: const ReminderSettings(
          workoutMinutes: 19 * 60 + 30,
          supplements: false,
          reassessment: false,
        ),
        now: now,
      );
      final train = r.where((e) => e.title == 'Time to train');
      expect(train.every((e) => e.at.hour == 19 && e.at.minute == 30), isTrue);
    });

    test('today counts only when the time is still ahead', () {
      final thursdayDays = const ReminderSettings(
        trainingDays: 1 << 3,
        supplements: false,
        reassessment: false,
      );
      final early = planReminders(settings: thursdayDays, now: now);
      expect(early.first.at, DateTime(2026, 11, 19, 18, 0));
      final late = planReminders(
        settings: thursdayDays,
        now: DateTime(2026, 11, 19, 19, 0),
      );
      expect(late.first.at, DateTime(2026, 11, 26, 18, 0));
    });

    test('switched-off reminders are not planned', () {
      expect(planReminders(settings: off, now: now), isEmpty);
    });

    test('supplements repeat daily from the next time that is still ahead', () {
      final r = planReminders(
        settings: const ReminderSettings(
          workout: false,
          leaveForGym: false,
          reassessment: false,
          syncReminder: false,
        ),
        now: now,
      );
      expect(r.single.repeat, ReminderRepeat.daily);
      expect(r.single.at, DateTime(2026, 11, 20, 9, 0));
    });

    test('water gives seven daily reminders between 9 am and 9 pm', () {
      final r = planReminders(
        settings: const ReminderSettings(
          workout: false,
          leaveForGym: false,
          supplements: false,
          reassessment: false,
          syncReminder: false,
          water: true,
        ),
        now: now,
      );
      expect(r.length, 7);
      expect(r.map((e) => e.at.hour).toList()..sort(), [
        9,
        11,
        13,
        15,
        17,
        19,
        21,
      ]);
      expect(r.every((e) => e.repeat == ReminderRepeat.daily), isTrue);
    });

    test('the weekly check-in is the coming Sunday at 10:00', () {
      final r = planReminders(
        settings: const ReminderSettings(
          workout: false,
          leaveForGym: false,
          supplements: false,
          syncReminder: false,
        ),
        now: now,
      );
      expect(r.single.repeat, ReminderRepeat.weekly);
      expect(r.single.at, DateTime(2026, 11, 22, 10));
    });

    test('the sync reminder is planned only while changes are waiting', () {
      const s = ReminderSettings(
        workout: false,
        leaveForGym: false,
        supplements: false,
        reassessment: false,
      );
      expect(planReminders(settings: s, now: now), isEmpty);
      final r = planReminders(settings: s, now: now, pendingChanges: 3);
      expect(r.single.channel, ReminderChannel.sync);
      expect(r.single.at, DateTime(2026, 11, 22, 20, 0)); // Sunday 8 pm
      expect(r.single.body, contains('3 changes'));
    });

    test('daily and custom sync reminders follow their settings', () {
      final daily = planReminders(
        settings: off.copyWith(
          syncReminder: true,
          syncMode: SyncReminderMode.daily,
          syncMinutes: 21 * 60,
        ),
        now: now,
        pendingChanges: 1,
      );
      expect(daily.single.repeat, ReminderRepeat.daily);
      expect(daily.single.at, DateTime(2026, 11, 19, 21, 0));
      final custom = planReminders(
        settings: off.copyWith(
          syncReminder: true,
          syncMode: SyncReminderMode.custom,
          syncDays: 1 | 8,
        ),
        now: now,
        pendingChanges: 1,
      );
      expect(custom.map((e) => e.at.weekday).toSet(), {
        DateTime.monday,
        DateTime.thursday,
      });
    });

    test('ids are unique', () {
      final r = planReminders(
        settings: const ReminderSettings(water: true),
        now: now,
        pendingChanges: 2,
      );
      expect(r.map((e) => e.id).toSet().length, r.length);
    });
  });

  group('reminder settings', () {
    test('changes are written to the store and read back', () {
      final store = MemoryReminderStore();
      final c = ProviderContainer(
        overrides: [reminderStoreProvider.overrideWithValue(store)],
      );
      addTearDown(c.dispose);
      c.read(reminderSettingsProvider.notifier)
        ..setWater(true)
        ..setWorkoutMinutes(19 * 60 + 30);
      final c2 = ProviderContainer(
        overrides: [reminderStoreProvider.overrideWithValue(store)],
      );
      addTearDown(c2.dispose);
      final s = c2.read(reminderSettingsProvider);
      expect(s.water, isTrue);
      expect(s.workoutMinutes, 19 * 60 + 30);
      expect(s.workout, isTrue); // default
    });
  });

  test('reminderClock formats 12-hour times', () {
    expect(reminderClock(0), '12:00 am');
    expect(reminderClock(18 * 60 + 5), '6:05 pm');
    expect(reminderClock(12 * 60), '12:00 pm');
  });
}
