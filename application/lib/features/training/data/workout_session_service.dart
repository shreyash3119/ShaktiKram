import '../../../core/sync/change_writer.dart';
import '../../../core/time/local_stamp.dart';
import 'exercise_order.dart';
import 'training_repository.dart';

/// A workout is already running; finish or discard it first.
class SessionAlreadyActive implements Exception {
  const SessionAlreadyActive(this.sessionId);

  final String sessionId;

  @override
  String toString() => 'A workout is already in progress.';
}

/// One exercise of a workout that is being put together before it starts: the exercise, and the template line it came
/// from (kept so its sets and reps targets show during the workout).
class PlannedExercise {
  const PlannedExercise(this.exerciseId, {this.templateExerciseId});

  final String exerciseId;
  final String? templateExerciseId;
}

/// Everything a workout needs to write: start, add and skip exercises, log, correct and remove sets, complete or
/// discard. Every call is one atomic local step queued through the outbox, so it works offline and survives a restart.
/// Values are checked here against the same limits as the database, so the server never has to refuse a normal entry.
class WorkoutSessionService {
  WorkoutSessionService({
    required this.writer,
    required this.repository,
    DateTime Function()? clock,
    this.onSessionCompleted,
  }) : _clock = clock ?? DateTime.now;

  final ChangeWriter writer;
  final TrainingRepository repository;
  final DateTime Function() _clock;
  final void Function(String sessionId)? onSessionCompleted;

  static const _session = 'workout_sessions';
  static const _exercise = 'session_exercises';
  static const _set = 'sets';

  /// Starts a workout. With [templateVersionId] its exercises are added in the template's order. Returns the session id.
  /// Throws [SessionAlreadyActive] when another workout is in progress.
  Future<String> startSession({
    String? name,
    String? scheduleEntryId,
    String? splitVersionId,
    String? splitDayId,
    String? templateVersionId,
  }) async {
    final active = await repository.activeSession();
    if (active != null) throw SessionAlreadyActive(active.id);

    final stamp = localStampOf(_clock());
    final session = PendingChange.upsert(_session, {
      ...stamp.toPayload(),
      'status': 'in_progress',
      'paused_seconds': 0,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (scheduleEntryId != null) 'schedule_entry_id': scheduleEntryId,
      if (splitVersionId != null) 'split_version_id': splitVersionId,
      if (splitDayId != null) 'split_day_id': splitDayId,
      if (templateVersionId != null) 'template_version_id': templateVersionId,
    });
    final changes = <PendingChange>[session];
    if (templateVersionId != null) {
      for (final te in await repository.templateExercises(templateVersionId)) {
        changes.add(
          PendingChange.upsert(_exercise, {
            'session_id': session.id,
            'exercise_id': te.exerciseId,
            'position': te.position,
            'status': 'done',
            'template_exercise_id': te.id,
          }),
        );
      }
    }
    await writer.apply(changes);
    return session.id;
  }

  /// Starts a workout with exactly [exercises], in that order (the workout builder). Same rules and writes as
  /// [startSession]; each exercise that came from a template line keeps that link. Throws [SessionAlreadyActive] when
  /// another workout is in progress.
  Future<String> startSessionWith(
    List<PlannedExercise> exercises, {
    String? name,
    String? scheduleEntryId,
    String? splitVersionId,
    String? splitDayId,
    String? templateVersionId,
  }) async {
    final active = await repository.activeSession();
    if (active != null) throw SessionAlreadyActive(active.id);
    final stamp = localStampOf(_clock());
    final session = PendingChange.upsert(_session, {
      ...stamp.toPayload(),
      'status': 'in_progress',
      'paused_seconds': 0,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (scheduleEntryId != null) 'schedule_entry_id': scheduleEntryId,
      if (splitVersionId != null) 'split_version_id': splitVersionId,
      if (splitDayId != null) 'split_day_id': splitDayId,
      if (templateVersionId != null) 'template_version_id': templateVersionId,
    });
    await writer.apply([session, ..._plannedRows(session.id, exercises, 1)]);
    return session.id;
  }

  /// Adds [exercises] to the end of a workout that already exists (a day opened from the Workout Calendar).
  Future<void> addPlannedExercises(
    String sessionId,
    List<PlannedExercise> exercises,
  ) async {
    if (exercises.isEmpty) return;
    final existing = await repository.sessionExercises(sessionId);
    final next =
        existing.isEmpty
            ? 1
            : existing.map((e) => e.position).reduce((a, b) => a > b ? a : b) +
                1;
    await writer.apply(_plannedRows(sessionId, exercises, next));
  }

