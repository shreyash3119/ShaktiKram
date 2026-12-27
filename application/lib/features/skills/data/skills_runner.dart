import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/sync/sync_status.dart';
import 'skills_providers.dart';

/// Keeps active skills' milestone events and notifications up to date after workout completions,
/// history corrections/deletions, sync pulls, and app resume — completely off the UI path.
///
/// Zero startup cost when no skill is active: checks `hasTrackedSkills()` before even loading the KB.
/// Inactive, paused, and stopped skills are never evaluated, written, or notified.
class SkillsRunner extends ConsumerStatefulWidget {
  const SkillsRunner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SkillsRunner> createState() => _SkillsRunnerState();
}

class _SkillsRunnerState extends ConsumerState<SkillsRunner> with WidgetsBindingObserver {
  bool _busy = false;
  bool _again = false;
  Timer? _debounce;

  bool get _ready => ref.read(sessionControllerProvider).phase == SessionPhase.ready;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _schedule() {
    if (!mounted || !_ready) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => unawaited(_run()));
  }

  Future<void> _run() async {
    if (!mounted || !_ready) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      // Fast exit when no skill has been started (avoids loading KB assets unnecessarily).
      final hasTracked = await ref.read(skillsRepositoryProvider).hasTrackedSkills();
      if (!hasTracked) return;
      final service = await ref.read(skillsServiceProvider.future);
      await service.reevaluateActiveSkills();
    } catch (e) {
      debugPrint('Skills re-evaluation skipped: $e');
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        _schedule();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Re-evaluate after any local write (workout finish, set edit/delete, bodyweight log) or sync pull.
    ref.listen<int>(dataRevisionProvider, (_, __) => _schedule());
    ref.listen<SessionPhase>(
      sessionControllerProvider.select((s) => s.phase),
      (_, next) {
        if (next == SessionPhase.ready) _schedule();
      },
    );
    return widget.child;
  }
}
