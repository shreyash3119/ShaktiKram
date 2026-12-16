import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/local_store.dart';

/// The state of a running workout that is not a logged record: which exercise is open, when a pause began, when the
/// rest ends and what has been typed but not confirmed. It lives in the phone database (table `live_workout`, local
/// only) so closing the app, Android ending the process or restarting the phone does not lose it. Elapsed time and the
/// rest countdown are worked out from these timestamps, never counted by a timer.
@immutable
class LiveWorkout {
  const LiveWorkout({
    required this.sessionId,
    this.currentExerciseId,
    this.pausedAt,
    this.restEndAt,
    this.restTotalSeconds,
    this.draftKg,
    this.draftReps,
    this.draftWarmup = false,
    this.note,
  });

  final String sessionId;

  /// The session exercise that was open (an id, so it still points at the same exercise after a reorder).
  final String? currentExerciseId;

  /// When the current pause began, or null when the workout is running.
  final DateTime? pausedAt;

  /// When the rest countdown ends, or null when no rest is running.
  final DateTime? restEndAt;
  final int? restTotalSeconds;

  /// Typed but not confirmed.
  final String? draftKg;
  final String? draftReps;
  final bool draftWarmup;
  final String? note;

  /// Whole seconds of rest left at [now] (rounded up, so the display reads 0:01 until it is really over).
  int restLeft(DateTime now) {
    final end = restEndAt;
    if (end == null) return 0;
    final ms = end.difference(now).inMilliseconds;
    return ms <= 0 ? 0 : math.max(1, (ms + 999) ~/ 1000);
  }

  factory LiveWorkout.fromRow(Map<String, Object?> r) => LiveWorkout(
    sessionId: r['session_id'] as String,
    currentExerciseId: r['current_exercise_id'] as String?,
    pausedAt: _time(r['paused_at']),
    restEndAt: _time(r['rest_end_at']),
    restTotalSeconds: r['rest_total_s'] as int?,
    draftKg: r['draft_kg'] as String?,
    draftReps: r['draft_reps'] as String?,
    draftWarmup: (r['draft_warmup'] as int? ?? 0) == 1,
    note: r['note'] as String?,
  );

  static DateTime? _time(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
}

String? _iso(DateTime? t) => t?.toUtc().toIso8601String();

/// Reads and writes the [LiveWorkout] of the running workout. Every write is a small update of one row; none of them
/// touches the workout's records or the sync queue.
class LiveWorkoutService {
  LiveWorkoutService(this._store, {this.onChanged});

  final LocalStore _store;

  /// Called after every write that changes what the ongoing workout notification shows (not for typed values).
  final VoidCallback? onChanged;

  Future<void> _save(String sessionId, Map<String, Object?> values, {bool notify = true}) async {
    await _store.saveLiveWorkout(sessionId, values);
    if (notify) onChanged?.call();
  }

  Future<LiveWorkout?> load(String sessionId) async {
    final row = await _store.liveWorkout(sessionId);
    return row == null ? null : LiveWorkout.fromRow(row);
  }

  Future<void> setCurrentExercise(String sessionId, String? sessionExerciseId) =>
      _save(sessionId, {'current_exercise_id': sessionExerciseId});

  /// Starts a pause at [at], or ends it with null.
  Future<void> setPausedAt(String sessionId, DateTime? at) => _save(sessionId, {'paused_at': _iso(at)});

  /// Sets the end of the rest (null for no rest). [totalSeconds] is the length it started with.
  Future<void> setRest(String sessionId, DateTime? endAt, int? totalSeconds) =>
      _save(sessionId, {'rest_end_at': _iso(endAt), 'rest_total_s': endAt == null ? null : totalSeconds});

  Future<void> saveDraft(String sessionId, {String? kg, String? reps, bool warmup = false, String? note}) =>
      _save(sessionId, {
        'draft_kg': kg,
        'draft_reps': reps,
        'draft_warmup': warmup ? 1 : 0,
        'note': note,
      }, notify: false);

  /// A confirmed set: the rest starts and the draft is replaced, in one write.
  Future<void> afterSet(
    String sessionId, {
    required DateTime? restEndAt,
    required int? restTotalSeconds,
    String? kg,
    bool warmup = false,
  }) => _save(sessionId, {
    'rest_end_at': _iso(restEndAt),
    'rest_total_s': restEndAt == null ? null : restTotalSeconds,
    'draft_kg': kg,
    'draft_reps': null,
    'draft_warmup': warmup ? 1 : 0,
  });

  Future<void> clear(String sessionId) async {
    await _store.clearLiveWorkout(sessionId);
    onChanged?.call();
  }
}

/// Goes up after every change to the running workout's saved state, so the ongoing workout notification is worked out again.
final liveWorkoutRevisionProvider = StateProvider<int>((ref) => 0);

final liveWorkoutServiceProvider = Provider<LiveWorkoutService>(
  (ref) => LiveWorkoutService(
    ref.watch(localStoreProvider),
    onChanged: () => ref.read(liveWorkoutRevisionProvider.notifier).state++,
  ),
);