  List<PendingChange> _plannedRows(
    String sessionId,
    List<PlannedExercise> exercises,
    int firstPosition,
  ) => [
    for (var i = 0; i < exercises.length; i++)
      PendingChange.upsert(_exercise, {
        'session_id': sessionId,
        'exercise_id': exercises[i].exerciseId,
        'position': firstPosition + i,
        // Same values as before: a template line is "done" (planned), anything else is "added".
        'status': exercises[i].templateExerciseId == null ? 'added' : 'done',
        if (exercises[i].templateExerciseId != null)
          'template_exercise_id': exercises[i].templateExerciseId,
      }),
  ];

  /// Creates a finished workout dated [localDate] (`YYYY-MM-DD`, today or earlier) for the Workout Calendar. The session is
  /// stamped at noon of that day (or now, for today before noon) so its date can never slip to a neighbouring day, and it
  /// is created as completed, so it never becomes "the workout in progress" and never blocks today's workout. With
  /// [templateVersionId] its exercises are added in the template's order. A session with no logged sets on that date
  /// (left over from an earlier visit) is replaced, so a date never collects duplicate sessions. Nothing is logged for
  /// the person: sets are entered, then [completeSession] (with `endedAt`) links the schedule entry.
  Future<String> startHistoricalSession(
    String localDate, {
    String? name,
    String? scheduleEntryId,
    String? splitVersionId,
    String? splitDayId,
    String? templateVersionId,
  }) async {
    final day = localDate.length == 10 ? DateTime.tryParse(localDate) : null;
    if (day == null) throw ArgumentError('That date is not valid.');
    final now = _clock();
    if (localDate.compareTo(localStampOf(now).localDate) > 0) {
      throw ArgumentError('A workout can only be logged for today or an earlier day.');
    }
    final changes = <PendingChange>[];
    for (final s in await repository.sessions()) {
      if (s.localDate != localDate || s.status != 'completed') continue;
      if (await repository.hasLoggedSets(s.id)) {
        throw StateError('That day already has a workout. Open it to edit it.');
      }
      for (final e in await repository.sessionExercises(s.id)) {
        for (final set in await repository.sets(e.id)) {
          changes.add(PendingChange.delete(_set, set.id));
        }
        changes.add(PendingChange.delete(_exercise, e.id));
      }
      changes.add(PendingChange.delete(_session, s.id));
    }
    var at = DateTime(day.year, day.month, day.day, 12);
    if (at.isAfter(now)) at = now;
    final stamp = localStampOf(at);
    final session = PendingChange.upsert(_session, {
      ...stamp.toPayload(),
      'status': 'completed',
      'ended_at': stamp.occurredAt,
      'paused_seconds': 0,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (scheduleEntryId != null) 'schedule_entry_id': scheduleEntryId,
      if (splitVersionId != null) 'split_version_id': splitVersionId,
      if (splitDayId != null) 'split_day_id': splitDayId,
      if (templateVersionId != null) 'template_version_id': templateVersionId,
    });
    changes.add(session);
    if (templateVersionId != null) {
      for (final te in await repository.templateExercises(templateVersionId)) {
        changes.add(
          PendingChange.upsert(_exercise, {
            'session_id': session.id,
            'exercise_id': te.exerciseId,
            'position': te.position,
            'status': 'done',
            'template_exercise_id': te.id,
          }),
        );
      }
    }
    await writer.apply(changes);
    return session.id;
  }

  /// Adds an exercise that was not in the plan, at the end. Returns the session exercise id.
  Future<String> addExercise(String sessionId, String exerciseId) async =>
      (await addExercisesAt(sessionId, [exerciseId])).single;

