import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/local_store.dart';
import '../../../core/notifications/notification_gateway.dart';
import '../../../core/sync/change_writer.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/time/local_stamp.dart';
import '../../lifestyle/data/lifestyle_providers.dart';
import '../../training/data/training_providers.dart';
import '../engine/skills_engine.dart';
import 'kb_asset_loader.dart';
import 'skill_models.dart';
import 'skill_split_service.dart';
import 'skills_engine_ports.dart';
import 'skills_input_adapter.dart';
import 'skills_repository.dart';
import 'skills_service.dart';

/// Loads and caches the bundled C2.2 Skills knowledge base once per session.
/// Adding a new skill JSON in `assets/skills/skills/` requires no code change.
final skillsKnowledgeBaseProvider = FutureProvider<KnowledgeBase>((ref) {
  return loadBundledKnowledgeBase();
});

final skillsRepositoryProvider = Provider<SkillsRepository>(
  (ref) => SkillsRepository(ref.read(localStoreProvider)),
);

final skillsInputAdapterProvider = Provider<SkillsInputAdapter>(
  (ref) => SkillsInputAdapter(
    store: ref.read(localStoreProvider),
    trainingRepo: ref.read(trainingRepositoryProvider),
    lifestyleRepo: ref.read(lifestyleRepositoryProvider),
    skillsRepo: ref.read(skillsRepositoryProvider),
  ),
);

final skillSplitServiceProvider = Provider<SkillSplitService>(
  (ref) => SkillSplitService(
    trainingRepo: ref.read(trainingRepositoryProvider),
    trainingManagement: ref.read(trainingManagementServiceProvider),
  ),
);

/// Bound directly to the pure-Dart `recommend` and `mergeRecommendations` engine functions.
final skillRecommendationEngineProvider = Provider<SkillRecommendationEnginePort>(
  (ref) => const EngineRecommendationAdapter(),
);

/// Bound directly to the pure-Dart `planMilestoneEvents` notification planner (A2 2.5 / RULES 18.8).
final skillMilestonePlannerProvider = Provider<SkillMilestonePlannerPort>(
  (ref) => const EngineMilestonePlannerAdapter(),
);

final skillsServiceProvider = FutureProvider<SkillsService>((ref) async {
  final kb = await ref.watch(skillsKnowledgeBaseProvider.future);
  return SkillsService(
    writer: ref.read(changeWriterProvider),
    skillsRepo: ref.read(skillsRepositoryProvider),
    trainingRepo: ref.read(trainingRepositoryProvider),
    trainingManagement: ref.read(trainingManagementServiceProvider),
    adapter: ref.read(skillsInputAdapterProvider),
    notifications: ref.read(notificationGatewayProvider),
    kb: kb,
    milestonePlanner: ref.read(skillMilestonePlannerProvider),
  );
});

/// All live (non-stopped) skill activations. Watches `dataRevisionProvider` so UI refreshes after any write/sync.
final skillActivationsProvider = FutureProvider<List<SkillActivation>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(skillsRepositoryProvider).activations();
});

/// All skill activations including stopped history.
final skillActivationHistoryProvider = FutureProvider<List<SkillActivation>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(skillsRepositoryProvider).activations(includeStopped: true);
});

/// All available KB skill definitions sorted by name (data-driven; zero hardcoded skill list).
final availableSkillsProvider = FutureProvider<List<SkillDef>>((ref) async {
  final kb = await ref.watch(skillsKnowledgeBaseProvider.future);
  return kb.skills.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});

/// Computed live snapshot for one skill (active, paused, or inactive preview — inactive skills are NEVER written).
final skillSnapshotProvider = FutureProvider.family<SkillSnapshot?, String>((ref, skillKey) async {
  ref.watch(dataRevisionProvider);
  final kb = await ref.watch(skillsKnowledgeBaseProvider.future);
  final skill = kb.skill(skillKey);
  if (skill == null) return null;

  final skillsRepo = ref.watch(skillsRepositoryProvider);
  final activation = await skillsRepo.liveActivation(skillKey);
  if (activation == null) return null;

  final asOf = localStampOf(DateTime.now()).localDate;
  final adapter = ref.watch(skillsInputAdapterProvider);
  final mapper = await adapter.buildMapper(kb, skillKey: skillKey);
  final input = await adapter.buildAssessInput(
    kb: kb,
    skillKey: skillKey,
    asOf: asOf,
    activationId: activation.id,
    mapper: mapper,
  );
  final assessment = assessSkill(kb, skillKey, input);
  final inspection = mapper.inspectSkill(skill);
  final events = await skillsRepo.eventsFor(activation.id);
  final lastMaint = await adapter.lastMaintenanceLogDate(
    skill: skill,
    mapper: mapper,
    asOf: asOf,
  );

  return SkillSnapshot(
    skill: skill,
    activation: activation,
    assessment: assessment,
    unmappedKeys: inspection.unmappedKeys,
    typeMismatches: inspection.typeMismatches,
    mappings: inspection.mappings,
    events: events,
    lastMaintenanceLogDate: lastMaint,
    kbVersionChanged: activation.kbVersion != skill.kbVersion,
  );
});

