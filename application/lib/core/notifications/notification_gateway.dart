import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_planner.dart';

/// Notification ids from here up belong to the app's own live notifications (test, rest timer, and later the workout
/// notification). Reminders use ids below this (see `reminder_planner.dart`), and replacing the reminders never touches
/// these.
const reservedNotificationIdStart = 9000;

/// The one notification that tells the rest is over. Scheduling it again replaces it, so a skipped, extended or restarted
/// rest never leaves an old one behind.
const restNotificationId = 9101;

/// The channel for the rest-over alert: the sound and vibration choices from Settings > Notifications > Rest timer.
/// Android fixes a channel's sound and vibration when it is created, so each combination is its own channel. Null when
/// both are off (nothing is scheduled then).
String? restChannelId({required bool sound, required bool vibrate}) {
  if (sound && vibrate) return 'rest_timer';
  if (sound) return 'rest_timer_sound';
  if (vibrate) return 'rest_timer_vibrate';
  return null;
}

/// The phone's notification system. [LocalNotificationGateway] is the real one; tests and unconfigured runs use
/// [NoNotificationGateway].
abstract class NotificationGateway {
  Future<void> init();

  /// Asks Android for permission to show notifications (Android 13+). Returns whether they are allowed.
  Future<bool> requestPermission();

  /// Replaces everything pending with [reminders].
  Future<void> replaceAll(List<PlannedReminder> reminders);

  Future<void> showNow(String title, String body);

  /// Rings at [at], even if the app is closed or the screen is locked: an alarm kept by Android, not a timer in the app.
  /// Replaces any earlier rest alert. Does nothing when both [sound] and [vibrate] are off.
  Future<void> scheduleRestEnd(DateTime at, {required String title, required String body, bool sound = true, bool vibrate = true});

  /// Removes the pending (and any shown) rest alert.
  Future<void> cancelRestEnd();

  /// Whether Android lets the app fire reminders at the exact minute (Android 12+ needs "Alarms & reminders").
  Future<bool> canScheduleExact();

  /// Opens Android's "Alarms & reminders" screen for the app. Returns whether exact reminders are now allowed.
  Future<bool> requestExactAlarms();
}

class NoNotificationGateway implements NotificationGateway {
  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {}

  @override
  Future<void> showNow(String title, String body) async {}

  @override
  Future<void> scheduleRestEnd(DateTime at, {required String title, required String body, bool sound = true, bool vibrate = true}) async {}

  @override
  Future<void> cancelRestEnd() async {}

  @override
  Future<bool> canScheduleExact() async => false;

  @override
  Future<bool> requestExactAlarms() async => false;
}

final notificationGatewayProvider = Provider<NotificationGateway>((ref) => NoNotificationGateway());

class LocalNotificationGateway implements NotificationGateway {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(await _localLocation());
    await _plugin.initialize(
      const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    for (final c in ReminderChannel.values) {
      // High importance: sound and a pop-up (heads-up) banner, like other apps.
      await _android?.createNotificationChannel(
        AndroidNotificationChannel(c.id, c.label, description: c.description, importance: Importance.high),
      );
    }
    // The rest-over alert: one channel per sound / vibration combination (see restChannelId).
    for (final c in const [
      ('rest_timer', 'Rest timer', true, true),
      ('rest_timer_sound', 'Rest timer (sound only)', true, false),
      ('rest_timer_vibrate', 'Rest timer (vibration only)', false, true),
    ]) {
      await _android?.createNotificationChannel(
        AndroidNotificationChannel(
          c.$1,
          c.$2,
          description: 'Tells you when the rest between sets is over',
          importance: Importance.high,
          playSound: c.$3,
          enableVibration: c.$4,
        ),
      );
    }
    _ready = true;
  }

  /// The phone's own time zone. If it cannot be read, a zone with the same current offset is used, so reminders still
  /// fire at the right clock time.
  Future<tz.Location> _localLocation() async {
    try {
      // Older versions of the plugin return the name as a String, newer ones an object with an `identifier`.
      final dynamic zone = await FlutterTimezone.getLocalTimezone();
      final name = zone is String ? zone : (zone as dynamic).identifier as String;
      return tz.getLocation(name);
    } catch (e) {
      debugPrint('Time zone lookup failed, matching by offset: $e');
      final offset = DateTime.now().timeZoneOffset;
      for (final l in tz.timeZoneDatabase.locations.values) {
        if (l.timeZone(DateTime.now().millisecondsSinceEpoch).offset == offset.inMilliseconds) return l;
      }
      return tz.UTC;
    }
  }

  NotificationDetails _details(ReminderChannel c) => NotificationDetails(
    android: AndroidNotificationDetails(
      c.id,
      c.label,
      channelDescription: c.description,
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
    ),
  );

  @override
  Future<bool> requestPermission() async {
    await init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {
    await init();
    // Only the reminders are replaced. The app's own live notifications (rest timer, ids from reservedNotificationIdStart)
    // are left alone, so putting the app in the background never cancels a running rest alert.
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (p.id < reservedNotificationIdStart) await _plugin.cancel(p.id);
    }
    // Exact, even in battery saver / Doze, when Android allows it; otherwise the phone may deliver a few minutes (or, in
    // deep sleep, much) later. Either way the reminders are repeating alarms the phone keeps without the app.
    final mode = await canScheduleExact() ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle;
    for (final r in reminders) {
      try {
        await _plugin.zonedSchedule(
          r.id,
          r.title,
          r.body,
          tz.TZDateTime.from(r.at, tz.local),
          _details(r.channel),
          androidScheduleMode: mode,
          matchDateTimeComponents: switch (r.repeat) {
            ReminderRepeat.none => null,
            ReminderRepeat.daily => DateTimeComponents.time,
            ReminderRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
          },
        );
      } catch (e) {
        debugPrint('Could not schedule reminder ${r.id}: $e');
      }
    }
  }

  @override
  Future<void> scheduleRestEnd(DateTime at, {required String title, required String body, bool sound = true, bool vibrate = true}) async {
    final channel = restChannelId(sound: sound, vibrate: vibrate);
    if (channel == null) {
      await cancelRestEnd();
      return;
    }
    await init();
    try {
      final mode = await canScheduleExact() ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle;
      await _plugin.zonedSchedule(
        restNotificationId,
        title,
        body,
        tz.TZDateTime.from(at, tz.local),
        NotificationDetails(
          android: AndroidNotificationDetails(
            channel,
            'Rest timer',
            channelDescription: 'Tells you when the rest between sets is over',
            importance: Importance.high,
            priority: Priority.high,
            playSound: sound,
            enableVibration: vibrate,
            timeoutAfter: 120000,
          ),
        ),
        androidScheduleMode: mode,
      );
    } catch (e) {
      debugPrint('Could not schedule the rest alert: $e');
    }
  }

  @override
  Future<void> cancelRestEnd() async {
    await init();
    try {
      await _plugin.cancel(restNotificationId);
    } catch (e) {
      debugPrint('Could not cancel the rest alert: $e');
    }
  }

  @override
  Future<void> showNow(String title, String body) async {
    await init();
    await _plugin.show(9000, title, body, _details(ReminderChannel.test));
  }

  @override
  Future<bool> canScheduleExact() async {
    await init();
    try {
      return await _android?.canScheduleExactNotifications() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestExactAlarms() async {
    await init();
    try {
      return await _android?.requestExactAlarmsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }
}