  /// Adds exercises that were not in the plan at a chosen place: right [after] or [before] one of the workout's exercises
  /// (a session exercise id), at the [start], or at the end (nothing given). They keep the order given. Only the new
  /// exercises are written, plus every exercise's position once when there was no free position between neighbours (see
  /// [planPositions]). Nothing already logged is touched, and the template is never changed. Returns the new ids.
  Future<List<String>> addExercisesAt(
    String sessionId,
    List<String> exerciseIds, {
    String? after,
    String? before,
    bool start = false,
  }) async {
    if (exerciseIds.isEmpty) return const [];
    final rows = await _orderRows(sessionId);
    var index = rows.length;
    if (start) {
      index = 0;
    } else if (after != null) {
      final i = rows.indexWhere((r) => r.id == after);
      if (i >= 0) index = i + 1;
    } else if (before != null) {
      final i = rows.indexWhere((r) => r.id == before);
      if (i >= 0) index = i;
    }
    final plan = planPositions(
      rows: rows,
      taken: await repository.takenExercisePositions(sessionId),
      index: index,
      count: exerciseIds.length,
    );
    final added = [
      for (var i = 0; i < exerciseIds.length; i++)
        PendingChange.upsert(_exercise, {
          'session_id': sessionId,
          'exercise_id': exerciseIds[i],
          'position': plan.slots[i],
          'status': 'added',
        }),
    ];
    await writer.apply([..._moves(plan), ...added]);
    return [for (final c in added) c.id];
  }

  /// Moves one exercise so it is at [toIndex] in the order of the others (0 = first). The record stays the same one: its
  /// sets, status, notes and the workout's clock and rest timer are not touched, only its `position`.
  Future<void> moveExercise(String sessionId, String sessionExerciseId, int toIndex) async {
    final all = await _orderRows(sessionId);
    final from = all.indexWhere((r) => r.id == sessionExerciseId);
    if (from < 0) return;
    final others = [...all]..removeAt(from);
    final index = toIndex.clamp(0, others.length);
    if (index == from) return;
    final plan = planPositions(
      rows: others,
      taken: await repository.takenExercisePositions(sessionId),
      index: index,
    );
    await writer.apply([
      ..._moves(plan),
      PendingChange.upsert(_exercise, {'position': plan.slots.single}, id: sessionExerciseId),
    ]);
  }

  Future<List<OrderRow>> _orderRows(String sessionId) async => [
    for (final e in await repository.sessionExercises(sessionId)) (id: e.id, position: e.position),
  ];

  List<PendingChange> _moves(OrderPlan plan) => [
    for (final m in plan.moved.entries) PendingChange.upsert(_exercise, {'position': m.value}, id: m.key),
  ];

  /// Marks an exercise as skipped, with the reason.
  Future<void> skipExercise(String sessionExerciseId, {String? reason}) =>
      writer.apply([
        PendingChange.upsert(_exercise, {
          'status': 'skipped',
          'skip_reason':
              (reason == null || reason.trim().isEmpty) ? null : reason.trim(),
        }, id: sessionExerciseId),
      ]);

  /// Undoes a skip. An exercise that came from the plan goes back to `done`, an added one to `added`.
  Future<void> restoreExercise(String sessionExerciseId) async {
    final record = await repository.sessionExerciseById(sessionExerciseId);
    await writer.apply([
      PendingChange.upsert(_exercise, {
        'status': record?.templateExerciseId == null ? 'added' : 'done',
        'skip_reason': null,
      }, id: sessionExerciseId),
    ]);
  }

  /// Removes an exercise and every set logged for it.
  Future<void> removeExercise(String sessionExerciseId) async {
    final sets = await repository.sets(sessionExerciseId);
    await writer.apply([
      for (final s in sets) PendingChange.delete(_set, s.id),
      PendingChange.delete(_exercise, sessionExerciseId),
    ]);
  }

