import 'reminder_settings.dart';

enum ReminderRepeat { none, daily, weekly }

/// One notification to hand to the phone: first fires at [at] (phone time) and then repeats as [repeat] says.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.channel,
    required this.title,
    required this.body,
    required this.at,
    this.repeat = ReminderRepeat.none,
  });

  final int id;
  final ReminderChannel channel;
  final String title;
  final String body;
  final DateTime at;
  final ReminderRepeat repeat;
}

enum ReminderChannel {
  workout('workout_reminders', 'Workout reminders', 'Training days and leaving for the gym'),
  supplements('supplement_reminders', 'Supplements', 'When a supplement dose is due'),
  water('water_reminders', 'Water', 'Hydration reminders through the day'),
  progress('progress_reminders', 'Progress check-in', 'Periodic progress check-in'),
  sync('sync_reminders', 'Sync reminder', 'Reminds you to sync when changes are waiting'),
  test('test_notifications', 'Test', 'Test notification from Settings');

  const ReminderChannel(this.id, this.label, this.description);

  final String id;
  final String label;
  final String description;
}

/// Leave-for-gym nudge: this long before the workout reminder time.
const leaveBeforeMinutes = 45;

const waterHours = [9, 11, 13, 15, 17, 19, 21];

const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String reminderClock(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${m.toString().padLeft(2, '0')} ${h < 12 ? 'am' : 'pm'}';
}

/// Works out every notification that should be pending, from the choices in Settings. Pure: nothing is scheduled
/// here, so it is easy to test.
///
/// Every reminder repeats (daily or weekly), so each one keeps coming even if the app is not opened for weeks.
/// Training-day reminders repeat on the days chosen under Workout & training. The sync reminder is only planned
/// while [pendingChanges] is above zero.
List<PlannedReminder> planReminders({
  required ReminderSettings settings,
  required DateTime now,
  int pendingChanges = 0,
}) {
  final out = <PlannedReminder>[];
  final today = DateTime(now.year, now.month, now.day);

  DateTime at(DateTime day, int minutes) => DateTime(day.year, day.month, day.day, 0, minutes);

  /// The next time of day [minutes] that is still ahead of [now].
  DateTime nextDaily(int minutes) {
    final t = at(today, minutes);
    return t.isAfter(now) ? t : at(today.add(const Duration(days: 1)), minutes);
  }

  /// The next [weekday] (1 = Monday) at [minutes] that is still ahead of [now].
  DateTime nextWeekly(int weekday, int minutes) {
    var d = today;
    while (d.weekday != weekday || !at(d, minutes).isAfter(now)) {
      d = d.add(const Duration(days: 1));
    }
    return at(d, minutes);
  }

  for (var weekday = 1; weekday <= 7; weekday++) {
    if (!settings.trains(weekday)) continue;
    final name = weekdayNames[weekday - 1];
    if (settings.workout) {
      out.add(PlannedReminder(
        id: 1000 + weekday,
        channel: ReminderChannel.workout,
        title: 'Time to train',
        body: '$name is a training day. Open ShaktiKram to start.',
        at: nextWeekly(weekday, settings.workoutMinutes),
        repeat: ReminderRepeat.weekly,
      ));
    }
    if (settings.leaveForGym) {
      // A day earlier when the nudge falls before midnight; subtracting from the first date handles that.
      final leave = nextWeekly(weekday, settings.workoutMinutes).subtract(const Duration(minutes: leaveBeforeMinutes));
      out.add(PlannedReminder(
        id: 2000 + weekday,
        channel: ReminderChannel.workout,
        title: 'Time to leave for the gym',
        body: 'Training starts at ${reminderClock(settings.workoutMinutes)}.',
        at: leave.isAfter(now) ? leave : leave.add(const Duration(days: 7)),
        repeat: ReminderRepeat.weekly,
      ));
    }
  }

  if (settings.supplements) {
    out.add(PlannedReminder(
      id: 3000,
      channel: ReminderChannel.supplements,
      title: 'Supplements',
      body: 'Time to take your supplements.',
      at: nextDaily(settings.supplementMinutes),
      repeat: ReminderRepeat.daily,
    ));
  }

  if (settings.water) {
    for (var i = 0; i < waterHours.length; i++) {
      out.add(PlannedReminder(
        id: 4000 + i,
        channel: ReminderChannel.water,
        title: 'Drink some water',
        body: 'Log it in Lifestyle once you have.',
        at: nextDaily(waterHours[i] * 60),
        repeat: ReminderRepeat.daily,
      ));
    }
  }

  if (settings.reassessment) {
    out.add(PlannedReminder(
      id: 5000,
      channel: ReminderChannel.progress,
      title: 'Weekly check-in',
      body: 'Take a minute to log your measurements and review your progress.',
      at: nextWeekly(DateTime.sunday, 10 * 60),
      repeat: ReminderRepeat.weekly,
    ));
  }

  if (settings.syncReminder && pendingChanges > 0) {
    const title = 'Time to sync';
    final body =
        '$pendingChanges change${pendingChanges == 1 ? ' is' : 's are'} saved only on this phone. '
        'Turn on your laptop and sync.';
    switch (settings.syncMode) {
      case SyncReminderMode.daily:
        out.add(PlannedReminder(
          id: 6000,
          channel: ReminderChannel.sync,
          title: title,
          body: body,
          at: nextDaily(settings.syncMinutes),
          repeat: ReminderRepeat.daily,
        ));
      case SyncReminderMode.weekly || SyncReminderMode.custom:
        for (var weekday = 1; weekday <= 7; weekday++) {
          if (!settings.syncOn(weekday)) continue;
          out.add(PlannedReminder(
            id: 6000 + weekday,
            channel: ReminderChannel.sync,
            title: title,
            body: body,
            at: nextWeekly(weekday, settings.syncMinutes),
            repeat: ReminderRepeat.weekly,
          ));
        }
    }
  }
  return out;
}
