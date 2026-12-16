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

  group('keeping the phone\'s alarms in line with the plan (no cancel-all window)', () {
    String sig(PlannedReminder r) => reminderSignature(r, exact: true, zone: 'Asia/Kolkata');
    List<PlannedReminder> plan(DateTime at) => planReminders(settings: const ReminderSettings(), now: at, pendingChanges: 3);
    Map<int, String?> held(List<PlannedReminder> l, {String Function(PlannedReminder)? f}) => {for (final r in l) r.id: (f ?? sig)(r)};

    test('alarms that are already right are neither cancelled nor set again, even a day later', () {
      final today = plan(now);
      final tomorrow = plan(now.add(const Duration(days: 1))); // the first-ring dates moved, the reminders did not
      expect(diffReminders(pending: held(today), wanted: tomorrow, signatureOf: sig).isEmpty, isTrue);
    });

    test('a missing alarm is set, a changed one is set again, a removed one is cancelled', () {
      final wanted = plan(now);
      final pending = held(wanted)
        ..remove(wanted.first.id) // lost
        ..[wanted[1].id] = 'v1|old'
        ..[4999] = 'v1|stale'; // a reminder that is switched off now
      final d = diffReminders(pending: pending, wanted: wanted, signatureOf: sig);
      expect(d.schedule.map((r) => r.id).toSet(), {wanted.first.id, wanted[1].id});
      expect(d.cancel, [4999]);
    });

    test('the rest alert and other live notifications (ids from 9000) are never cancelled', () {
      final wanted = plan(now);
      final d = diffReminders(pending: {...held(wanted), 9101: 'rest', 9000: null}, wanted: wanted, signatureOf: sig);
      expect(d.cancel, isEmpty);
      expect(d.isEmpty, isTrue);
    });

    test('an alarm from an older app version (no stored signature) is set once more, never duplicated', () {
      final wanted = plan(now);
      final d = diffReminders(pending: {for (final r in wanted) r.id: null}, wanted: wanted, signatureOf: sig);
      expect(d.schedule, hasLength(wanted.length));
      expect(d.cancel, isEmpty);
    });

    test('a change of exact timing, time zone, time of day or wording sets the alarm again', () {
      final r = plan(now).first;
      final base = reminderSignature(r, exact: true, zone: 'Asia/Kolkata');
      expect(reminderSignature(r, exact: false, zone: 'Asia/Kolkata'), isNot(base));
      expect(reminderSignature(r, exact: true, zone: 'Europe/London'), isNot(base));
      final later = PlannedReminder(id: r.id, channel: r.channel, title: r.title, body: r.body, at: r.at.add(const Duration(minutes: 30)), repeat: r.repeat);
      expect(reminderSignature(later, exact: true, zone: 'Asia/Kolkata'), isNot(base));
      final reworded = PlannedReminder(id: r.id, channel: r.channel, title: r.title, body: 'other', at: r.at, repeat: r.repeat);
      expect(reminderSignature(reworded, exact: true, zone: 'Asia/Kolkata'), isNot(base));
    });
  });

  group('reminder status line', () {
    test('says what is wrong in plain words', () {
      expect(reminderStatusText(expected: 0, scheduled: 0, notificationsAllowed: true), 'No reminders are switched on.');
      expect(reminderStatusText(expected: 9, scheduled: 9, notificationsAllowed: true), 'All 9 reminders are set on this phone.');
      expect(reminderStatusText(expected: 9, scheduled: 4, notificationsAllowed: true), contains('4 of 9'));
      expect(reminderStatusText(expected: 9, scheduled: 9, notificationsAllowed: false), contains('blocked'));
    });
  });
}
