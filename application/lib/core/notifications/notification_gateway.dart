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
/// Payload of the notification the owner tapped (set from `onDidReceiveNotificationResponse`, or from the launch
/// notification at cold start). The app shell reads it once and clears it. Skills milestone payloads are `skills:<key>`.
/// True when a notification payload belongs to Skills (either a milestone alert `skills:<key>`
/// or a scheduled practice nudge whose signature uses the `skills_reminders` channel).
bool isSkillsNotificationPayload(String payload) =>
    payload.startsWith('skills:') || payload.startsWith('v1|${ReminderChannel.skills.id}|');

final ValueNotifier<String?> tappedNotificationPayload = ValueNotifier<String?>(null);

abstract class NotificationGateway {
  Future<void> init();

  /// Asks Android for permission to show notifications (Android 13+). Returns whether they are allowed.
  Future<bool> requestPermission();

  /// Brings the phone's reminder alarms in line with [reminders]: only what is missing or different is set, only what is
  /// no longer wanted is removed. Alarms that are already right are left alone, so this is safe to call as often as
  /// needed (and is never half done if the app is stopped in the middle).
  Future<void> replaceAll(List<PlannedReminder> reminders);

  /// Whether Android lets the app show notifications at all (the Android 13+ permission and the app's notification switch).
  Future<bool> notificationsAllowed();

  /// How many reminder alarms the phone holds right now (not counting the rest alert or other live notifications).
  Future<int> scheduledReminderCount();

  /// Shows an immediate notification. When [id] is omitted, uses id 9000 (the test notification).
  /// One-off skill milestone notifications pass ids in 8000-8999, [channel]: [ReminderChannel.skills], and [payload].
  Future<void> showNow(
    String title,
    String body, {
    int? id,
    String? payload,
    ReminderChannel? channel,
  });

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
  Future<bool> notificationsAllowed() async => false;

  @override
  Future<int> scheduledReminderCount() async => 0;

  @override
  Future<void> showNow(
    String title,
    String body, {
    int? id,
    String? payload,
    ReminderChannel? channel,
  }) async {}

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
      onDidReceiveNotificationResponse: (r) {
        final payload = r.payload;
        if (payload != null && isSkillsNotificationPayload(payload)) tappedNotificationPayload.value = payload;
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final launchPayload = launch?.notificationResponse?.payload;
    if ((launch?.didNotificationLaunchApp ?? false) && launchPayload != null && isSkillsNotificationPayload(launchPayload)) {
      tappedNotificationPayload.value = launchPayload;
    }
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
    // A repeating reminder means "this clock time in the phone's zone", so the zone is read again every time: after
    // travelling or a daylight-saving change the signature changes and the reminders are set again for the new zone.
    try {
      tz.setLocalLocation(await _localLocation());
    } catch (e) {
      debugPrint('Time zone not refreshed: $e');
    }
    // Exact, even in battery saver / Doze, when Android allows it; otherwise the phone may deliver a few minutes (or, in
    // deep sleep, much) later. Either way the reminders are repeating alarms the phone keeps without the app.
    final exact = await canScheduleExact();
    final zone = tz.local.name;
    final pending = {for (final p in await _plugin.pendingNotificationRequests()) p.id: p.payload};
    // Only the difference is applied. The app's own live notifications (rest timer, ids from reservedNotificationIdStart)
    // are never part of it, so putting the app in the background never cancels a running rest alert.
    final diff = diffReminders(
      pending: pending,
      wanted: reminders,
      signatureOf: (r) => reminderSignature(r, exact: exact, zone: zone),
      reservedFrom: reservedNotificationIdStart,
    );
    for (final id in diff.cancel) {
      try {
        await _plugin.cancel(id);
      } catch (e) {
        debugPrint('Could not cancel reminder $id: $e');
      }
    }
    for (final r in diff.schedule) {
      await _scheduleReminder(r, exact: exact, zone: zone);
    }
  }

  /// Sets one reminder. If Android refuses the exact alarm (the permission was taken away a moment ago), the reminder is
  /// still set, as an alarm that may arrive a little late, rather than being lost. Its stored signature then says
  /// "not exact", so the next refresh tries the exact one again.
  Future<void> _scheduleReminder(PlannedReminder r, {required bool exact, required String zone}) async {
    for (final useExact in exact ? [true, false] : [false]) {
      try {
        await _plugin.zonedSchedule(
          r.id,
          r.title,
          r.body,
          tz.TZDateTime.from(r.at, tz.local),
          _details(r.channel),
          androidScheduleMode: useExact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
          payload: reminderSignature(r, exact: useExact, zone: zone),
          matchDateTimeComponents: switch (r.repeat) {
            ReminderRepeat.none => null,
            ReminderRepeat.daily => DateTimeComponents.time,
            ReminderRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
          },
        );
        return;
      } catch (e) {
        debugPrint('Could not schedule reminder ${r.id} (${useExact ? 'exact' : 'inexact'}): $e');
      }
    }
  }

  @override
  Future<bool> notificationsAllowed() async {
    await init();
    try {
      return await _android?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<int> scheduledReminderCount() async {
    await init();
    try {
      return (await _plugin.pendingNotificationRequests()).where((p) => p.id < reservedNotificationIdStart).length;
    } catch (_) {
      return 0;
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
  Future<void> showNow(
    String title,
    String body, {
    int? id,
    String? payload,
    ReminderChannel? channel,
  }) async {
    await init();
    await _plugin.show(
      id ?? 9000,
      title,
      body,
      _details(channel ?? ReminderChannel.test),
      payload: payload,
    );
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
