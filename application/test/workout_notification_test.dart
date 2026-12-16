import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/auth/session_controller.dart';
import 'package:shaktikram/core/sync/change_writer.dart';
import 'package:shaktikram/features/training/data/live_workout.dart';
import 'package:shaktikram/features/training/data/live_workout_actions.dart';
import 'package:shaktikram/features/training/data/training_models.dart';
import 'package:shaktikram/features/training/data/training_repository.dart';
import 'package:shaktikram/features/training/data/workout_notification.dart';
import 'package:shaktikram/features/training/data/workout_session_service.dart';

import 'support/fake_server.dart';
import 'support/fakes.dart';

DateTime _clock = DateTime.utc(2026, 12, 16, 10);

final _writerProvider = Provider<ChangeWriter>((ref) => ChangeWriter(ref, clock: () => _clock));

WorkoutSession _session({String status = 'in_progress', String? name = 'Push day', int paused = 0}) => WorkoutSession(
  id: 's1',
  startedAt: DateTime.utc(2026, 12, 16, 9),
  localDate: '2026-12-16',
  name: name,
  status: status,
  pausedSeconds: paused,
);

SessionExerciseDetail _ex(String id, String exerciseId, {int sets = 0, String status = 'done'}) => SessionExerciseDetail(
  exercise: SessionExercise(id: id, sessionId: 's1', exerciseId: exerciseId, position: 1, status: status),
  sets: [
    for (var i = 0; i < sets; i++)
      LoggedSet(
        id: '$id-$i',
        sessionExerciseId: id,
        setNumber: i + 1,
        setType: 'working',
        weightKg: 40,
        reps: 8,
        completed: true,
        occurredAt: DateTime.utc(2026, 12, 16, 9, 10),
      ),
  ],
);

SessionDetail _detail(WorkoutSession s, List<SessionExerciseDetail> ex, {int workingSets = 0}) => SessionDetail(
  session: s,
  exercises: ex,
  summary: SessionSummary(durationSeconds: null, exercisesDone: 0, exercisesSkipped: 0, workingSets: workingSets, totalReps: 0, volumeKg: 0),
);

