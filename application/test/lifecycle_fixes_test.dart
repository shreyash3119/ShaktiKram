import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/auth/session_controller.dart';
import 'package:shaktikram/core/sync/change_writer.dart';
import 'package:shaktikram/core/sync/sync_status.dart';
import 'package:shaktikram/core/time/local_stamp.dart';
import 'package:shaktikram/features/lifestyle/data/health_import_marks.dart';
import 'package:shaktikram/features/lifestyle/data/health_import_service.dart';
import 'package:shaktikram/features/lifestyle/data/health_records_source.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_models.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_repository.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_service.dart';
import 'package:shaktikram/features/lifestyle/data/step_source.dart';
import 'package:shaktikram/features/lifestyle/presentation/checkin_history.dart';

import 'support/fake_server.dart';
import 'support/fakes.dart';
import 'support/store_contract.dart';

DateTime _clock = DateTime.utc(2026, 11, 10, 7);

final _writerProvider = Provider<ChangeWriter>(
  (ref) => ChangeWriter(ref, clock: () => _clock),
);

final _knee = uid(1);
final _shoulder = uid(2);

class _World {
  _World() {
    _clock = DateTime.utc(2026, 11, 10, 7);
    server = FakeServer();
    harness = Harness.ready();
    container = ProviderContainer(overrides: harness.overridesWith(server));
  }

  late final FakeServer server;
  late final Harness harness;
  late final ProviderContainer container;

  String get today => localStampOf(_clock).localDate;
  LifestyleRepository get repo => LifestyleRepository(harness.local);
  late final LifestyleService service = LifestyleService(
    writer: container.read(_writerProvider),
    repository: repo,
    clock: () => _clock,
  );

  Future<void> start() async {
    await server.registerDevice(
      id: 'device-1',
      label: 'Test phone',
      platform: 'mobile',
    );
    container.read(sessionControllerProvider);
    await pumpEventQueue();
    expect(container.read(sessionControllerProvider).phase, SessionPhase.ready);
    server.seed('body_regions', {'id': _knee, 'name': 'Knee'});
    server.seed('body_regions', {'id': _shoulder, 'name': 'Shoulder'});
    await sync();
  }

  Future<void> sync() => container.read(syncStatusProvider.notifier).syncNow();
  int pending() => container.read(syncStatusProvider).pendingCount;

  Future<void> expectCleanSync() async {
    await sync();
    expect(pending(), 0);
    expect(
      await harness.local.issueCount(),
      0,
      reason: (await harness.local.issues())
          .map((i) => '${i.entity}: ${i.errorCode} ${i.message}')
          .join('; '),
    );
  }
}

Future<_World> _ready() async {
  final w = _World();
  addTearDown(w.container.dispose);
  await w.start();
  return w;
}

/// The call must be refused with an [ArgumentError], whether it throws at once or through its Future.
Future<void> _refused(Object? Function() call) async {
  try {
    final result = call();
    if (result is Future) {
      await result;
    }
  } on ArgumentError {
    return;
  }
  fail('expected the call to be refused');
}

class _FakeRecords implements HealthRecordsSource {
  final List<HcSleepSession> sleep = [];
  final List<HcWorkout> workoutList = [];

  @override
  Future<StepSourceStatus> status() async => StepSourceStatus.ready;

  @override
  Future<bool> requestAccess() async => true;

  @override
  Future<void> openInstallPage() async {}

  @override
  Future<List<HcSleepSession>> sleepSessions(DateTime from, DateTime to) async => sleep;

  @override
  Future<List<HcWorkout>> workouts(DateTime from, DateTime to) async => workoutList;
}

