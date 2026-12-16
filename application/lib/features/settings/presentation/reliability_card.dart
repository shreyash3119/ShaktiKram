import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/background_settings.dart';
import '../../../core/notifications/notification_gateway.dart';
import '../../../core/notifications/reminder_planner.dart';
import '../../../core/notifications/reminder_runner.dart';
import '../../../core/notifications/reminder_settings.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/widgets/cards.dart';
import 'settings_common.dart';

/// Settings > Notifications > Reliability: what Android currently allows (notifications, exact timing, battery and
/// background limits), whether the reminders are really set on the phone, and a shortcut to each system screen where it
/// can be changed. It only reads and explains; nothing is switched on without the owner's tap, and the app never asks
/// Android to exempt it from battery optimisation by itself.
class ReliabilityCard extends ConsumerStatefulWidget {
  const ReliabilityCard({super.key, required this.onTest});

  /// Sends a test notification (owned by the Notifications page).
  final VoidCallback onTest;

  @override
  ConsumerState<ReliabilityCard> createState() => _ReliabilityCardState();
}

class _ReliabilityCardState extends ConsumerState<ReliabilityCard> with WidgetsBindingObserver {
  bool _allowed = true;
  bool _exact = false;
  int _scheduled = 0;
  BackgroundInfo _info = BackgroundInfo.unknown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from a system settings screen: read everything again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final gateway = ref.read(notificationGatewayProvider);
    final allowed = await gateway.notificationsAllowed();
    final exact = await gateway.canScheduleExact();
    final scheduled = await gateway.scheduledReminderCount();
    final info = await ref.read(backgroundSettingsProvider).info();
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _exact = exact;
      _scheduled = scheduled;
      _info = info;
    });
  }

  /// Asks the reminder runner to check and set the reminders again, then shows what the phone holds.
  void _setAgain() {
    ref.read(reminderRefreshProvider.notifier).state++;
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted) _load();
    });
  }

  Future<void> _notifications() async {
    final gateway = ref.read(notificationGatewayProvider);
    final allowed = await gateway.requestPermission();
    if (!allowed) await ref.read(backgroundSettingsProvider).openNotificationSettings();
    await _load();
    if (allowed) _setAgain();
  }

  Future<void> _exactTiming() async {
    await ref.read(notificationGatewayProvider).requestExactAlarms();
    await _load();
    // Set the reminders again so they are rung with exact timing (the difference is applied, nothing is lost).
    _setAgain();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(reminderSettingsProvider);
    final waiting = ref.watch(syncStatusProvider.select((s) => s.pendingCount));
    final expected = planReminders(settings: settings, now: DateTime.now(), pendingChanges: waiting).length;
    final battery = describeBackground(_info);
    final batteryValue = _info.backgroundRestricted == true
        ? 'Restricted'
        : _info.ignoringBatteryOptimizations == true
        ? 'Unrestricted'
        : _info.ignoringBatteryOptimizations == false
        ? 'Standard'
        : null;
    final remindersOk = expected == 0 || (_allowed && _scheduled >= expected);

    return SettingsCard(
      title: 'Reliability',
      children: [
        RowList([
          PlainRow(
            'Notifications',
            key: const Key('notifications-row'),
            sub: _allowed
                ? 'Allowed. Reminders and the rest alert can show.'
                : 'Blocked. Reminders and the rest alert cannot show. Tap to allow them.',
            value: _allowed ? 'On' : 'Blocked',
            chevron: !_allowed,
            onTap: _allowed ? null : _notifications,
          ),
          PlainRow(
            'Exact reminder timing',
            key: const Key('exact-alarm-row'),
            sub: _exact
                ? 'On. Reminders arrive on the minute, even when the phone is resting.'
                : 'Off. Android may delay reminders. Tap to allow "Alarms & reminders" for ShaktiKram.',
            value: _exact ? 'On' : 'Off',
            chevron: !_exact,
            onTap: _exact ? null : _exactTiming,
          ),
          PlainRow(
            'Battery and background',
            key: const Key('battery-row'),
            sub: battery.text,
            value: batteryValue,
            chevron: true,
            onTap: () async {
              final settingsApi = ref.read(backgroundSettingsProvider);
              if (_info.backgroundRestricted == true) {
                await settingsApi.openAppSettings();
              } else {
                await settingsApi.openBatterySettings();
              }
            },
          ),
          PlainRow(
            'Reminders on this phone',
            key: const Key('reminders-row'),
            sub: reminderStatusText(expected: expected, scheduled: _scheduled, notificationsAllowed: _allowed),
            value: expected == 0 ? null : '$_scheduled / $expected',
            chevron: !remindersOk && _allowed,
            onTap: (!remindersOk && _allowed) ? _setAgain : null,
          ),
          PlainRow(
            'Workout and rest alerts',
            key: const Key('rest-alert-row'),
            sub: !_allowed
                ? 'Needs notifications to be allowed.'
                : _exact
                ? 'Ready. The rest alert rings on time, even with the screen locked.'
                : 'Ready, but the rest alert may arrive a little late until exact timing is allowed.',
          ),
          PlainRow(
            'Send a test notification',
            sub: 'Check that sound and pop-ups work on this phone',
            chevron: true,
            onTap: widget.onTest,
          ),
        ]),
      ],
    );
  }
}
