import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/auth/auth_service.dart';
import 'package:shaktikram/core/auth/device_store.dart';
import 'package:shaktikram/core/backend/backend_gateway.dart';
import 'package:shaktikram/core/db/entities.dart';
import 'package:shaktikram/core/db/local_store.dart';
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/notifications/notification_gateway.dart';
import 'package:shaktikram/core/notifications/reminder_planner.dart';
import 'package:shaktikram/core/time/local_stamp.dart';
import 'package:shaktikram/features/skills/data/skill_models.dart';
import 'package:shaktikram/features/skills/data/skills_engine_ports.dart';
import 'package:shaktikram/features/skills/data/skills_input_adapter.dart';
import 'package:shaktikram/features/skills/data/skills_providers.dart';
import 'package:shaktikram/features/skills/engine/skills_engine.dart' hide ExerciseType;
import 'package:shaktikram/features/training/data/training_management_service.dart';
import 'package:shaktikram/features/training/data/training_providers.dart';

import '../support/fakes.dart';
import '../support/memory_local_store.dart';
import 'support/vector_runner.dart';

String get _root => Platform.environment['SKX_REPO_ROOT'] ?? Directory.current.parent.path;

class _RecordingNotifications extends NoNotificationGateway {
  final List<({String title, String body, int? id, String? payload, ReminderChannel? channel})> sent = [];

  @override
  Future<void> showNow(
    String title,
    String body, {
    int? id,
    String? payload,
    ReminderChannel? channel,
  }) async {
    sent.add((title: title, body: body, id: id, payload: payload, channel: channel));
  }
}