/// Live read-only snapshots for every tracked (`active` or `mastered`) skill.
final trackedSkillSnapshotsProvider = FutureProvider<List<SkillSnapshot>>((ref) async {
  ref.watch(dataRevisionProvider);
  final activations = await ref.watch(skillActivationsProvider.future);
  final out = <SkillSnapshot>[];
  for (final a in activations) {
    if (!a.isTracked) continue;
    final snap = await ref.watch(skillSnapshotProvider(a.skillKey).future);
    if (snap != null) out.add(snap);
  }
  return out;
});

/// Merged cross-skill recommendations across all tracked skills (live `recommend` + `mergeRecommendations`).
final skillRecommendationsProvider = FutureProvider<SkillMergedRecommendations>((ref) async {
  ref.watch(dataRevisionProvider);
  final snapshots = await ref.watch(trackedSkillSnapshotsProvider.future);
  if (snapshots.isEmpty) return const SkillMergedRecommendations();

  final kb = await ref.watch(skillsKnowledgeBaseProvider.future);
  final adapter = ref.watch(skillsInputAdapterProvider);
  final skillsRepo = ref.watch(skillsRepositoryProvider);
  final engine = ref.watch(skillRecommendationEngineProvider);
  final asOf = localStampOf(DateTime.now()).localDate;
  final activeKeys = {for (final s in snapshots) s.skill.key};
  final assessments = {for (final s in snapshots) s.skill.key: s.assessment};

  final bundles = <SkillRecommendationBundleInput>[];

  for (final snap in snapshots) {
    final mapper = await adapter.buildMapper(kb, skillKey: snap.skill.key);
    final otherProtectedKeys = SkillsInputAdapter.protectedExercisesFor(
      kb: kb,
      targetSkillKey: snap.skill.key,
      assessmentsBySkill: assessments,
    );
    final ownProtectedKeys = SkillsInputAdapter.ownProtectedExercises(
      kb: kb,
      skillKey: snap.skill.key,
      assessment: snap.assessment,
    );
    final input = await adapter.buildAssessInput(
      kb: kb,
      skillKey: snap.skill.key,
      asOf: asOf,
      activationId: snap.activation.id,
      mapper: mapper,
    );
    final ctx = await adapter.buildRecommendContext(
      kb: kb,
      skillKey: snap.skill.key,
      asOf: asOf,
      mapper: mapper,
      activeSkillKeys: activeKeys,
      protectedExerciseKeys: otherProtectedKeys,
    );
    final recs = engine.recommend(
      kb: kb,
      skillKey: snap.skill.key,
      assessment: snap.assessment,
      input: input,
      context: ctx,
    );
    bundles.add((
      skillKey: snap.skill.key,
      activationId: snap.activation.id,
      estimatedStageKey: snap.assessment.estimatedStageKey,
      // mergeRecommendations expects each bundle's OWN protected exercises (checked against OTHER skills).
      protectedExerciseKeys: ownProtectedKeys,
      recommendations: recs,
    ));
  }

  final dismissals = await skillsRepo.dismissalRecords();
  final mergeCfg = kb.recommendationRules['merge'];
  final maxCards = mergeCfg is Map ? (mergeCfg['max_actionable_cards'] as num?)?.toInt() ?? 3 : 3;
  final dismissalDays = mergeCfg is Map ? (mergeCfg['dismissal_days'] as num?)?.toInt() ?? 30 : 30;
  return engine.merge(
    skills: bundles,
    asOf: asOf,
    dismissals: dismissals,
    maxActionableCards: maxCards,
    dismissalDays: dismissalDays,
  );
});