void main() {
  group('check-ins', () {
    test('a check-in for yesterday is kept next to today, one per date', () async {
      final w = await _ready();
      final svc = w.service;
      final yesterday = localStampOf(_clock.subtract(const Duration(days: 1))).localDate;
      await svc.saveCheckin(localDate: yesterday, energy: 3);
      await svc.saveCheckin(energy: 4);
      await svc.saveCheckin(energy: 5);
      final list = await w.repo.recentCheckins();
      expect(list.map((c) => c.localDate), [w.today, yesterday]);
      expect(list.first.energy, 5);
      expect(checkinDayLabel(w.today, w.today), 'Today');
      expect(checkinDayLabel(yesterday, w.today), 'Yesterday');
    });
  });

  group('injuries and restrictions', () {
    test('body area names show the label from the reference table', () {
      final r = BodyRegion.fromRecord({'id': _knee, 'key': 'knee', 'label': 'Knee'});
      expect(r.name, 'Knee');
      expect(BodyRegion.fromRecord({'id': _knee, 'key': 'lower_back'}).name, 'Lower back');
    });

    test('a saved injury is read back; resolving keeps it and its history', () async {
      final w = await _ready();
      final svc = w.service;
      final id = await svc.addInjury(name: 'Sore knee', bodyRegionId: _knee, side: 'left', injuryType: 'strain', severity: 'mild', notes: 'After squats');
      expect((await w.repo.injuries(includeResolved: true)).single.name, 'Sore knee');
      await svc.updateInjury(id, note: 'Better today');
      await svc.updateInjury(id, status: 'resolved');
      final active = await w.repo.injuries();
      final all = await w.repo.injuries(includeResolved: true);
      expect(active, isEmpty);
      expect(all.single.status, 'resolved');
      expect(all.single.side, 'left');
      final history = await w.repo.injuryUpdates(id);
      expect(history.length, 2);
      await w.expectCleanSync();
    });

    test('an ended restriction stays in the list and stops being in force', () async {
      final w = await _ready();
      final svc = w.service;
      final id = await svc.addRestriction(kind: 'avoid', movement: 'Deep squat', note: 'Knee pain');
      expect((await w.repo.allRestrictions()).single.isActiveOn(w.today), isTrue);
      await svc.endRestriction(id);
      final all = await w.repo.allRestrictions();
      expect(all.length, 1);
      expect(all.single.isActiveOn(w.today), isFalse);
      expect(all.single.note, 'Knee pain');
    });

    test('pain entries keep the side and the area', () async {
      final w = await _ready();
      await w.service.logPain(bodyRegionId: _shoulder, level: 6, side: 'right', effectOnTraining: 'minor');
      final e = (await w.repo.recentPain()).single;
      expect(e.side, 'right');
      expect(e.bodyRegionId, _shoulder);
    });
  });

  group('body fat', () {
    test('a correction hides the old reading from lists but keeps it stored', () async {
      final w = await _ready();
      final svc = w.service;
      final a = await svc.logMeasurement(type: 'body_fat', value: 18.2, method: 'manual');
      await svc.logMeasurement(type: 'body_fat', value: 17.6, method: 'skinfold', date: '2026-11-08');
      final fix = await svc.logMeasurement(type: 'body_fat', value: 18.0, method: 'manual', correctsId: a);
      final list = await w.repo.bodyFatHistory();
      expect(list.map((m) => m.value), [18.0, 17.6]);
      expect(list.any((m) => m.id == a), isFalse);
      expect(list.first.id, fix);
      expect((await w.repo.measurements(type: 'body_fat')).length, 3);
      await _refused(() => svc.logMeasurement(type: 'body_fat', value: 18, method: 'manual', date: '2027-01-01'));
      await _refused(() => svc.logMeasurement(type: 'body_fat', value: 18));
    });
  });

  group('Health Connect sleep and cardio', () {
    test('imports once, keeps a typed entry, and marks the source', () async {
      final w = await _ready();
      final src = _FakeRecords();
      final marks = MemoryImportMarks();
      HealthImportService build() => HealthImportService(source: src, lifestyle: w.service, repository: w.repo, marks: marks, clock: () => _clock);
      final wake = _clock.subtract(const Duration(hours: 1));
      // A night you typed yourself, and a Health Connect session that overlaps it.
      await w.service.logSleep(sleepAt: wake.subtract(const Duration(hours: 8)), wakeAt: wake);
      src.sleep.addAll([
        HcSleepSession(externalId: 'hc-1', start: wake.subtract(const Duration(hours: 8, minutes: 10)), end: wake),
        HcSleepSession(externalId: 'hc-2', start: wake.subtract(const Duration(days: 1, hours: 8)), end: wake.subtract(const Duration(days: 1))),
        HcSleepSession(externalId: 'hc-tiny', start: wake.subtract(const Duration(minutes: 5)), end: wake),
      ]);
      final r1 = await build().importRecent();
      expect(r1.sleepAdded, 1);
      expect(r1.sleepSkipped, 1);
      final r2 = await build().importRecent();
      expect(r2.sleepAdded, 0);
      expect((await w.repo.recentSleep()).length, 2);
      final ids = marks.read('sleep').values.where((v) => v != '-').toSet();
      expect(ids.length, 1);
      expect(marks.lastSync('sleep'), _clock);
    });

    test('workouts become cardio sessions marked device_import, without invented numbers', () async {
      final w = await _ready();
      final src = _FakeRecords();
      final marks = MemoryImportMarks();
      final start = _clock.subtract(const Duration(hours: 5));
      await w.service.logCardio(activity: 'running', durationSeconds: 1800, at: start);
      src.workoutList.addAll([
        HcWorkout(externalId: 'w-dup', start: start.add(const Duration(minutes: 2)), end: start.add(const Duration(minutes: 31)), activity: 'RUNNING'),
        HcWorkout(externalId: 'w-1', start: _clock.subtract(const Duration(days: 1)), end: _clock.subtract(const Duration(days: 1)).add(const Duration(minutes: 45)), activity: 'BIKING', distanceM: 15000, caloriesKcal: 400, avgHeartRate: 130, maxHeartRate: 160),
        HcWorkout(externalId: 'w-2', start: _clock.subtract(const Duration(days: 2)), end: _clock.subtract(const Duration(days: 2)).add(const Duration(minutes: 30)), activity: 'ROWING_MACHINE'),
      ]);
      final service = HealthImportService(source: src, lifestyle: w.service, repository: w.repo, marks: marks, clock: () => _clock);
      final r = await service.importRecent();
      expect(r.cardioAdded, 2);
      expect(r.cardioSkipped, 1);
      await service.importRecent();
      final all = await w.repo.recentCardio();
      expect(all.length, 3);
      final bike = all.firstWhere((c) => c.activity == 'cycling');
      expect(bike.fromDevice, isTrue);
      expect(bike.avgHeartRate, 130);
      expect(bike.caloriesKcal, 400);
      final row = all.firstWhere((c) => c.activity == 'custom');
      expect(row.customActivity, 'Rowing Machine');
      expect(row.caloriesKcal, isNull);
      expect(row.distanceM, isNull);
      expect(all.firstWhere((c) => c.activity == 'running' && !c.fromDevice).fromDevice, isFalse);
      await w.expectCleanSync();
    });

    test('activity names map to the app list', () {
      expect(cardioActivityFor('WALKING').activity, 'walking');
      expect(cardioActivityFor('RUNNING_TREADMILL').activity, 'running');
      expect(cardioActivityFor('BIKING').activity, 'cycling');
      expect(cardioActivityFor('SWIMMING_POOL').custom, 'Swimming Pool');
    });
  });
}