import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/notifications/notification_gateway.dart';
import '../../../core/notifications/reminder_planner.dart';
import '../../../core/notifications/reminder_settings.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/settings/app_prefs.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import 'server_card.dart';
import 'settings_common.dart';

/// Opens the clock and returns minutes after midnight, or null when cancelled.
Future<void> _pickMinutes(BuildContext context, int minutes, void Function(int) save) async {
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
  );
  if (t != null) save(t.hour * 60 + t.minute);
}

/// Seven day buttons, Monday first. [mask] has bit 0 for Monday. With [single] picking a day replaces the choice.
class DaysRow extends StatelessWidget {
  const DaysRow({super.key, required this.mask, required this.onChanged, this.single = false, this.keyPrefix = 'day'});

  final int mask;
  final ValueChanged<int> onChanged;
  final bool single;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Row(
      children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              key: Key('$keyPrefix-$i'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => onChanged(single ? (1 << i) : (mask ^ (1 << i))),
              child: Container(
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: mask & (1 << i) != 0 ? p.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: mask & (1 << i) != 0 ? p.primary : p.divider),
                ),
                child: Text(
                  letters[i],
                  style: TextStyle(
                    color: mask & (1 << i) != 0 ? p.onPrimary : p.muted,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

Future<int?> _chooseNumber(BuildContext context, String title, List<int> values, int current, String Function(int) label) {
  return showDialog<int>(
    context: context,
    builder: (_) => SimpleDialog(
      title: Text(title),
      children: [
        for (final v in values)
          SimpleDialogOption(
            key: Key('choice-$v'),
            onPressed: () => Navigator.of(context).pop(v),
            child: Text(label(v), style: TextStyle(fontWeight: v == current ? FontWeight.w800 : FontWeight.w400)),
          ),
      ],
    ),
  );
}

class TrainingSettingsPage extends ConsumerWidget {
  const TrainingSettingsPage({super.key});

  static const _restChoices = [30, 45, 60, 75, 90, 120, 150, 180, 240, 300];
  static const _ranges = [(3, 5), (5, 8), (6, 10), (8, 12), (10, 15), (12, 15), (15, 20)];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final s = ref.watch(reminderSettingsProvider);
    final n = ref.read(reminderSettingsProvider.notifier);
    final prefs = ref.watch(appPrefsProvider);
    final prefsN = ref.read(appPrefsProvider.notifier);
    return SettingsPage(
      title: 'Workout & training',
      subtitle: 'Splits, schedule, equipment',
      children: [
        SettingsCard(
          children: [
            RowList([
              PlainRow(
                'Workout split',
                sub: 'Manage current and past splits',
                chevron: true,
                onTap: () => context.go(AppRoutes.training),
              ),
              PlainRow(
                'Equipment',
                sub: 'Available equipment and alternatives',
                chevron: true,
                onTap: () => context.go(AppRoutes.training),
              ),
            ]),
          ],
        ),
        SettingsCard(
          title: 'Training schedule',
          children: [
            DaysRow(mask: s.trainingDays, onChanged: n.setTrainingDays),
            const SizedBox(height: 8),
            Divider(color: p.divider),
            PlainRow(
              'Reminder time',
              key: const Key('workout-reminder-time'),
              sub: 'Workout reminders repeat on these days',
              value: reminderClock(s.workoutMinutes),
              chevron: true,
              onTap: () => _pickMinutes(context, s.workoutMinutes, n.setWorkoutMinutes),
            ),
          ],
        ),
        SettingsCard(
          children: [
            const _SectionLabel('Defaults for new exercises'),
            RowList([
              PlainRow(
                'Default rest',
                key: const Key('default-rest'),
                sub: 'Between sets',
                value: '${prefs.restSeconds} s',
                chevron: true,
                onTap: () async {
                  final v = await _chooseNumber(context, 'Default rest', _restChoices, prefs.restSeconds, (v) => '$v s');
                  if (v != null) prefsN.setRestSeconds(v);
                },
              ),
              PlainRow(
                'Rep range',
                key: const Key('default-reps'),
                sub: 'Default for new exercises',
                value: prefs.repRangeText,
                chevron: true,
                onTap: () async {
                  final v = await _chooseNumber(
                    context,
                    'Rep range',
                    [for (var i = 0; i < _ranges.length; i++) i],
                    _ranges.indexWhere((r) => r.$1 == prefs.repMin && r.$2 == prefs.repMax),
                    (i) => '${_ranges[i].$1}–${_ranges[i].$2}',
                  );
                  if (v != null) prefsN.setRepRange(_ranges[v].$1, _ranges[v].$2);
                },
              ),
              ToggleRow(
                key: const Key('toggle-warmup'),
                title: 'Warm-up sets',
                subtitle: 'Start each workout with the warm-up switch on',
                value: prefs.warmupDefault,
                onChanged: prefsN.setWarmupDefault,
              ),
            ]),
          ],
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(color: p.muted, fontSize: 15, letterSpacing: 0.8),
      ),
    );
  }
}

/// Whether Android lets reminders arrive on the exact minute; a tap opens the system screen that allows it.
class _ExactAlarmRow extends ConsumerStatefulWidget {
  const _ExactAlarmRow();

  @override
  ConsumerState<_ExactAlarmRow> createState() => _ExactAlarmRowState();
}

class _ExactAlarmRowState extends ConsumerState<_ExactAlarmRow> {
  bool? _exact;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final v = await ref.read(notificationGatewayProvider).canScheduleExact();
    if (mounted) setState(() => _exact = v);
  }

  @override
  Widget build(BuildContext context) {
    return PlainRow(
      'Exact reminder timing',
      key: const Key('exact-alarm-row'),
      sub: _exact == true
          ? 'On. Reminders arrive on the minute, even when the phone is resting.'
          : 'Off. Android may delay reminders. Tap to allow "Alarms & reminders" for ShaktiKram.',
      chevron: _exact != true,
      onTap: _exact == true
          ? null
          : () async {
              await ref.read(notificationGatewayProvider).requestExactAlarms();
              await _load();
              // Re-plan so the reminders are set again with exact timing.
              ref.read(reminderSettingsProvider.notifier).setWorkoutMinutes(ref.read(reminderSettingsProvider).workoutMinutes);
            },
    );
  }
}

/// Notifications and the rest timer. Every choice is saved on the phone and used by the reminders and the workout screen.
class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({super.key});

  Future<void> _test(BuildContext context, WidgetRef ref) async {
    final gateway = ref.read(notificationGatewayProvider);
    final messenger = ScaffoldMessenger.of(context);
    final allowed = await gateway.requestPermission();
    await gateway.showNow('ShaktiKram', 'Reminders are working.');
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          allowed
              ? 'Test notification sent.'
              : 'Notifications are blocked. Allow them for ShaktiKram in the phone\'s Settings > Apps > Notifications.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // final p = context.pal;
    final s = ref.watch(reminderSettingsProvider);
    final n = ref.read(reminderSettingsProvider.notifier);
    final prefs = ref.watch(appPrefsProvider);
    final prefsN = ref.read(appPrefsProvider.notifier);
    return SettingsPage(
      title: 'Notifications',
      subtitle: 'Reminders and timers',
      children: [
        SettingsCard(
          children: [
            RowList([
              ToggleRow(
                key: const Key('toggle-Workout reminders'),
                title: 'Workout reminders',
                subtitle: 'On your training days (set under Workout & training)',
                value: s.workout,
                onChanged: n.setWorkout,
              ),
              ToggleRow(
                key: const Key('toggle-Leave for gym'),
                title: 'Leave for gym',
                subtitle: 'Nudge $leaveBeforeMinutes minutes before',
                value: s.leaveForGym,
                onChanged: n.setLeaveForGym,
              ),
              ToggleRow(
                key: const Key('toggle-Supplements'),
                title: 'Supplements',
                subtitle: 'Every day at ${reminderClock(s.supplementMinutes)}',
                value: s.supplements,
                onChanged: n.setSupplements,
              ),
              ToggleRow(
                key: const Key('toggle-Water'),
                title: 'Water',
                subtitle: 'Every 2 hours, 9 am to 9 pm',
                value: s.water,
                onChanged: n.setWater,
              ),
              ToggleRow(
                key: const Key('toggle-Reassessment'),
                title: 'Reassessment',
                subtitle: 'Sundays at 10:00 am',
                value: s.reassessment,
                onChanged: n.setReassessment,
              ),
            ]),
          ],
        ),
        SettingsCard(
          title: 'Times',
          children: [
            RowList([
              PlainRow(
                'Workout time',
                sub: 'When your training day reminder arrives',
                value: reminderClock(s.workoutMinutes),
                chevron: true,
                onTap: () => _pickMinutes(context, s.workoutMinutes, n.setWorkoutMinutes),
              ),
              PlainRow(
                'Supplement time',
                sub: 'Daily supplement reminder',
                value: reminderClock(s.supplementMinutes),
                chevron: true,
                onTap: () => _pickMinutes(context, s.supplementMinutes, n.setSupplementMinutes),
              ),
            ]),
          ],
        ),
        SettingsCard(
          title: 'Sync reminder',
          children: [
            ToggleRow(
              key: const Key('toggle-Sync reminder'),
              title: 'Remind me to sync',
              subtitle: 'Only when changes are saved on the phone and not yet on the laptop',
              value: s.syncReminder,
              onChanged: n.setSyncReminder,
            ),
            if (s.syncReminder) ...[
              const SizedBox(height: 10),
              PillTabs(
                labels: const ['Daily', 'Weekly', 'Custom'],
                index: s.syncMode.index,
                container: true,
                onChanged: (i) {
                  final mode = SyncReminderMode.values[i];
                  n.setSyncMode(mode);
                  // Weekly is exactly one day: keep the first chosen day.
                  if (mode == SyncReminderMode.weekly && s.syncDays != 0) {
                    final lowest = s.syncDays & -s.syncDays;
                    n.setSyncDays(lowest);
                  }
                  if (mode != SyncReminderMode.daily && s.syncDays == 0) n.setSyncDays(1 << 6);
                },
              ),
              if (s.syncMode != SyncReminderMode.daily) ...[
                const SizedBox(height: 12),
                DaysRow(
                  keyPrefix: 'sync-day',
                  mask: s.syncDays,
                  single: s.syncMode == SyncReminderMode.weekly,
                  onChanged: (m) => n.setSyncDays(m == 0 ? s.syncDays : m),
                ),
              ],
              const SizedBox(height: 8),
              PlainRow(
                'Reminder time',
                key: const Key('sync-reminder-time'),
                value: reminderClock(s.syncMinutes),
                chevron: true,
                onTap: () => _pickMinutes(context, s.syncMinutes, n.setSyncMinutes),
              ),
            ],
          ],
        ),
        SettingsCard(
          title: 'Reliability',
          children: [
            RowList([
              const _ExactAlarmRow(),
              const PlainRow(
                'Keep reminders working',
                sub: 'In the phone\'s Settings > Apps > ShaktiKram > Battery, choose Unrestricted so reminders still arrive when the app has not been opened for days.',
              ),
              PlainRow(
                'Send a test notification',
                sub: 'Check that sound and pop-ups work on this phone',
                chevron: true,
                onTap: () => _test(context, ref),
              ),
            ]),
          ],
        ),
        const _SectionLabel('Rest timer'),
        SettingsCard(
          children: [
            RowList([
              ToggleRow(
                key: const Key('toggle-rest-sound'),
                title: 'Sound',
                subtitle: 'Play a sound when rest ends',
                value: prefs.restSound,
                onChanged: prefsN.setRestSound,
              ),
              ToggleRow(
                key: const Key('toggle-rest-vibration'),
                title: 'Vibration',
                subtitle: 'Vibrate when rest ends',
                value: prefs.restVibration,
                onChanged: prefsN.setRestVibration,
              ),
            ]),
          ],
        ),
      ],
    );
  }
}

/// Theme and units. The theme works now; units are metric only. The lock is under Security.
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final mode = ref.watch(themeModeProvider);
    const labels = ['Dark', 'Light', 'System'];
    const modes = [ThemeMode.dark, ThemeMode.light, ThemeMode.system];
    return SettingsPage(
      title: 'Appearance',
      subtitle: 'Theme and units',
      children: [
        SettingsCard(
          title: 'Theme',
          children: [
            PillTabs(
              labels: labels,
              index: modes.indexOf(mode),
              container: true,
              onChanged:
                  (i) => ref.read(themeModeProvider.notifier).set(modes[i]),
            ),
          ],
        ),
        SettingsCard(
          title: 'Units',
          children: [
            PillTabs(
              labels: const ['Metric', 'Imperial · Soon'],
              index: 0,
              container: true,
              onChanged:
                  (i) =>
                      i == 1
                          ? ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Imperial units are coming soon.'),
                            ),
                          )
                          : null,
            ),
            const SizedBox(height: 10),
            Text('kg, cm, km', style: TextStyle(color: p.muted, fontSize: 15)),
          ],
        ),
      ],
    );
  }
}