  /// Logs a set. The set number is the next free one for its type. Returns the set id.
  Future<String> logSet(
    String sessionExerciseId, {
    double? weightKg,
    int? reps,
    int? durationSeconds,
    String setType = 'working',
    bool completed = true,
    int? rir,
    double? rpe,
    int? restSeconds,
    String? notes,
  }) async {
    _checkSetValues(
      setType: setType,
      weightKg: weightKg,
      reps: reps,
      durationSeconds: durationSeconds,
      rir: rir,
      rpe: rpe,
      restSeconds: restSeconds,
    );
    final existing = await repository.sets(sessionExerciseId);
    final numbers = [
      for (final s in existing)
        if (s.setType == setType) s.setNumber,
    ];
    final next =
        numbers.isEmpty ? 1 : numbers.reduce((a, b) => a > b ? a : b) + 1;
    final change = PendingChange.upsert(_set, {
      ...localStampOf(_clock()).toPayload(),
      'session_exercise_id': sessionExerciseId,
      'set_number': next,
      'set_type': setType,
      'completed': completed,
      if (weightKg != null) 'weight_kg': weightKg,
      if (reps != null) 'reps': reps,
      // Only timed exercises carry a duration, so a normal set is sent exactly as before.
      if (durationSeconds != null) 'duration_s': durationSeconds,
      if (rir != null) 'rir': rir,
      if (rpe != null) 'rpe': rpe,
      if (restSeconds != null) 'rest_s': restSeconds,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
    await writer.apply([change]);
    return change.id;
  }

  /// Corrects a logged set. Only the values given are changed.
  Future<void> editSet(
    String setId, {
    double? weightKg,
    int? reps,
    int? durationSeconds,
    bool? completed,
    int? rir,
    double? rpe,
    int? restSeconds,
    String? notes,
  }) {
    _checkSetValues(
      weightKg: weightKg,
      reps: reps,
      durationSeconds: durationSeconds,
      rir: rir,
      rpe: rpe,
      restSeconds: restSeconds,
    );
    final changes = <String, dynamic>{
      if (weightKg != null) 'weight_kg': weightKg,
      if (reps != null) 'reps': reps,
      if (durationSeconds != null) 'duration_s': durationSeconds,
      if (completed != null) 'completed': completed,
      if (rir != null) 'rir': rir,
      if (rpe != null) 'rpe': rpe,
      if (restSeconds != null) 'rest_s': restSeconds,
      if (notes != null) 'notes': notes.trim().isEmpty ? null : notes.trim(),
    };
    if (changes.isEmpty) return Future.value();
    return writer.apply([PendingChange.upsert(_set, changes, id: setId)]);
  }

  Future<void> deleteSet(String setId) =>
      writer.apply([PendingChange.delete(_set, setId)]);

  /// Pauses or resumes. When resuming, [addPausedSeconds] is the time spent paused, added to the session's total.
  Future<void> setPaused(
    String sessionId, {
    required bool paused,
    int addPausedSeconds = 0,
  }) async {
    final session = await repository.session(sessionId);
    if (session == null) return;
    await writer.apply([
      PendingChange.upsert(_session, {
        'status': paused ? 'paused' : 'in_progress',
        if (addPausedSeconds > 0)
          'paused_seconds': session.pausedSeconds + addPausedSeconds,
      }, id: sessionId),
    ]);
  }

  /// Saves notes written during the workout.
  Future<void> setNotes(String sessionId, String notes) => writer.apply([
    PendingChange.upsert(_session, {
      'notes': notes.trim().isEmpty ? null : notes.trim(),
    }, id: sessionId),
  ]);

  /// Finishes the workout. Exercises with no sets logged are marked skipped (reason "Not done") unless
  /// [markUntouchedAsSkipped] is false. A linked schedule entry is marked completed.
  ///
  /// [endedAt] is for a workout logged afterwards for an earlier day: its end is then the time it was dated, not now.
  Future<void> completeSession(
    String sessionId, {
    String? postNotes,
    bool markUntouchedAsSkipped = true,
    DateTime? endedAt,
  }) async {
    final session = await repository.session(sessionId);
    if (session == null) throw StateError('That workout is not on this phone.');
    var end = (endedAt ?? _clock()).toUtc();
    if (end.isBefore(session.startedAt)) end = session.startedAt;

    final changes = <PendingChange>[];
    if (markUntouchedAsSkipped) {
      for (final e in await repository.sessionExercises(sessionId)) {
        if (e.isSkipped) continue;
        if ((await repository.sets(e.id)).isEmpty) {
          changes.add(
            PendingChange.upsert(_exercise, {
              'status': 'skipped',
              'skip_reason': 'Not done',
            }, id: e.id),
          );
        }
      }
    }
    changes.add(
      PendingChange.upsert(_session, {
        'status': 'completed',
        'ended_at': end.toIso8601String(),
        if (postNotes != null && postNotes.trim().isNotEmpty)
          'post_notes': postNotes.trim(),
      }, id: sessionId),
    );
    if (session.scheduleEntryId != null) {
      changes.add(
        PendingChange.upsert('schedule_entries', {
          'status': 'completed',
          'session_id': sessionId,
        }, id: session.scheduleEntryId),
      );
    }
    await writer.apply(changes);
    onSessionCompleted?.call(sessionId);
  }

  /// Records today's workout as finished with nothing logged, for "Completed" chosen on Home when no workout was run in
  /// the app. It is kept but never counted (no working sets). The day's schedule entry is linked to it; a rest or
  /// skipped entry is replaced by a planned one first. Throws [SessionAlreadyActive] when a workout is in progress.
  Future<String> completeWithoutSets({String? name, String? templateVersionId, String? splitVersionId, String? splitDayId}) async {
    final active = await repository.activeSession();
    if (active != null) throw SessionAlreadyActive(active.id);
    final stamp = localStampOf(_clock());
    final existing = await repository.scheduleFor(stamp.localDate);
    if (existing != null && existing.status == 'completed') throw StateError('Today\'s workout is already completed.');
    String? entryId = existing != null && !existing.isRestDay && existing.status == 'planned' ? existing.id : null;
    if (entryId == null) {
      if (existing != null) await writer.apply([PendingChange.delete('schedule_entries', existing.id)]);
      entryId = await writer.upsert('schedule_entries', {
        'local_date': stamp.localDate,
        'is_rest_day': false,
        'status': 'planned',
        if (templateVersionId != null) 'template_version_id': templateVersionId,
        if (splitVersionId != null) 'split_version_id': splitVersionId,
        if (splitDayId != null) 'split_day_id': splitDayId,
      });
    }
    final id = await startSession(name: name, scheduleEntryId: entryId, splitVersionId: splitVersionId, splitDayId: splitDayId);
    await completeSession(id);
    return id;
  }

  /// Opens a finished workout again so sets can be added. Only for a workout with no logged working sets (a workout
  /// that counts is never reopened). Exercises that were marked "Not done" when it was finished are restored, and a
  /// linked schedule entry goes back to planned. Throws [SessionAlreadyActive] when another workout is in progress.
  Future<void> reopenSession(String sessionId) async {
    final session = await repository.session(sessionId);
    if (session == null) throw StateError('That workout is not on this phone.');
    if (session.isActive) return;
    final active = await repository.activeSession();
    if (active != null) throw SessionAlreadyActive(active.id);
    final exercises = await repository.sessionExercises(sessionId);
    for (final e in exercises) {
      if ((await repository.sets(e.id)).any((s) => s.isWorking)) throw StateError('This workout has logged sets, so it cannot be reopened.');
    }
    final changes = <PendingChange>[
      for (final e in exercises)
        if (e.isSkipped) PendingChange.upsert(_exercise, {'status': e.templateExerciseId == null ? 'added' : 'done', 'skip_reason': null}, id: e.id),
      PendingChange.upsert(_session, {'status': 'in_progress', 'ended_at': null}, id: sessionId),
      if (session.scheduleEntryId != null) PendingChange.upsert('schedule_entries', {'status': 'planned', 'session_id': null}, id: session.scheduleEntryId),
    ];
    await writer.apply(changes);
    onSessionCompleted?.call(sessionId);
  }

  /// Throws the workout away: its sets, exercises and the session itself are soft-deleted.
  Future<void> discardSession(String sessionId) async {
    final changes = <PendingChange>[];
    for (final e in await repository.sessionExercises(sessionId)) {
      for (final s in await repository.sets(e.id)) {
        changes.add(PendingChange.delete(_set, s.id));
      }
      changes.add(PendingChange.delete(_exercise, e.id));
    }
    changes.add(PendingChange.delete(_session, sessionId));
    await writer.apply(changes);
    onSessionCompleted?.call(sessionId);
  }

  void _checkSetValues({
    String setType = 'working',
    double? weightKg,
    int? reps,
    int? durationSeconds,
    int? rir,
    double? rpe,
    int? restSeconds,
  }) {
    if (setType != 'working' && setType != 'warmup'){
      throw ArgumentError('A set is either a warm-up or a working set.');}
    if (weightKg != null && (weightKg < 0 || weightKg > 9999.99)){
      throw ArgumentError('Weight must be between 0 and 9999 kg.');}
    if (reps != null && (reps < 0 || reps > 32767)){
      throw ArgumentError('Reps cannot be negative.');}
    if (durationSeconds != null && (durationSeconds < 0 || durationSeconds > 86400)){
      throw ArgumentError('Time must be between 0 seconds and 24 hours.');}
    if (rir != null && (rir < 0 || rir > 10)){
      throw ArgumentError('Reps in reserve must be between 0 and 10.');}
    if (rpe != null &&
        (rpe < 1 || rpe > 10 || (rpe * 2) != (rpe * 2).roundToDouble())) {
      throw ArgumentError(
        'Effort (RPE) must be between 1 and 10 in steps of 0.5.',
      );
    }
    if (restSeconds != null && restSeconds < 0){
      throw ArgumentError('Rest cannot be negative.');}
  }
}
