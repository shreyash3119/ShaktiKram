import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/auth/auth_service.dart';
import 'package:shaktikram/core/auth/device_store.dart';
import 'package:shaktikram/core/backend/backend_gateway.dart';
import 'package:shaktikram/core/db/local_store.dart';
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/notifications/notification_gateway.dart';
import 'package:shaktikram/core/notifications/reminder_planner.dart';
import 'package:shaktikram/core/sync/change_writer.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_repository.dart';
import 'package:shaktikram/features/skills/data/skill_models.dart';
import 'package:shaktikram/features/skills/data/skill_split_service.dart';
import 'package:shaktikram/features/skills/data/skills_engine_ports.dart';
import 'package:shaktikram/features/skills/data/skills_input_adapter.dart';
import 'package:shaktikram/features/skills/data/skills_repository.dart';
import 'package:shaktikram/features/skills/data/skills_service.dart';
import 'package:shaktikram/features/skills/engine/skills_engine.dart' hide ExerciseType;
import 'package:shaktikram/features/training/data/exercise_type.dart';
import 'package:shaktikram/features/training/data/training_management_service.dart';
import 'package:shaktikram/features/training/data/training_repository.dart';
import 'package:shaktikram/features/training/data/workout_session_service.dart';

import '../support/fakes.dart';
import '../support/memory_local_store.dart';

String get _root => Platform.environment['SKX_REPO_ROOT'] ?? Directory.current.parent.path;

