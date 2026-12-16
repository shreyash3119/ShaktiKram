import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'live_workout.dart';
import 'training_repository.dart';

/// What the ongoing workout notification shows. Worked out from the saved workout every time something changes; the
/// notification never holds any state that matters (the workout is in the phone database).
@immutable
class WorkoutNotificationState {
  const WorkoutNotificationState({
    required this.sessionId,
    required this.title,
    required this.startedAt,
    required this.pausedSeconds,
    this.pausedAt,
    this.restEnd,
    this.exercise,
    required this.exerciseNumber,
    required this.exerciseCount,
    required this.exercisesDone,
    required this.setsDone,
  });

  final String sessionId;

  /// The workout's name (or "Workout").
  final String title;
  final DateTime startedAt;

  /// Whole seconds spent paused before the current pause.
  final int pausedSeconds;

  /// When the current pause began; null while the workout runs.
  final DateTime? pausedAt;

  /// When the running rest ends; null when no rest is running (or the workout is paused).
  final DateTime? restEnd;

  /// The open exercise's name.
  final String? exercise;

  /// 1-based place of the open exercise among the workout's exercises (0 when there is none).
  final int exerciseNumber;
  final int exerciseCount;

  /// Exercises with at least one logged set.
  final int exercisesDone;

  /// Working sets logged so far.
  final int setsDone;

  /// What is sent to Android (times as epoch milliseconds).
  Map<String, Object?> toMap() => {
    'title': title,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'pausedSeconds': pausedSeconds,
    'pausedAt': pausedAt?.millisecondsSinceEpoch,
    'restEnd': restEnd?.millisecondsSinceEpoch,
    'exercise': exercise,
    'exerciseNumber': exerciseNumber,
    'exerciseCount': exerciseCount,
    'exercisesDone': exercisesDone,
    'setsDone': setsDone,
  };
}

/// The notification's content for a running workout. Pure.
/// - A pause counts only when the workout is saved as paused AND its start is known.
/// - A rest counts only while it is still running and the workout is not paused.
/// - The open exercise is the one the screen last had open; if none was saved, the first one with no sets, else the last.
WorkoutNotificationState buildWorkoutNotificationState({
  required SessionDetail detail,
  required LiveWorkout? live,
  required Map<String, String> exerciseNames,
  required DateTime now,
}) {
  final s = detail.session;
  final paused = s.status == 'paused' && live?.pausedAt != null;
  final end = live?.restEndAt;
  final restEnd = (!paused && end != null && end.isAfter(now)) ? end : null;

  final all = detail.exercises;
  final counted = [
    for (final e in all)
      if (!e.exercise.isSkipped) e,
  ];
  final savedId = live?.currentExerciseId;
  SessionExerciseDetail? current;
  if (savedId != null) {
    for (final e in counted) {
      if (e.exercise.id == savedId) current = e;
    }
  }
  current ??= counted.where((e) => e.sets.isEmpty).firstOrNull;
  current ??= counted.isEmpty ? null : counted.last;
  final number = current == null ? 0 : counted.indexOf(current) + 1;
  final name = (s.name ?? '').trim();

  return WorkoutNotificationState(
    sessionId: s.id,
    title: name.isEmpty ? 'Workout' : name,
    startedAt: s.startedAt,
    pausedSeconds: s.pausedSeconds,
    pausedAt: paused ? live!.pausedAt : null,
    restEnd: restEnd,
    exercise: current == null ? null : exerciseNames[current.exercise.exerciseId],
    exerciseNumber: number,
    exerciseCount: counted.length,
    exercisesDone: counted.where((e) => e.sets.isNotEmpty).length,
    setsDone: detail.summary.workingSets,
  );
}

/// The ongoing workout notification and its quick actions, on Android. Only [MethodChannelWorkoutNotificationGateway]
/// talks to the phone; tests and unconfigured runs use [NoWorkoutNotificationGateway].
abstract class WorkoutNotificationGateway {
  /// Shows or updates the notification (starting the foreground service when a workout begins).
  Future<void> update(WorkoutNotificationState state);

  /// Removes the notification and stops the service (the workout was finished or discarded).
  Future<void> stop();

  /// Tells Android the app is listening: from now on a quick action (pause, resume, rest15, rest30, skipRest, open, finish)
  /// is passed to [onAction] without opening a screen. Returns true from [onAction] when the action was handled.
  Future<void> listen(Future<bool> Function(String action) onAction);

  /// The action that opened the app (the notification was tapped, or a quick action had to open the app), once.
  Future<String?> takeLaunchAction();
}

class NoWorkoutNotificationGateway implements WorkoutNotificationGateway {
  @override
  Future<void> update(WorkoutNotificationState state) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> listen(Future<bool> Function(String action) onAction) async {}

  @override
  Future<String?> takeLaunchAction() async => null;
}

class MethodChannelWorkoutNotificationGateway implements WorkoutNotificationGateway {
  static const _channel = MethodChannel('shaktikram/workout_notification');

  @override
  Future<void> update(WorkoutNotificationState state) async {
    try {
      await _channel.invokeMethod<bool>('update', state.toMap());
    } catch (e) {
      debugPrint('Workout notification not updated: $e');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (e) {
      debugPrint('Workout notification not stopped: $e');
    }
  }

  @override
  Future<void> listen(Future<bool> Function(String action) onAction) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'action') return null;
      final action = call.arguments;
      return action is String ? onAction(action) : false;
    });
    try {
      await _channel.invokeMethod<bool>('ready');
    } catch (e) {
      debugPrint('Workout notification not ready: $e');
    }
  }

  @override
  Future<String?> takeLaunchAction() async {
    try {
      return await _channel.invokeMethod<String>('takeLaunchAction');
    } catch (e) {
      debugPrint('Launch action not read: $e');
      return null;
    }
  }
}

final workoutNotificationGatewayProvider = Provider<WorkoutNotificationGateway>((ref) => NoWorkoutNotificationGateway());

/// What the open workout screen offers the notification actions, so there is one writer while the screen is open (it
/// holds the pause and the rest in memory). Registered by the screen; null when no live workout screen is open.
abstract class WorkoutScreenActions {
  /// Runs a quick action (pause, resume, rest15, rest30, skipRest). False when the screen cannot take it right now.
  Future<bool> handle(String action);

  /// Asks the screen to show the "Finish workout?" confirmation.
  void finish();
}

class WorkoutScreenRegistry {
  static WorkoutScreenActions? current;

  /// A "Finish" from the notification that arrived before the screen could show its confirmation. Taken by the screen
  /// the first time it has the workout loaded.
  static bool pendingFinish = false;

  static void requestFinish() {
    final screen = current;
    if (screen != null) {
      screen.finish();
    } else {
      pendingFinish = true;
    }
  }

  static bool takePendingFinish() {
    final v = pendingFinish;
    pendingFinish = false;
    return v;
  }
}