void main() {
  final now = DateTime.utc(2026, 12, 16, 10);
  const names = {'bench': 'Bench press', 'fly': 'Cable fly', 'dips': 'Dips'};

  group('the notification content for a running workout', () {
    final ex = [_ex('e1', 'bench', sets: 3), _ex('e2', 'fly'), _ex('e3', 'dips')];

    test('shows the open exercise, progress and the clock inputs', () {
      final s = buildWorkoutNotificationState(
        detail: _detail(_session(paused: 120), ex, workingSets: 3),
        live: const LiveWorkout(sessionId: 's1', currentExerciseId: 'e2'),
        exerciseNames: names,
        now: now,
      );
      expect((s.title, s.exercise, s.exerciseNumber, s.exerciseCount), ('Push day', 'Cable fly', 2, 3));
      expect((s.exercisesDone, s.setsDone, s.pausedSeconds), (1, 3, 120));
      expect((s.pausedAt, s.restEnd), (null, null));
      final m = s.toMap();
      expect(m['startedAt'], DateTime.utc(2026, 12, 16, 9).millisecondsSinceEpoch);
      expect(m['pausedAt'], isNull);
    });

    test('with nothing saved the open exercise is the first one with no sets; an unnamed workout is "Workout"', () {
      final s = buildWorkoutNotificationState(detail: _detail(_session(name: null), ex), live: null, exerciseNames: names, now: now);
      expect((s.exercise, s.title), ('Cable fly', 'Workout'));
    });

    test('when every exercise has sets the last one is shown; a skipped exercise is not counted', () {
      final all = [_ex('e1', 'bench', sets: 1), _ex('e2', 'fly', sets: 1), _ex('e3', 'dips', status: 'skipped')];
      final s = buildWorkoutNotificationState(detail: _detail(_session(), all), live: null, exerciseNames: names, now: now);
      expect((s.exercise, s.exerciseCount, s.exercisesDone), ('Cable fly', 2, 2));
    });

    test('a running rest is shown, a finished one is not', () {
      LiveWorkout rest(Duration d) => LiveWorkout(sessionId: 's1', restEndAt: now.add(d), restTotalSeconds: 90);
      WorkoutNotificationState build(LiveWorkout live) => buildWorkoutNotificationState(detail: _detail(_session(), ex), live: live, exerciseNames: names, now: now);
      expect(build(rest(const Duration(seconds: 40))).restEnd, now.add(const Duration(seconds: 40)));
      expect(build(rest(const Duration(seconds: -5))).restEnd, isNull);
    });

    test('a pause counts only when the workout is saved as paused and its start is known; no rest shows while paused', () {
      final at = now.subtract(const Duration(minutes: 2));
      final live = LiveWorkout(sessionId: 's1', pausedAt: at, restEndAt: now.add(const Duration(minutes: 1)));
      WorkoutNotificationState build(WorkoutSession s, LiveWorkout? l) => buildWorkoutNotificationState(detail: _detail(s, ex), live: l, exerciseNames: names, now: now);
      final paused = build(_session(status: 'paused'), live);
      expect((paused.pausedAt, paused.restEnd), (at, null));
      expect(build(_session(status: 'in_progress'), live).pausedAt, isNull); // the pause did not complete
      expect(build(_session(status: 'paused'), const LiveWorkout(sessionId: 's1')).pausedAt, isNull); // no known start
    });
  });

  group('quick actions applied to the saved workout (the screen is not open)', () {
    late FakeServer server;
    late Harness harness;
    late ProviderContainer container;
    late WorkoutSessionService sessions;
    late TrainingRepository repo;
    late LiveWorkoutService live;
    late LiveWorkoutActions actions;
    late String id;
    final scheduled = <DateTime>[];
    var cancelled = 0;

    setUp(() async {
      _clock = DateTime.utc(2026, 12, 16, 10);
      scheduled.clear();
      cancelled = 0;
      server = FakeServer();
      harness = Harness.ready();
      container = ProviderContainer(overrides: harness.overridesWith(server));
      await server.registerDevice(id: 'device-1', label: 'Test phone', platform: 'mobile');
      container.read(sessionControllerProvider);
      await pumpEventQueue();
      repo = TrainingRepository(harness.local);
      sessions = WorkoutSessionService(writer: container.read(_writerProvider), repository: repo, clock: () => _clock);
      live = LiveWorkoutService(harness.local);
      actions = LiveWorkoutActions(
        live: live,
        sessions: sessions,
        repository: repo,
        scheduleRest: (end) async => scheduled.add(end.toUtc()),
        cancelRest: () async => cancelled++,
        clock: () => _clock,
      );
      id = await sessions.startSession(name: 'Push day');
    });

    tearDown(() => container.dispose());

    test('pause saves the start, marks the workout paused and cancels the rest alert; a second tap changes nothing', () async {
      _clock = DateTime.utc(2026, 12, 16, 10, 5);
      expect(await actions.pause(id), isTrue);
      expect((await repo.activeSession())!.status, 'paused');
      expect((await live.load(id))!.pausedAt!.toUtc(), _clock);
      expect(cancelled, 1);
      final queued = await harness.local.pendingCount();
      expect(await actions.pause(id), isTrue);
      expect(await harness.local.pendingCount(), queued, reason: 'no second change');
      expect(cancelled, 1);
    });

    test('resume adds the paused time, clears the pause and moves a running rest on by the pause; a second tap changes nothing', () async {
      await live.setRest(id, DateTime.utc(2026, 12, 16, 10, 10), 120);
      _clock = DateTime.utc(2026, 12, 16, 10, 5);
      await actions.pause(id);
      _clock = DateTime.utc(2026, 12, 16, 10, 8);
      expect(await actions.resume(id), isTrue);
      final s = (await repo.activeSession())!;
      expect((s.status, s.pausedSeconds), ('in_progress', 180));
      final row = (await live.load(id))!;
      expect(row.pausedAt, isNull);
      expect(row.restEndAt!.toUtc(), DateTime.utc(2026, 12, 16, 10, 13)); // 10:10 + 3 minutes
      expect(row.restTotalSeconds, 120);
      expect(scheduled, [DateTime.utc(2026, 12, 16, 10, 13)]);
      final queued = await harness.local.pendingCount();
      expect(await actions.resume(id), isTrue);
      expect(await harness.local.pendingCount(), queued);
      expect((await repo.activeSession())!.pausedSeconds, 180);
    });

    test('+15 s and +30 s extend a running rest and set the alert again; nothing happens with no rest or while paused', () async {
      expect(await actions.addRest(id, 15), isTrue); // no rest running
      expect((await live.load(id))?.restEndAt, isNull);
      expect(scheduled, isEmpty);

      await live.setRest(id, DateTime.utc(2026, 12, 16, 10, 0, 30), 30);
      expect(await actions.addRest(id, 15), isTrue);
      expect(await actions.addRest(id, 30), isTrue);
      final row = (await live.load(id))!;
      expect(row.restEndAt!.toUtc(), DateTime.utc(2026, 12, 16, 10, 1, 15));
      expect(row.restTotalSeconds, 75);
      expect(scheduled.last, DateTime.utc(2026, 12, 16, 10, 1, 15));

      await actions.pause(id);
      scheduled.clear();
      expect(await actions.addRest(id, 15), isFalse);
      expect(scheduled, isEmpty);
    });

    test('skip rest clears it and cancels the alert; with no rest nothing is cancelled', () async {
      expect(await actions.skipRest(id), isTrue);
      expect(cancelled, 0);
      await live.setRest(id, DateTime.utc(2026, 12, 16, 10, 2), 120);
      expect(await actions.skipRest(id), isTrue);
      expect((await live.load(id))!.restEndAt, isNull);
      expect(cancelled, 1);
    });

    test('with no running workout every action reports that it did nothing', () async {
      await sessions.discardSession(id);
      expect(await actions.pause(id), isFalse);
      expect(await actions.resume(id), isFalse);
      expect(await actions.addRest(id, 15), isFalse);
      expect(await actions.skipRest(id), isFalse);
    });
  });

  group('the saved-state signal the notification listens to', () {
    test('every change that matters raises it, typed values do not', () async {
      final store = (Harness.ready()).local;
      var raised = 0;
      final service = LiveWorkoutService(store, onChanged: () => raised++);
      await service.setPausedAt('s', DateTime.utc(2026, 12, 16, 10));
      await service.setRest('s', DateTime.utc(2026, 12, 16, 10, 1), 60);
      await service.setCurrentExercise('s', 'e1');
      await service.afterSet('s', restEndAt: null, restTotalSeconds: null);
      await service.clear('s');
      expect(raised, 5);
      await service.saveDraft('s', kg: '40', reps: '8');
      expect(raised, 5);
    });
  });

  test('the registry hands a Finish to the open screen, or keeps it for the next one, once', () {
    final screen = _FakeScreen();
    WorkoutScreenRegistry.current = screen;
    WorkoutScreenRegistry.requestFinish();
    expect((screen.finished, WorkoutScreenRegistry.pendingFinish), (1, false));
    WorkoutScreenRegistry.current = null;
    WorkoutScreenRegistry.requestFinish();
    expect(WorkoutScreenRegistry.takePendingFinish(), isTrue);
    expect(WorkoutScreenRegistry.takePendingFinish(), isFalse);
  });
}

class _FakeScreen implements WorkoutScreenActions {
  int finished = 0;

  @override
  Future<bool> handle(String action) async => true;

  @override
  void finish() => finished++;
}
