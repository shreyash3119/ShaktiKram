import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/notification_gateway.dart';
import '../../../core/settings/app_prefs.dart';
import 'live_workout.dart';
import 'training_providers.dart';
import 'training_repository.dart';
import 'workout_session_service.dart';

/// Pause, resume and rest changes made from the saved workout alone, for when the workout screen is not open (the
/// notification's quick actions). They write exactly what the screen's own buttons write (the live row, the session's
/// paused status and paused seconds, and the rest-over alert), so the screen restores the same state when it opens.
/// Each one checks the saved state first, so a repeated tap never creates a second change.
class LiveWorkoutActions {
  LiveWorkoutActions({
    required this.live,
    required this.sessions,
    required this.repository,
    required this.scheduleRest,
    required this.cancelRest,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LiveWorkoutService live;
  final WorkoutSessionService sessions;
  final TrainingRepository repository;
  final Future<void> Function(DateTime end) scheduleRest;
  final Future<void> Function() cancelRest;
  final DateTime Function() _clock;

  /// Starts a pause. The start is saved first, so a workout saved as paused always has its start.
  Future<bool> pause(String sessionId) async {
    final s = await repository.session(sessionId);
    if (s == null || !s.isActive) return false;
    if (s.status == 'paused') return true;
    await live.setPausedAt(sessionId, _clock());
    await sessions.setPaused(sessionId, paused: true);
    await cancelRest();
    return true;
  }

  /// Ends a pause: the paused time is added to the workout, and a running rest moves on by the length of the pause.
  Future<bool> resume(String sessionId) async {
    final s = await repository.session(sessionId);
    if (s == null || !s.isActive) return false;
    final row = await live.load(sessionId);
    if (s.status != 'paused') {
      if (row?.pausedAt != null) await live.setPausedAt(sessionId, null); // a pause that did not complete
      return true;
    }
    final at = row?.pausedAt;
    final now = _clock();
    final paused = at == null ? Duration.zero : now.difference(at);
    await sessions.setPaused(sessionId, paused: false, addPausedSeconds: paused.inSeconds);
    await live.setPausedAt(sessionId, null);
    final end = row?.restEndAt;
    if (end != null && at != null) {
      final moved = end.add(paused);
      await live.setRest(sessionId, moved, row!.restTotalSeconds);
      if (moved.isAfter(now)) await scheduleRest(moved);
    }
    return true;
  }

  /// Adds [seconds] to a rest that is running (nothing else: not while paused, not when no rest is running).
  Future<bool> addRest(String sessionId, int seconds) async {
    final s = await repository.session(sessionId);
    if (s == null || !s.isActive || s.status == 'paused') return false;
    final row = await live.load(sessionId);
    final end = row?.restEndAt;
    final now = _clock();
    if (end == null || !end.isAfter(now)) return true;
    final moved = end.add(Duration(seconds: seconds));
    await live.setRest(sessionId, moved, (row!.restTotalSeconds ?? 0) + seconds);
    await scheduleRest(moved);
    return true;
  }

  /// Ends the rest now.
  Future<bool> skipRest(String sessionId) async {
    final s = await repository.session(sessionId);
    if (s == null || !s.isActive) return false;
    final row = await live.load(sessionId);
    if (row?.restEndAt == null) return true;
    await live.setRest(sessionId, null, null);
    await cancelRest();
    return true;
  }
}

final liveWorkoutActionsProvider = Provider<LiveWorkoutActions>((ref) {
  final gateway = ref.watch(notificationGatewayProvider);
  return LiveWorkoutActions(
    live: ref.watch(liveWorkoutServiceProvider),
    sessions: ref.watch(workoutSessionServiceProvider),
    repository: ref.watch(trainingRepositoryProvider),
    scheduleRest: (end) {
      final prefs = ref.read(appPrefsProvider);
      return gateway.scheduleRestEnd(
        end,
        title: 'Rest is over',
        body: 'Time for your next set.',
        sound: prefs.restSound,
        vibrate: prefs.restVibration,
      );
    },
    cancelRest: gateway.cancelRestEnd,
  );
});