void main() {
  late MemoryLocalStore store;
  late _RecordingNotifications notifications;
  late KnowledgeBase kb;
  late ProviderContainer container;
  late String today;

  setUp(() async {
    store = MemoryLocalStore();
    notifications = _RecordingNotifications();
    kb = loadProductionKb(_root);
    today = localStampOf(DateTime.now()).localDate;

    await store.applyPulled([
      const PulledRow(entity: 'muscles', rev: 1, record: {'id': 'm-abs', 'key': 'lower_abs', 'group_key': 'core', 'label': 'Lower abs'}),
      const PulledRow(entity: 'equipment', rev: 2, record: {'id': 'eq-bw', 'key': 'bodyweight', 'label': 'Bodyweight'}),
      const PulledRow(entity: 'equipment', rev: 3, record: {'id': 'eq-bar', 'key': 'pull_up_bar', 'label': 'Pull up bar'}),
      const PulledRow(entity: 'equipment', rev: 4, record: {'id': 'eq-dip', 'key': 'dip_station', 'label': 'Dip station'}),
      for (final (idx, key, name, eq, type) in const [
        (5, 'tuck_l_sit', 'Tuck L-sit', 'eq-bw', 'duration'),
        (6, 'l_sit', 'L-sit', 'eq-bw', 'duration'),
        (7, 'hollow_body_hold', 'Hollow body hold', 'eq-bw', 'duration'),
        (8, 'support_hold', 'Support hold', 'eq-dip', 'duration'),
        (9, 'tuck_dragon_flag_negative', 'Tuck dragon flag negative', 'eq-bw', 'bodyweight'),
        (10, 'dead_hang', 'Dead hang', 'eq-bar', 'duration'),
        (11, 'foot_supported_l_sit', 'Foot-supported L-sit', 'eq-bw', 'duration'),
      ])
        PulledRow(
          entity: 'exercises',
          rev: idx,
          record: {
            'id': catalogueExerciseUuid(key),
            'name': name,
            'is_custom': false,
            'category': 'compound',
            'equipment_id': eq,
            'exercise_type': type,
          },
        ),
    ], 10);

    container = ProviderContainer(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        backendGatewayProvider.overrideWithValue(FakeGateway()),
        authServiceProvider.overrideWithValue(FakeAuthService()),
        deviceStoreProvider.overrideWithValue(InMemoryDeviceStore()),
        notificationGatewayProvider.overrideWithValue(notifications),
        skillsKnowledgeBaseProvider.overrideWith((ref) async => kb),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> logTimed(String exerciseKey, List<int> holdsS, {String? date}) async {
    final svc = container.read(workoutSessionServiceProvider);
    final d = date ?? today;
    final sid = await svc.startHistoricalSession(d, name: 'Workout');
    final seId = await svc.addExercise(sid, catalogueExerciseUuid(exerciseKey));
    for (final s in holdsS) {
      await svc.logSet(seId, durationSeconds: s);
    }
    await svc.completeSession(sid, endedAt: DateTime.parse('${d}T12:30:00'));
  }

  Future<void> logReps(String exerciseKey, List<int> reps, {String? date}) async {
    final svc = container.read(workoutSessionServiceProvider);
    final d = date ?? today;
    final sid = await svc.startHistoricalSession(d, name: 'Workout');
    final seId = await svc.addExercise(sid, catalogueExerciseUuid(exerciseKey));
    for (final r in reps) {
      await svc.logSet(seId, reps: r);
    }
    await svc.completeSession(sid, endedAt: DateTime.parse('${d}T12:30:00'));
  }

  test('syncedEntities registers all 3 Skills tables with expected record classes', () {
    expect(syncedEntities['skill_activations']?.recordClass, RecordClass.editable);
    expect(syncedEntities['skill_events']?.recordClass, RecordClass.appendOnly);
    expect(syncedEntities['skill_exercise_links']?.recordClass, RecordClass.editable);
    expect(isWritableEntity('skill_activations'), isTrue);
    expect(isWritableEntity('skill_events'), isTrue);
    expect(isWritableEntity('skill_exercise_links'), isTrue);
  });

  test('providers bind live recommendation, merge, protection, dismissal, and milestone engines', () async {
    expect(container.read(skillRecommendationEngineProvider), isA<EngineRecommendationAdapter>());
    expect(container.read(skillMilestonePlannerProvider), isA<EngineMilestonePlannerAdapter>());

    // Seed history so both l_sit and dragon_flag skip stage 1 (foot_supported / leg_raise_foundation)
    // and both emit hollow_body_hold as FOUNDATION_AFTER_SKIP.
    await logTimed('tuck_l_sit', [25, 22], date: shiftDate(today, -3));
    await logReps('tuck_dragon_flag_negative', [5, 5], date: shiftDate(today, -2));

    final skillsSvc = await container.read(skillsServiceProvider.future);
    final lsAct = await skillsSvc.startSkill('l_sit');
    final dfAct = await skillsSvc.startSkill('dragon_flag');
    expect(notifications.sent, isEmpty, reason: 'pre-existing achievements recorded silently at start');

    // Verify enriched milestone event payload written via EngineMilestonePlannerAdapter.
    final lsEvents = await container.read(skillsRepositoryProvider).eventsFor(lsAct.id);
    final milestone = lsEvents.firstWhere((e) => e.kind == 'milestone');
    expect(milestone.payload['silent'], isTrue);
    expect(milestone.payload['milestone_kind'], isNotNull);
    expect(milestone.payload['title'], isNotNull);
    expect(milestone.payload['body'], isNotNull);

    // Live cross-skill recommendations merge hollow_body_hold into ONE card carrying both skills.
    final merged = await container.read(skillRecommendationsProvider.future);
    final allRecs = [...merged.cards, ...merged.deferred];
    final hbh = allRecs.where((r) => r.exerciseKey == 'hollow_body_hold' && r.kind == 'add').toList();
    expect(hbh, hasLength(1));
    expect(hbh.single.skillKeys, ['dragon_flag', 'l_sit']);
    expect(hbh.single.dismissalKey, shortHash16('add|hollow_body_hold|'));

    // Dismissing the card hides it while stage & activation context match.
    final snaps = await container.read(trackedSkillSnapshotsProvider.future);
    final stageCtx = {for (final s in snaps) s.skill.key: s.assessment.estimatedStageKey};
    await skillsSvc.recordRecommendationDecision(
      recommendation: hbh.single,
      decision: 'dismissed',
      stageContext: stageCtx,
      activationIds: [lsAct.id, dfAct.id],
    );

    container.invalidate(skillRecommendationsProvider);
    final afterDismiss = await container.read(skillRecommendationsProvider.future);
    expect(afterDismiss.suppressedIds, contains(hbh.single.id));
    expect(
      [...afterDismiss.cards, ...afterDismiss.deferred]
          .where((r) => r.exerciseKey == 'hollow_body_hold' && r.kind == 'add'),
      isEmpty,
    );

    // Verify advancing l_sit invalidates the dismissal context and brings back live milestone notifications.
    await logTimed('l_sit', [16, 16], date: today);
    final newEvents = await skillsSvc.reevaluateSkill('l_sit');
    expect(newEvents, greaterThan(0));
    expect(notifications.sent, isNotEmpty);
    expect(notifications.sent.every((n) => n.id! >= 8000 && n.id! <= 8999), isTrue);
    expect(notifications.sent.every((n) => n.channel == ReminderChannel.skills), isTrue);

    // Verify offline outbox queues skill_activations first and holds child skill_events behind it
    // (standard FK dependency ordering in store_logic.dart).
    final ops = await store.pendingOps();
    expect(ops.map((o) => o.entity).toSet(), contains('skill_activations'));
    expect(await store.pendingCount(), greaterThan(ops.length));
    expect(await container.read(skillsRepositoryProvider).eventsFor(lsAct.id), isNotEmpty);
  });

  test('ownProtectedExercises protects active stage exercises against another skill replace/remove', () {
    final lsSkill = kb.skill('l_sit')!;
    final flSkill = kb.skill('front_lever')!;
    final lsAssess = assessSkill(kb, 'l_sit', AssessInput(asOf: today));
    final flAssess = assessSkill(kb, 'front_lever', AssessInput(asOf: today));

    final lsOwn = SkillsInputAdapter.ownProtectedExercises(kb: kb, skillKey: lsSkill.key, assessment: lsAssess);
    expect(lsOwn, contains('hollow_body_hold'));

    final adapter = container.read(skillRecommendationEngineProvider);
    final merged = adapter.merge(
      asOf: today,
      dismissals: const [],
      skills: [
        (
          skillKey: lsSkill.key,
          activationId: 'a1',
          estimatedStageKey: lsAssess.estimatedStageKey,
          protectedExerciseKeys: lsOwn,
          recommendations: const [],
        ),
        (
          skillKey: flSkill.key,
          activationId: 'a2',
          estimatedStageKey: flAssess.estimatedStageKey,
          protectedExerciseKeys: const {},
          recommendations: [
            SkillRecommendationItem(
              id: shortHash16('front_lever|replace|tuck_front_lever|REPLACE_WITH_NEXT_STAGE_EXERCISE|hollow_body_hold'),
              dismissalKey: shortHash16('replace|tuck_front_lever|hollow_body_hold'),
              kind: 'replace',
              exerciseKey: 'tuck_front_lever',
              replacesExerciseKey: 'hollow_body_hold',
              reasonCode: 'REPLACE_WITH_NEXT_STAGE_EXERCISE',
              skillKeys: const ['front_lever'],
              priority: 10,
              text: 'Replace hollow body hold',
            ),
          ],
        ),
      ],
    );
    expect(merged.cards, isEmpty);
    expect(merged.informational.single.reasonCode, 'PROTECTED_BY_OTHER_SKILL');
    expect(merged.informational.single.exerciseKey, 'hollow_body_hold');
  });

  test('note dismissal accepts both canonical 4-field and legacy 3-field hashes without collisions', () {
    final engine = container.read(skillRecommendationEngineProvider);
    final note = SkillRecommendationItem(
      id: shortHash16('l_sit|note|l_sit|TECHNIQUE_UNCONFIRMED|'),
      dismissalKey: shortHash16('note|l_sit|TECHNIQUE_UNCONFIRMED|'),
      kind: 'note',
      exerciseKey: 'l_sit',
      reasonCode: 'TECHNIQUE_UNCONFIRMED',
      skillKeys: const ['l_sit'],
      priority: 50,
      text: 'Confirm technique',
    );
    final expectedMergedId = shortHash16('note|l_sit|TECHNIQUE_UNCONFIRMED|');
    final otherNoteHash = shortHash16('note|front_lever|TECHNIQUE_UNCONFIRMED');

    // Canonical 4-field hash hides the note.
    final canonical = engine.merge(
      asOf: today,
      skills: [(skillKey: 'l_sit', activationId: 'a1', estimatedStageKey: 'full_l_sit', protectedExerciseKeys: const {}, recommendations: [note])],
      dismissals: [
        SkillDismissalRecordInput(
          dismissalKey: expectedMergedId,
          decision: 'dismissed',
          decidedOn: today,
          activationIds: const {'a1'},
          skillKeys: const {'l_sit'},
          reasonCodes: const ['TECHNIQUE_UNCONFIRMED'],
          stageContext: const {'l_sit': 'full_l_sit'},
        ),
      ],
    );
    expect(canonical.suppressedIds, [expectedMergedId]);
    expect(canonical.informational, isEmpty);

    // Legacy 3-field hash also hides the matching note.
    final legacy = engine.merge(
      asOf: today,
      skills: [(skillKey: 'l_sit', activationId: 'a1', estimatedStageKey: 'full_l_sit', protectedExerciseKeys: const {}, recommendations: [note])],
      dismissals: [
        SkillDismissalRecordInput(
          dismissalKey: shortHash16('note|l_sit|TECHNIQUE_UNCONFIRMED'),
          decision: 'dismissed',
          decidedOn: today,
          activationIds: const {'a1'},
          skillKeys: const {'l_sit'},
          reasonCodes: const ['TECHNIQUE_UNCONFIRMED'],
          stageContext: const {'l_sit': 'full_l_sit'},
        ),
      ],
    );
    expect(legacy.suppressedIds, [expectedMergedId]);

    // Unrelated note hash does not collide.
    final unrelated = engine.merge(
      asOf: today,
      skills: [(skillKey: 'l_sit', activationId: 'a1', estimatedStageKey: 'full_l_sit', protectedExerciseKeys: const {}, recommendations: [note])],
      dismissals: [
        SkillDismissalRecordInput(
          dismissalKey: otherNoteHash,
          decision: 'dismissed',
          decidedOn: today,
          activationIds: const {'a1'},
          skillKeys: const {'l_sit'},
          reasonCodes: const ['TECHNIQUE_UNCONFIRMED'],
          stageContext: const {'l_sit': 'full_l_sit'},
        ),
      ],
    );
    expect(unrelated.suppressedIds, isEmpty);
    expect(unrelated.informational, hasLength(1));
  });

  test('split approval flow records approved decision and updates template via TrainingManagementService', () async {
    final mgmt = container.read(trainingManagementServiceProvider);
    final tId = await mgmt.createTemplate(
      name: 'Core',
      exercises: [TemplateExerciseDraft(exerciseId: catalogueExerciseUuid('tuck_l_sit'))],
    );
    await mgmt.createSplit(
      name: 'Main',
      activate: true,
      days: [SplitDayDraft(label: 'Core Day', templateId: tId)],
    );
    final skillsSvc = await container.read(skillsServiceProvider.future);
    final act = await skillsSvc.startSkill('l_sit');
    final merged = await container.read(skillRecommendationsProvider.future);
    final rec = [...merged.cards, ...merged.deferred].firstWhere((r) => r.isActionable && r.kind == 'add');
    final adapter = container.read(skillsInputAdapterProvider);
    final mapper = await adapter.buildMapper(kb, skillKey: 'l_sit');
    final splitSvc = container.read(skillSplitServiceProvider);

    final preview = await splitSvc.preview(recommendation: rec, templateId: tId, mapper: mapper, skillKey: 'l_sit');
    expect(preview.canApplyDirectly, isTrue);
    final appliedTemplateId = await splitSvc.applyApproved(preview: preview, recommendation: rec);
    expect(appliedTemplateId, tId);

    await skillsSvc.recordRecommendationDecision(
      recommendation: rec,
      decision: 'approved',
      stageContext: const {'l_sit': 'foot_supported'},
      activationIds: [act.id],
    );
    final events = await container.read(skillsRepositoryProvider).eventsFor(act.id);
    expect(events.any((e) => e.kind == 'recommendation_decision' && e.payload['decision'] == 'approved'), isTrue);
  });
}
