import '../../../core/notifications/notification_gateway.dart';
import '../../../core/notifications/reminder_planner.dart';
import '../../../core/sync/change_writer.dart';
import '../../../core/time/local_stamp.dart';
import '../../training/data/exercise_type.dart' as app_ex;
import '../../training/data/training_management_service.dart';
import '../../training/data/training_repository.dart';
import '../engine/skills_engine.dart';
import 'skill_models.dart';
import 'skills_engine_ports.dart';
import 'skills_input_adapter.dart';
import 'skills_repository.dart';

/// Orchestrates Skills lifecycle, owner actions, persistence, deterministic milestone events,
/// and immediate milestone notifications (ids 8000-8999).
///
/// Key invariants:
/// - All writes go through [ChangeWriter.apply] (offline-first, synced via outbox).
/// - Inactive, paused, and stopped skills are NEVER evaluated, written, or notified.
/// - Starting a skill records its baseline snapshot and silently logs pre-existing milestones (no retro-notifications).
/// - Stopping preserves history; restarting creates a brand new activation with a fresh baseline.
/// - Derived stage/checkpoint state is always recomputed from live `sets` (corrections/deletes propagate automatically).
class SkillsService {
  SkillsService({
    required this.writer,
    required this.skillsRepo,
    required this.trainingRepo,
    required this.trainingManagement,
    required this.adapter,
    required this.notifications,
    required this.kb,
    this.milestonePlanner = const EngineMilestonePlannerAdapter(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final ChangeWriter writer;
  final SkillsRepository skillsRepo;
  final TrainingRepository trainingRepo;
  final TrainingManagementService trainingManagement;
  final SkillsInputAdapter adapter;
  final NotificationGateway notifications;
  final KnowledgeBase kb;
  final SkillMilestonePlannerPort milestonePlanner;
  final DateTime Function() _clock;

  // ---- Lifecycle ----

  /// Starts an inactive skill: evaluates historical baseline, creates `skill_activations`,
  /// and writes baseline milestone events with `silent: true` so pre-existing achievements never notify.
  Future<SkillActivation> startSkill(String skillKey, {String? notes}) async {
    final skill = kb.skill(skillKey);
    if (skill == null) throw ArgumentError('Unknown skill: $skillKey');
    final existing = await skillsRepo.liveActivation(skillKey);
    if (existing != null) {
      throw StateError('Skill "$skillKey" is already ${existing.status}.');
    }

    final stamp = localStampOf(_clock());
    final mapper = await adapter.buildMapper(kb, skillKey: skillKey);
    final input = await adapter.buildAssessInput(
      kb: kb,
      skillKey: skillKey,
      asOf: stamp.localDate,
      mapper: mapper,
    );
    final baseline = assessSkill(kb, skillKey, input);
    final baselineJson = baseline.toJson();

    final activation = PendingChange.upsert('skill_activations', {
      'skill_key': skillKey,
      'status': 'active',
      'started_on': stamp.localDate,
      'kb_version': skill.kbVersion,
      'baseline': baselineJson,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });

    final lastMaint = await adapter.lastMaintenanceLogDate(
      skill: skill,
      mapper: mapper,
      asOf: stamp.localDate,
    );
    // Record any already-satisfied milestones silently so notifications begin strictly after activation (A2 2.5).
    final baselineEvents = milestonePlanner.plan(
      activationId: activation.id,
      skill: skill,
      current: baseline,
      baseline: baseline,
      existingEventIds: const {},
      asOf: stamp.localDate,
      activationStartedOn: stamp.localDate,
      lastMaintenanceLogDate: lastMaint,
    );

    final changes = <PendingChange>[
      activation,
      for (final ev in baselineEvents) _milestoneEventChange(ev, stamp, forceSilent: true),
    ];
    await writer.apply(changes);
    return (await skillsRepo.activation(activation.id))!;
  }

  /// Pauses a live skill. Paused skills are never evaluated, written, or notified.
  Future<void> pauseSkill(String skillKey) async {
    final a = await skillsRepo.liveActivation(skillKey);
    if (a == null || a.isPaused) return;
    await writer.apply([
      PendingChange.upsert('skill_activations', {'status': 'paused'}, id: a.id),
    ]);
  }

  /// Resumes a paused skill. Anything satisfied during the pause is recorded with `silent: true` and NOT notified.
  Future<void> resumeSkill(String skillKey) async {
    final a = await skillsRepo.liveActivation(skillKey);
    if (a == null || !a.isPaused) return;
    await writer.apply([
      PendingChange.upsert('skill_activations', {'status': 'active'}, id: a.id),
    ]);
    await reevaluateSkill(skillKey, isResume: true);
  }

  /// Stops a skill while keeping its activation and event history intact.
  Future<void> stopSkill(String skillKey, {String? notes}) async {
    final a = await skillsRepo.liveActivation(skillKey);
    if (a == null) return;
    await writer.apply([
      PendingChange.upsert('skill_activations', {
        'status': 'stopped',
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      }, id: a.id),
    ]);
  }

  /// Stops any live activation for [skillKey] and starts a fresh activation with a new baseline.
  Future<SkillActivation> restartSkill(String skillKey, {String? notes}) async {
    final existing = await skillsRepo.liveActivation(skillKey);
    if (existing != null) {
      await stopSkill(skillKey);
    }
    return startSkill(skillKey, notes: notes);
  }

  // ---- Attestations & Overrides ----

  /// Confirms a `self_report` or `either` checkpoint once (append-only `skill_events` row),
  /// then re-evaluates the skill.
  Future<void> attestCheckpoint(String skillKey, String checkpointKey, {String? confirmedOn}) async {
    final a = await skillsRepo.liveActivation(skillKey);
    if (a == null) throw StateError('Start "$skillKey" before confirming a checkpoint.');
    final skill = kb.skill(skillKey);
    if (skill?.checkpoint(checkpointKey) == null) {
      throw ArgumentError('Unknown checkpoint "$checkpointKey" for skill "$skillKey".');
    }
    final stamp = localStampOf(_clock());
    final date = confirmedOn ?? stamp.localDate;
    await writer.apply([
      PendingChange.upsert('skill_events', {
        'activation_id': a.id,
        'kind': 'attested',
        'stage_key': skill!.stageOfCheckpoint(checkpointKey)?.key,
        'checkpoint_key': checkpointKey,
        'payload': {'confirmed_on': date},
        ...stamp.toPayload(),
      }),
    ]);
    if (a.isTracked) await reevaluateSkill(skillKey);
  }

  /// Records a `start_at`, `skip`, or `reset` owner override for a stage, then re-evaluates.
  Future<void> addOverride(String skillKey, String stageKey, String kind, {String? onDate}) async {
    if (kind != 'start_at' && kind != 'skip' && kind != 'reset') {
      throw ArgumentError('Override kind must be start_at, skip, or reset.');
    }
    final a = await skillsRepo.liveActivation(skillKey);
    if (a == null) throw StateError('Start "$skillKey" before adding an override.');
    final skill = kb.skill(skillKey);
    if (skill?.stage(stageKey) == null) {
      throw ArgumentError('Unknown stage "$stageKey" for skill "$skillKey".');
    }
    final stamp = localStampOf(_clock());
    await writer.apply([
      PendingChange.upsert('skill_events', {
        'activation_id': a.id,
        'kind': 'override',
        'stage_key': stageKey,
        'payload': {'kind': kind, 'on': onDate ?? stamp.localDate},
        ...stamp.toPayload(),
      }),
    ]);
    if (a.isTracked) await reevaluateSkill(skillKey);
  }

  // ---- Exercise Mapping (explicit owner confirmation only) ----

  /// Links a KB [exerciseKey] to an existing [exerciseId] (optionally scoped to [skillKey]).
  Future<void> linkExercise({
    required String exerciseKey,
    required String exerciseId,
    String? skillKey,
  }) async {
    if (exerciseKey.startsWith('_')) {
      throw ArgumentError('Reserved placeholder key cannot be linked.');
    }
    final existing = await skillsRepo.exerciseLinks();
    final match = existing
        .where((l) => l.exerciseKey == exerciseKey && l.skillKey == skillKey)
        .firstOrNull;
    await writer.apply([
      PendingChange.upsert('skill_exercise_links', {
        if (skillKey != null) 'skill_key': skillKey,
        'exercise_key': exerciseKey,
        'exercise_id': exerciseId,
      }, id: match?.id),
    ]);
  }

  Future<void> unlinkExercise(String linkId) =>
      writer.delete('skill_exercise_links', linkId);

  /// Explicitly creates a library exercise from a KB entry (never called silently!) and links it.
  Future<String> createAndLinkExercise(String exerciseKey, {String? skillKey}) async {
    final def = kb.exercise(exerciseKey);
    if (def == null) throw ArgumentError('Unknown KB exercise: $exerciseKey');
    final muscles = await trainingRepo.muscles();
    final muscleIdByKey = {for (final m in muscles) m.key: m.id};
    final primaryIds = [
      for (final k in def.primaryMuscles)
        if (muscleIdByKey.containsKey(k)) muscleIdByKey[k]!,
    ];
    final secondaryIds = [
      for (final k in def.secondaryMuscles)
        if (muscleIdByKey.containsKey(k)) muscleIdByKey[k]!,
    ];
    if (primaryIds.isEmpty) {
      throw StateError('No matching muscle references found for ${def.name}.');
    }
    final equipment = await trainingRepo.equipment();
    final eqId = def.equipment == null
        ? null
        : equipment.where((e) => e.key == def.equipment).firstOrNull?.id;

    final exId = await trainingManagement.createExercise(
      name: def.name,
      category: def.category,
      equipmentId: eqId,
      primaryMuscleIds: primaryIds,
      secondaryMuscleIds: secondaryIds,
      exerciseType: toAppExerciseType(def.type),
    );
    await linkExercise(exerciseKey: exerciseKey, exerciseId: exId, skillKey: skillKey);
    return exId;
  }

  /// Explicit one-tap fix for O6 (`TYPE_MISMATCH`): changes the exercise's logging type via [TrainingManagementService].
  Future<void> fixExerciseType(String exerciseId, app_ex.ExerciseType requiredType) =>
      trainingManagement.setExerciseType(exerciseId, requiredType);

  // ---- Recommendation Decisions ----

  /// Records a dismissal or approval decision in `skill_events` with full contextual dismissal metadata (A2 2.4).
  Future<void> recordRecommendationDecision({
    required SkillRecommendationItem recommendation,
    required String decision, // dismissed | approved
    required Map<String, String> stageContext,
    required List<String> activationIds,
  }) async {
    if (decision != 'dismissed' && decision != 'approved') {
      throw ArgumentError('Decision must be dismissed or approved.');
    }
    if (activationIds.isEmpty) return;
    final stamp = localStampOf(_clock());
    final primaryActivationId = activationIds.first;
    await writer.apply([
      PendingChange.upsert('skill_events', {
        'activation_id': primaryActivationId,
        'kind': 'recommendation_decision',
        'stage_key': recommendation.stageKey,
        'payload': {
          'dismissal_key': recommendation.dismissalKey,
          'decision': decision,
          'decided_on': stamp.localDate,
          'activation_ids': activationIds,
          'skill_keys': recommendation.skillKeys,
          'reason_codes': recommendation.reasonCodes.isNotEmpty
              ? recommendation.reasonCodes
              : [recommendation.reasonCode],
          'stage_context': stageContext,
        },
        ...stamp.toPayload(),
      }),
    ]);
  }

  // ---- Re-evaluation & Notifications ----

  /// Re-evaluates all tracked (`active` or `mastered`) skills from live sets.
  /// Returns the number of newly written milestone events.
  /// Inactive, paused, and stopped skills are completely skipped.
  Future<int> reevaluateActiveSkills({bool isResume = false}) async {
    final tracked = await skillsRepo.trackedActivations();
    if (tracked.isEmpty) return 0;
    var written = 0;
    for (final a in tracked) {
      written += await reevaluateSkill(a.skillKey, isResume: isResume);
    }
    return written;
  }

  /// Re-evaluates one tracked skill from live history, writes any new deterministic milestone events,
  /// updates `status` between `active`/`mastered` if needed, and dispatches immediate notifications (8000-8999).
  Future<int> reevaluateSkill(String skillKey, {bool isResume = false}) async {
    final a = await skillsRepo.liveActivation(skillKey);
    if (a == null || !a.isTracked) return 0;
    final skill = kb.skill(skillKey);
    if (skill == null) return 0;

    final stamp = localStampOf(_clock());
    final mapper = await adapter.buildMapper(kb, skillKey: skillKey);
    final input = await adapter.buildAssessInput(
      kb: kb,
      skillKey: skillKey,
      asOf: stamp.localDate,
      activationId: a.id,
      mapper: mapper,
    );
    final current = assessSkill(kb, skillKey, input);
    final baseline = _assessmentFromBaseline(a.baseline);
    final existingIds = await skillsRepo.existingEventIds(a.id);
    final lastMaint = await adapter.lastMaintenanceLogDate(
      skill: skill,
      mapper: mapper,
      asOf: stamp.localDate,
    );

    final events = milestonePlanner.plan(
      activationId: a.id,
      skill: skill,
      current: current,
      baseline: baseline,
      existingEventIds: existingIds,
      asOf: stamp.localDate,
      activationStartedOn: a.startedOn,
      lastMaintenanceLogDate: lastMaint,
      isResume: isResume,
    );

    final changes = <PendingChange>[
      for (final ev in events) _milestoneEventChange(ev, stamp),
    ];

    final targetStatus = current.mastered ? 'mastered' : 'active';
    if (a.status != targetStatus) {
      changes.add(PendingChange.upsert('skill_activations', {'status': targetStatus}, id: a.id));
    }

    if (changes.isNotEmpty) {
      await writer.apply(changes);
    }

    for (final ev in events) {
      if (!ev.shouldNotify) continue;
      await notifications.showNow(
        ev.title,
        ev.body,
        id: ev.notificationId,
        payload: 'skills:${ev.skillKey}',
        channel: ReminderChannel.skills,
      );
    }
    return events.length;
  }

  PendingChange _milestoneEventChange(
    SkillPlannedMilestoneEvent ev,
    LocalStamp stamp, {
    bool forceSilent = false,
  }) => PendingChange.upsert(
    'skill_events',
    {
      'activation_id': ev.activationId,
      'kind': 'milestone',
      if (ev.stageKey != null) 'stage_key': ev.stageKey,
      'payload': {
        ...ev.payload,
        if (forceSilent) 'silent': true,
      },
      ...stamp.toPayload(),
    },
    id: ev.eventId,
  );

  /// Parses the minimal baseline fields stored at Start Skill so pre-existing milestones stay silent.
  Assessment? _assessmentFromBaseline(Map<String, dynamic> b) {
    if (b.isEmpty) return null;
    try {
      final stagesRaw = (b['stages'] as List?) ?? const [];
      final milestonesRaw = b['milestones'] is Map ? Map<String, dynamic>.from(b['milestones'] as Map) : const <String, dynamic>{};
      return Assessment(
        skillKey: (b['skill_key'] as String?) ?? '',
        kbVersion: (b['kb_version'] as String?) ?? '',
        estimatedStageKey: (b['estimated_stage_key'] as String?) ?? '',
        confidence: (b['confidence'] as String?) ?? 'low',
        placementBasis: (b['placement_basis'] as String?) ?? 'none',
        stageSkips: const [],
        stages: [
          for (final s in stagesRaw)
            if (s is Map)
              StageResult(
                key: (s['stage_key'] as String?) ?? '',
                status: (s['status'] as String?) ?? 'not_started',
                basis: (s['basis'] as String?) ?? 'none',
                checkpoints: const [],
              ),
        ],
        mastered: b['mastered'] == true,
        highestVerifiedStageKey: b['highest_verified_stage_key'] as String?,
        highestAttestedStageKey: b['highest_attested_stage_key'] as String?,
        highestHistoricalStageKey: b['highest_historical_stage_key'] as String?,
        highestHistoricalEngagedStageKey: b['highest_historical_engaged_stage_key'] as String?,
        historicalExceedsCurrent: b['historical_exceeds_current'] == true,
        milestones: {
          for (final e in milestonesRaw.entries)
            if (e.value is Map)
              e.key: MilestoneState(
                state: ((e.value as Map)['state'] as String?) ?? 'not_reached',
              ),
        },
        readiness: const [],
        ignoredEvidence: const [],
      );
    } catch (_) {
      return null;
    }
  }
}
