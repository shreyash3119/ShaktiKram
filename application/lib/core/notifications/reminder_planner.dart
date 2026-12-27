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
  skills('skills_reminders', 'Skills', 'Practice nudges and milestones for started skills'),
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

  // Skills practice nudges use reserved ids 7000-7999 (default off until a skill is started).
  if (settings.skills) {
    for (var weekday = 1; weekday <= 7; weekday++) {
      if (!settings.skillsOn(weekday)) continue;
      final name = weekdayNames[weekday - 1];
      out.add(PlannedReminder(
        id: 7000 + weekday,
        channel: ReminderChannel.skills,
        title: 'Skill practice',
        body: '$name is a skill practice day. Log your skill work inside your normal workout.',
        at: nextWeekly(weekday, settings.skillsMinutes),
        repeat: ReminderRepeat.weekly,
      ));
    }
  }
  return out;
}

/// What identifies a reminder to the phone, apart from the date of its first ring (which moves every day while the
/// reminder itself has not changed). Stored with the alarm (its payload) so a later refresh can tell an alarm that is
/// already right from one that must change. [exact] is how it is rung (on the minute or "about then") and [zone] the
/// phone's time zone, because a repeating reminder means "this clock time in this zone".
String reminderSignature(PlannedReminder r, {required bool exact, required String zone}) {
  final when = r.repeat == ReminderRepeat.none ? r.at.toIso8601String() : '${r.at.hour}:${r.at.minute}';
  final day = r.repeat == ReminderRepeat.weekly ? '${r.at.weekday}' : '';
  return 'v1|${r.channel.id}|${r.repeat.name}|$when|$day|${exact ? 'x' : 'i'}|$zone|${r.title}|${r.body}';
}

/// The changes needed to bring the phone's pending alarms in line with the planned reminders.
class ReminderDiff {
  const ReminderDiff({required this.cancel, required this.schedule});

  /// Ids of reminder alarms that are no longer wanted.
  final List<int> cancel;

  /// Reminders that are missing or whose alarm differs from the plan. Scheduling an id again replaces its alarm.
  final List<PlannedReminder> schedule;

  bool get isEmpty => cancel.isEmpty && schedule.isEmpty;
}

/// Compares what the phone holds ([pending]: alarm id -> stored signature) with what should be held, and returns only
/// the difference. Nothing that is already right is cancelled or set again, so there is never a moment in which the
/// reminders are missing (the old "cancel everything, then add it all back" could be cut short if Android froze the app
/// half way). Ids from [reservedFrom] up belong to the app's own live notifications and are never touched.
ReminderDiff diffReminders({
  required Map<int, String?> pending,
  required List<PlannedReminder> wanted,
  required String Function(PlannedReminder) signatureOf,
  int reservedFrom = 9000,
}) {
  final byId = {for (final r in wanted) r.id: r};
  return ReminderDiff(
    cancel: [
      for (final id in pending.keys)
        if (id < reservedFrom && !byId.containsKey(id)) id,
    ],
    schedule: [
      for (final r in byId.values)
        if (pending[r.id] != signatureOf(r)) r,
    ],
  );
}

/// One line for Settings about the reminders the phone holds, against the number that should be set.
String reminderStatusText({required int expected, required int scheduled, required bool notificationsAllowed}) {
  if (expected == 0) return 'No reminders are switched on.';
  if (!notificationsAllowed) {
    return 'Notifications are blocked, so none of the $expected reminders will show.';
  }
  if (scheduled >= expected) {
    return expected == 1 ? 'The reminder is set on this phone.' : 'All $expected reminders are set on this phone.';
  }
  return '$scheduled of $expected reminders are set on this phone. Tap to set the rest again.';
}
