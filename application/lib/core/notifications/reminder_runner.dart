import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../sync/sync_status.dart';
import 'notification_gateway.dart';
import 'reminder_planner.dart';
import 'reminder_settings.dart';

/// Settings raises this to ask for the reminders to be checked and set again now ("Set them again").
final reminderRefreshProvider = StateProvider<int>((ref) => 0);

/// Keeps the phone's pending notifications in line with Settings: when the app is ready, when a reminder switch, day or
/// time changes, when changes start or stop waiting to be synced (for the sync reminder), and whenever the app comes
/// forward or goes away. Every reminder repeats, so the phone keeps firing them even if the app is not opened again for
/// a long time. Wrapped around the app in `main.dart` only, so tests never start it.
class ReminderRunner extends ConsumerStatefulWidget {
  const ReminderRunner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ReminderRunner> createState() => _ReminderRunnerState();
}

class _ReminderRunnerState extends ConsumerState<ReminderRunner> with WidgetsBindingObserver {
  bool _asked = false;
  bool _busy = false;
  bool _again = false;

  bool get _ready => ref.read(sessionControllerProvider).phase == SessionPhase.ready;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.paused) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted || !_ready) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final gateway = ref.read(notificationGatewayProvider);
      final settings = ref.read(reminderSettingsProvider);
      if (!_asked && settings.anyOn) {
        _asked = true;
        await gateway.requestPermission();
      }
      final pending = ref.read(syncStatusProvider).pendingCount;
      await gateway.replaceAll(planReminders(settings: settings, now: DateTime.now(), pendingChanges: pending));
    } catch (e) {
      debugPrint('Reminders were not updated: $e');
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        unawaited(_refresh());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ReminderSettings>(reminderSettingsProvider, (_, __) => _refresh());
    ref.listen<int>(reminderRefreshProvider, (_, __) => _refresh());
    ref.listen<SessionPhase>(
      sessionControllerProvider.select((s) => s.phase),
      (_, next) {
        if (next == SessionPhase.ready) _refresh();
      },
    );
    // The sync reminder exists only while something is waiting, so it is added or removed when that changes.
    ref.listen<bool>(syncStatusProvider.select((s) => s.pendingCount > 0), (_, __) => _refresh());
    return widget.child;
  }
}