Map<String, dynamic> _readJson(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

KnowledgeBase _loadKb(String root) {
  final assets = '$root/application/assets/skills';
  final names = Directory('$assets/skills')
      .listSync()
      .whereType<File>()
      .map((f) => f.path.split(Platform.pathSeparator).last)
      .where((n) => n.endsWith('.json'))
      .toList()
    ..sort();
  return buildKnowledgeBase(
    skillJson: [for (final n in names) _readJson('$assets/skills/$n')],
    exercisesJson: _readJson('$assets/exercises.json'),
    metricContractJson: _readJson('$assets/rules/metric_contract.json'),
    inferenceRulesJson: _readJson('$assets/rules/inference_rules.json'),
    recommendationRulesJson: _readJson('$assets/rules/recommendation_rules.json'),
  );
}

class _FakeNotifications extends NoNotificationGateway {
  final List<({String title, String body, int? id, String? payload, ReminderChannel? channel})> sent = [];

  @override
  Future<void> showNow(String title, String body, {int? id, String? payload, ReminderChannel? channel}) async {
    sent.add((title: title, body: body, id: id, payload: payload, channel: channel));
  }
}

Future<void> _seedRef(MemoryLocalStore store) async {
  await store.applyPulled([
    const PulledRow(entity: 'muscles', rev: 1, record: {'id': 'm-abs', 'key': 'lower_abs', 'group_key': 'core', 'label': 'Lower abs'}),
    const PulledRow(entity: 'muscles', rev: 2, record: {'id': 'm-uabs', 'key': 'upper_abs', 'group_key': 'core', 'label': 'Upper abs'}),
    const PulledRow(entity: 'muscles', rev: 3, record: {'id': 'm-quad', 'key': 'quadriceps', 'group_key': 'legs', 'label': 'Quadriceps'}),
    const PulledRow(entity: 'equipment', rev: 4, record: {'id': 'eq-bw', 'key': 'bodyweight', 'label': 'Bodyweight'}),
    const PulledRow(entity: 'equipment', rev: 5, record: {'id': 'eq-bar', 'key': 'pull_up_bar', 'label': 'Pull up bar'}),
    // Built-in catalogue L-sit row (duration)
    PulledRow(entity: 'exercises', rev: 6, record: {
      'id': catalogueExerciseUuid('l_sit'),
      'name': 'L-sit',
      'is_custom': false,
      'category': 'compound',
      'equipment_id': 'eq-bw',
      'exercise_type': 'duration',
    }),
    // Built-in catalogue tuck L-sit row (duration)
    PulledRow(entity: 'exercises', rev: 7, record: {
      'id': catalogueExerciseUuid('tuck_l_sit'),
      'name': 'Tuck L-sit',
      'is_custom': false,
      'category': 'compound',
      'equipment_id': 'eq-bw',
      'exercise_type': 'duration',
    }),
    // Existing catalogue row with legacy weighted type (O6 TYPE_MISMATCH scenario)
    PulledRow(entity: 'exercises', rev: 8, record: {
      'id': catalogueExerciseUuid('hanging_knee_raise'),
      'name': 'Hanging knee raise',
      'is_custom': false,
      'category': 'isolation',
      'equipment_id': 'eq-bar',
      'exercise_type': 'weighted',
    }),
  ], 8);
}

void main() {
  late ProviderContainer container;
  late MemoryLocalStore store;
  late ChangeWriter writer;
  late TrainingRepository trainingRepo;
  late TrainingManagementService trainingMgmt;
  late WorkoutSessionService sessionSvc;
  late LifestyleRepository lifestyleRepo;
  late SkillsRepository skillsRepo;
  late SkillsInputAdapter adapter;
  late _FakeNotifications notifications;
  late KnowledgeBase kb;
  late SkillsService service;
  late SkillSplitService splitSvc;
  DateTime now = DateTime(2026, 12, 20, 12);

  setUp(() async {
    now = DateTime(2026, 12, 20, 12);
    store = MemoryLocalStore();
    await _seedRef(store);
    container = ProviderContainer(overrides: [
      localStoreProvider.overrideWithValue(store),
      backendGatewayProvider.overrideWithValue(FakeGateway()),
      authServiceProvider.overrideWithValue(FakeAuthService()),
      deviceStoreProvider.overrideWithValue(InMemoryDeviceStore()),
    ]);
    addTearDown(container.dispose);
    writer = container.read(changeWriterProvider);
    trainingRepo = TrainingRepository(store);
    trainingMgmt = TrainingManagementService(writer: writer, repository: trainingRepo, clock: () => now);
    sessionSvc = WorkoutSessionService(writer: writer, repository: trainingRepo, clock: () => now);
    lifestyleRepo = LifestyleRepository(store);
    skillsRepo = SkillsRepository(store);
    adapter = SkillsInputAdapter(
      store: store,
      trainingRepo: trainingRepo,
      lifestyleRepo: lifestyleRepo,
      skillsRepo: skillsRepo,
    );
    notifications = _FakeNotifications();
    kb = _loadKb(_root);
    service = SkillsService(
      writer: writer,
      skillsRepo: skillsRepo,
      trainingRepo: trainingRepo,
      trainingManagement: trainingMgmt,
      adapter: adapter,
      notifications: notifications,
      kb: kb,
      clock: () => now,
    );
    splitSvc = SkillSplitService(trainingRepo: trainingRepo, trainingManagement: trainingMgmt);
  });

  Future<List<String>> logTimedSets(String exerciseId, List<int> durationsS, {required String date}) async {
    final sid = await sessionSvc.startHistoricalSession(date, name: 'Practice');
    final seId = await sessionSvc.addExercise(sid, exerciseId);
    final ids = <String>[];
    for (final d in durationsS) {
      ids.add(await sessionSvc.logSet(seId, durationSeconds: d));
    }
    await sessionSvc.completeSession(sid, endedAt: DateTime.parse('${date}T12:30:00'));
    return ids;
  }

  test('inactive skills stay passive: never evaluated, written, or notified', () async {
    await logTimedSets(catalogueExerciseUuid('tuck_l_sit'), [25, 22], date: '2026-12-18');
    final written = await service.reevaluateActiveSkills();
    expect(written, 0);
    expect(await skillsRepo.activations(includeStopped: true), isEmpty);
    expect(notifications.sent, isEmpty);
  });

  test('startSkill records baseline and silences pre-existing milestones (A2 2.5)', () async {
    await logTimedSets(catalogueExerciseUuid('tuck_l_sit'), [25, 22], date: '2026-12-18');
    final act = await service.startSkill('l_sit');
    expect(act.status, 'active');
    expect(act.kbVersion, kb.skill('l_sit')!.kbVersion);
    expect(act.baseline['estimated_stage_key'], isNotEmpty);
    expect(notifications.sent, isEmpty, reason: 'pre-existing achievements must never notify');
    final events = await skillsRepo.eventsFor(act.id);
    expect(events.where((e) => e.kind == 'milestone').every((e) => e.payload['silent'] == true), isTrue);
  });

  test('new logged milestone after activation writes once and notifies in 8000-8999 range', () async {
    final act = await service.startSkill('l_sit');
    await logTimedSets(catalogueExerciseUuid('tuck_l_sit'), [25, 22], date: '2026-12-20');
    final first = await service.reevaluateSkill('l_sit');
    expect(first, greaterThan(0));
    expect(notifications.sent, isNotEmpty);
    for (final n in notifications.sent) {
      expect(n.id, inInclusiveRange(8000, 8999));
      expect(n.channel, ReminderChannel.skills);
      expect(n.payload, 'skills:l_sit');
    }
    final countAfterFirst = notifications.sent.length;
    // Re-running is idempotent: no duplicate events or notifications.
    final second = await service.reevaluateSkill('l_sit');
    expect(second, 0);
    expect(notifications.sent.length, countAfterFirst);
    expect(await skillsRepo.existingEventIds(act.id), isNotEmpty);
  });

  test('deleting supporting set updates recomputed assessment without deleting audit event', () async {
    final act = await service.startSkill('l_sit');
    final setIds = await logTimedSets(catalogueExerciseUuid('tuck_l_sit'), [25, 22], date: '2026-12-20');
    await service.reevaluateSkill('l_sit');
    final eventsBefore = await skillsRepo.eventsFor(act.id);

    final mapper = await adapter.buildMapper(kb, skillKey: 'l_sit');
    final beforeInput = await adapter.buildAssessInput(kb: kb, skillKey: 'l_sit', asOf: '2026-12-20', activationId: act.id, mapper: mapper);
    final beforeAssess = assessSkill(kb, 'l_sit', beforeInput);
    expect(beforeAssess.stage('tuck_l_sit')!.status, 'verified');

    // Delete set: recomputed assessment drops, historical milestone event stays intact.
    await sessionSvc.deleteSet(setIds.first);
    final afterInput = await adapter.buildAssessInput(kb: kb, skillKey: 'l_sit', asOf: '2026-12-20', activationId: act.id, mapper: mapper);
    final afterAssess = assessSkill(kb, 'l_sit', afterInput);
    expect(afterAssess.stage('tuck_l_sit')!.status, isNot('verified'));
    expect((await skillsRepo.eventsFor(act.id)).length, eventsBefore.length);
  });

  test('pause, resume (silent), stop, and restart lifecycle', () async {
    final act1 = await service.startSkill('l_sit');
    await service.pauseSkill('l_sit');
    await logTimedSets(catalogueExerciseUuid('tuck_l_sit'), [25, 22], date: '2026-12-20');
    expect(await service.reevaluateActiveSkills(), 0);
    expect(notifications.sent, isEmpty);

    await service.resumeSkill('l_sit');
    expect(notifications.sent, isEmpty, reason: 'milestones achieved while paused must be silent on resume');

    await service.stopSkill('l_sit');
    expect(await skillsRepo.liveActivation('l_sit'), isNull);
    expect((await skillsRepo.activations(includeStopped: true)).single.id, act1.id);

    final act2 = await service.restartSkill('l_sit');
    expect(act2.id, isNot(act1.id));
    expect(act2.status, 'active');
  });

  test('exercise mapper resolution order and O6 type mismatch detection', () async {
    // Custom exercise matching alias with the right type
    final customId = await trainingMgmt.createExercise(
      name: 'Floor hollow hold',
      category: 'isolation',
      primaryMuscleIds: ['m-abs'],
      exerciseType: ExerciseType.duration,
    );
    await service.linkExercise(exerciseKey: 'hollow_body_hold', exerciseId: customId);

    final mapper = await adapter.buildMapper(kb, skillKey: 'l_sit');
    final lsit = mapper.resolve('l_sit');
    expect(lsit.source, ExerciseMappingSource.catalogueId);
    expect(lsit.hasTypeMismatch, isFalse);

    final hbh = mapper.resolve('hollow_body_hold');
    expect(hbh.source, ExerciseMappingSource.userLink);
    expect(hbh.exerciseId, customId);

    final inspection = mapper.inspectSkill(kb.skill('l_sit')!);
    expect(inspection.typeMismatches.any((m) => m.exerciseKey == 'hanging_knee_raise' && m.requiredType == ExerciseType.bodyweight), isTrue);

    await service.fixExerciseType(catalogueExerciseUuid('hanging_knee_raise'), ExerciseType.bodyweight);
    final updatedMapper = await adapter.buildMapper(kb, skillKey: 'l_sit');
    expect(updatedMapper.inspectSkill(kb.skill('l_sit')!).typeMismatches, isEmpty);
  });

  test('split approval preview detects shared template, writes hold notes (O4), and supports copy-for-day', () async {
    final tId = await trainingMgmt.createTemplate(
      name: 'Core',
      exercises: [TemplateExerciseDraft(exerciseId: catalogueExerciseUuid('tuck_l_sit'), targetSets: 3)],
    );
    await trainingMgmt.createSplit(
      name: 'PPL',
      activate: true,
      days: [
        SplitDayDraft(label: 'Day A', templateId: tId),
        SplitDayDraft(label: 'Day B', templateId: tId),
      ],
    );
    final mapper = await adapter.buildMapper(kb, skillKey: 'l_sit');
    final rec = SkillRecommendationItem(
      id: 'r1',
      dismissalKey: 'd1',
      kind: 'add',
      exerciseKey: 'l_sit',
      reasonCode: 'ADD_STAGE_MAIN_EXERCISE',
      skillKeys: const ['l_sit'],
      priority: 20,
      text: 'Add L-sit',
      prescription: Prescription(sets: 4, holdS: const [10, 20]),
    );

    final preview = await splitSvc.preview(recommendation: rec, templateId: tId, mapper: mapper, skillKey: 'l_sit');
    expect(preview.isSharedAcrossDays, isTrue);
    expect(preview.affectedDayLabels, ['Day A', 'Day B']);
    final added = preview.proposedExercises.firstWhere((e) => e.exerciseId == catalogueExerciseUuid('l_sit'));
    expect(added.repMin, isNull, reason: 'O4: hold seconds must never be encoded as reps');
    expect(added.repMax, isNull);
    expect(added.notes, contains('10-20 s'));

    final split = (await trainingRepo.activeSplit())!;
    final copyTemplateId = await splitSvc.applyApproved(
      preview: preview,
      recommendation: rec,
      duplicateForDayId: split.days.first.id,
    );
    expect(copyTemplateId, isNot(tId));
    final updatedSplit = (await trainingRepo.activeSplit())!;
    expect(updatedSplit.days[0].templateId, copyTemplateId);
    expect(updatedSplit.days[1].templateId, tId, reason: 'Day B keeps the original shared template');
  });

  test('adapter keeps _other placeholders for unmapped rows and respects O9 equipment availability', () async {
    final unknownId = await trainingMgmt.createExercise(
      name: 'Cable Wrist Roller Custom',
      category: 'isolation',
      primaryMuscleIds: ['m-abs'],
      exerciseType: ExerciseType.weighted,
    );
    final tId = await trainingMgmt.createTemplate(
      name: 'Mixed',
      exercises: [
        TemplateExerciseDraft(exerciseId: unknownId),
        TemplateExerciseDraft(exerciseId: catalogueExerciseUuid('l_sit')),
      ],
    );
    await trainingMgmt.createSplit(name: 'S', activate: true, days: [SplitDayDraft(label: 'Day 1', templateId: tId)]);

    await writer.apply([
      PendingChange.upsert('equipment_status_events', {
        'equipment_id': 'eq-bar',
        'status': 'unavailable',
        'occurred_at': '2026-12-19T10:00:00Z',
        'local_date': '2026-12-19',
        'tz_offset_minutes': 0,
      }),
    ]);

    final mapper = await adapter.buildMapper(kb, skillKey: 'l_sit');
    final ctx = await adapter.buildRecommendContext(
      kb: kb,
      skillKey: 'l_sit',
      asOf: '2026-12-20',
      mapper: mapper,
      activeSkillKeys: {'l_sit'},
      protectedExerciseKeys: const {},
    );
    expect(ctx.splitDays.single.exerciseKeysInOrder, ['_other', 'l_sit']);
    expect(ctx.equipmentAvailable, contains('bodyweight'));
    expect(ctx.equipmentAvailable, isNot(contains('pull_up_bar')));
  });
}