/// Sync, backups and exports.
class DataSyncPage extends StatelessWidget {
  const DataSyncPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: 'Data & sync',
      subtitle: 'Sync, export and backup',
      children: [
        const SyncCard(detailed: true),
        const ServerCard(),
        debugSyncCheck(),
        const BackupBanner(),
        SettingsCard(
          children: [
            RowList([
              PlainRow(
                'Sync issues',
                sub: 'Changes that need attention, and recovery options',
                chevron: true,
                onTap: () => context.push(AppRoutes.settingsSyncIssues),
              ),
              PlainRow(
                'Export data',
                sub: 'Download a report as Excel or PDF',
                chevron: true,
                onTap: () => context.go('${AppRoutes.reports}?tab=export'),
              ),
              PlainRow(
                'Backup & data export',
                sub: 'Full backup, CSV export, check a file',
                chevron: true,
                onTap: () => context.push(AppRoutes.backup),
              ),
            ]),
          ],
        ),
      ],
    );
  }
}

/// The owner account, this device, the devices that can use the data, sign out and clearing data.
class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final session = ref.watch(sessionControllerProvider);
    final email = session.email;
    return SettingsPage(
      title: 'Account',
      subtitle: 'Owner and devices',
      children: [
        SettingsCard(
          children: [
            RowList([
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Owner account',
                            style: TextStyle(color: p.text, fontSize: 19),
                          ),
                          Text(
                            _show ? (email ?? 'Signed in') : maskedEmail(email),
                            style: TextStyle(color: p.muted, fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                    InkWell(
                      key: const Key('show-email'),
                      onTap: () => setState(() => _show = !_show),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(
                          _show ? 'Hide' : 'Show',
                          style: TextStyle(color: p.link, fontSize: 16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              PlainRow(
                'This device',
                sub: session.deviceLabel ?? defaultDeviceLabel,
              ),
              PlainRow(
                'Manage devices',
                sub: 'See and remove phones that can use your data',
                chevron: true,
                onTap: () => context.go(AppRoutes.devices),
              ),
            ]),
          ],
        ),
        const SignOutAndDanger(),
      ],
    );
  }
}
