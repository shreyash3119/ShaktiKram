import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/routing/app_router.dart';
import '../data/live_workout.dart';
import '../data/live_workout_actions.dart';
import '../data/training_providers.dart';
import '../data/workout_notification.dart';

/// The ongoing workout notification, worked out from the saved workout. Recomputed when the session, its exercises or sets,
/// the exercise library or the saved pause / rest / open exercise change. Null when no workout is running.
final workoutNotificationStateProvider =
    FutureProvider<WorkoutNotificationState?>((ref) async {
      ref.watch(liveWorkoutRevisionProvider);
      final session = await ref.watch(activeSessionProvider.future);
      if (session == null) return null;
      final detail = await ref.watch(sessionDetailProvider(session.id).future);
      if (detail == null) return null;
      final library = await ref.watch(exerciseLibraryProvider.future);
      final live = await ref
          .read(liveWorkoutServiceProvider)
          .load(session.id)
          .catchError((Object _) => null as LiveWorkout?);
      return buildWorkoutNotificationState(
        detail: detail,
        live: live,
        exerciseNames: {for (final e in library) e.id: e.name},
        now: DateTime.now(),
      );
    });

/// Keeps Android's ongoing workout notification in line with the running workout, and carries out its actions. Sits above
/// the app like the sync and reminder runners. It never keeps the workout itself: that is the saved state, so a workout
/// is always recoverable if Android ends this process or the service.
///
/// Quick actions (pause, resume, +15 s, +30 s, skip rest) go straight here while the app runs, without opening a screen.
/// If the workout screen is open it performs them (it holds the pause and rest in memory); otherwise they are applied to the
/// saved state ([LiveWorkoutActions]), exactly as the screen's own buttons would. Open and Finish open the workout screen;
/// Finish also shows its usual confirmation, so nothing is finished by one tap. Discard is not offered. The app lock covers
/// the screens as always.
class WorkoutNotificationRunner extends ConsumerStatefulWidget {
  const WorkoutNotificationRunner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WorkoutNotificationRunner> createState() =>
      _WorkoutNotificationRunnerState();
}

class _WorkoutNotificationRunnerState
    extends ConsumerState<WorkoutNotificationRunner> {
  Map<String, Object?>? _last;
  bool _active = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final gateway = ref.read(workoutNotificationGatewayProvider);
    // The action that opened the app comes first (taken once), then the app starts listening for quick actions.
    final launch = await gateway.takeLaunchAction();
    await gateway.listen(_onAction);
    if (launch != null) await _onAction(launch, opened: true);
  }

  void _publish(WorkoutNotificationState? state) {
    final gateway = ref.read(workoutNotificationGatewayProvider);
    if (state == null) {
      if (_active) {
        _active = false;
        _last = null;
        unawaited(gateway.stop());
      }
      return;
    }
    final map = state.toMap();
    if (_active && mapEquals(map, _last)) return;
    _active = true;
    _last = map;
    unawaited(gateway.update(state));
  }

  Future<bool> _onAction(String action, {bool opened = false}) async {
    switch (action) {
      case 'open':
        await _showWorkout();
        return true;
      case 'finish':
        WorkoutScreenRegistry.requestFinish();
        await _showWorkout();
        return true;
      case 'pause':
      case 'resume':
      case 'rest15':
      case 'rest30':
      case 'skipRest':
        final done = await _quick(action);
        // Android had to open the app for this action: show the workout so the result is visible.
        if (opened) await _showWorkout();
        return done;
    }
    return false;
  }

  Future<bool> _quick(String action) async {
    try {
      final screen = WorkoutScreenRegistry.current;
      if (screen != null && await screen.handle(action)) return true;
      final session =
          await ref.read(trainingRepositoryProvider).activeSession();
      if (session == null) return false;
      final actions = ref.read(liveWorkoutActionsProvider);
      return switch (action) {
        'pause' => await actions.pause(session.id),
        'resume' => await actions.resume(session.id),
        'rest15' => await actions.addRest(session.id, 15),
        'rest30' => await actions.addRest(session.id, 30),
        'skipRest' => await actions.skipRest(session.id),
        _ => false,
      };
    } catch (e) {
      debugPrint('Notification action $action failed: $e');
      return false;
    }
  }

  /// Opens the workout screen (unless it is already showing) once the app is signed in and usable.
  Future<void> _showWorkout() async {
    if (ref.read(sessionControllerProvider).phase != SessionPhase.ready) {
      final ready = Completer<void>();
      final sub = ref.listenManual<SessionState>(sessionControllerProvider, (
        _,
        next,
      ) {
        if (next.phase == SessionPhase.ready && !ready.isCompleted) {
          ready.complete();
        }
      });
      await ready.future.timeout(const Duration(seconds: 10), onTimeout: () {});
      sub.close();
    }
    final router = ref.read(routerProvider);
    if (router.routerDelegate.currentConfiguration.uri.path !=
        AppRoutes.session) {
      unawaited(router.push<void>(AppRoutes.session));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<WorkoutNotificationState?>>(
      workoutNotificationStateProvider,
      (_, next) {
        next.whenData(_publish);
      },
    );
    return widget.child;
  }
}
