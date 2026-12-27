import '../../../core/db/local_store.dart';
import '../engine/skills_engine.dart';
import 'skill_models.dart';
import 'skills_engine_ports.dart';

/// Reads Skills persisted state from the local database (offline-first). Nothing here talks to the server.
class SkillsRepository {
  SkillsRepository(this._store);

  final LocalStore _store;

  // ---- Activations ----

  /// All live activations (optionally including stopped history), newest start first.
  Future<List<SkillActivation>> activations({bool includeStopped = false}) async {
    final rows = await _store.list('skill_activations');
    return [
      for (final r in rows) SkillActivation.fromRecord(r),
    ].where((a) => includeStopped || !a.isStopped).toList()
      ..sort((a, b) => b.startedOn.compareTo(a.startedOn));
  }

  /// Skills that are actively tracked (`active` or `mastered`). Never includes paused, stopped, or unstarted skills.
  Future<List<SkillActivation>> trackedActivations() async =>
      [for (final a in await activations()) if (a.isTracked) a];

  /// Live non-stopped activation for [skillKey], or null if inactive/stopped.
  Future<SkillActivation?> liveActivation(String skillKey) async {
    for (final a in await activations()) {
      if (a.skillKey == skillKey) return a;
    }
    return null;
  }

  Future<SkillActivation?> activation(String id) async {
    final r = await _store.get('skill_activations', id);
    return r == null || r['deleted_at'] != null ? null : SkillActivation.fromRecord(r);
  }

  // ---- Events ----

  /// All events for one activation, oldest first.
  Future<List<SkillEvent>> eventsFor(String activationId) async {
    final rows = await _store.listByRef('skill_events', 'activation_id', activationId);
    final out = [for (final r in rows) SkillEvent.fromRecord(r)]
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    return out;
  }

  /// Existing event IDs for an activation (used to dedupe deterministic milestone events).
  Future<Set<String>> existingEventIds(String activationId) async =>
      {for (final e in await eventsFor(activationId)) e.id};

  /// Attestations recorded for [activationId] as engine inputs.
  Future<List<Attestation>> attestationsFor(String activationId) async {
    final out = <Attestation>[];
    for (final e in await eventsFor(activationId)) {
      if (e.kind != 'attested' || e.checkpointKey == null) continue;
      final confirmedOn = (e.payload['confirmed_on'] as String?) ?? e.localDate;
      out.add(Attestation(checkpointKey: e.checkpointKey!, confirmedOn: confirmedOn));
    }
    return out;
  }

  /// Overrides (`start_at` | `skip` | `reset`) recorded for [activationId] as engine inputs.
  Future<List<OverrideEntry>> overridesFor(String activationId) async {
    final out = <OverrideEntry>[];
    for (final e in await eventsFor(activationId)) {
      if (e.kind != 'override' || e.stageKey == null) continue;
      final kind = (e.payload['kind'] as String?) ?? 'start_at';
      final on = (e.payload['on'] as String?) ?? e.localDate;
      out.add(OverrideEntry(stageKey: e.stageKey!, kind: kind, on: on));
    }
    return out;
  }

  /// Recommendation decisions across currently live activations for contextual dismissal checks (A2 2.4).
  Future<List<SkillDismissalRecordInput>> dismissalRecords() async {
    final liveIds = {for (final a in await activations()) a.id};
    final seen = <String, SkillDismissalRecordInput>{};
    for (final id in liveIds) {
      for (final e in await eventsFor(id)) {
        if (e.kind != 'recommendation_decision') continue;
        final dk = e.payload['dismissal_key'] as String?;
        final decision = e.payload['decision'] as String?;
        if (dk == null || decision == null) continue;
        final decidedOn = (e.payload['decided_on'] as String?) ?? e.localDate;
        final actIds = (e.payload['activation_ids'] as List?)?.map((x) => x.toString()).toSet() ?? {id};
        final skills = (e.payload['skill_keys'] as List?)?.map((x) => x.toString()).toSet() ?? const <String>{};
        final reasons = (e.payload['reason_codes'] as List?)?.map((x) => x.toString()).toList() ?? const <String>[];
        final stageCtxRaw = e.payload['stage_context'];
        final stageCtx = stageCtxRaw is Map
            ? {for (final kv in stageCtxRaw.entries) kv.key.toString(): kv.value.toString()}
            : const <String, String>{};
        final existing = seen[dk];
        if (existing == null || decidedOn.compareTo(existing.decidedOn) >= 0) {
          seen[dk] = SkillDismissalRecordInput(
            dismissalKey: dk,
            decision: decision,
            decidedOn: decidedOn,
            activationIds: actIds,
            skillKeys: skills,
            reasonCodes: reasons,
            stageContext: stageCtx,
          );
        }
      }
    }
    return seen.values.toList();
  }

  // ---- Exercise Links ----

  /// Live owner-confirmed exercise links (optionally filtered to one skill's links + global links).
  Future<List<SkillExerciseLink>> exerciseLinks({String? skillKey}) async {
    final rows = await _store.list('skill_exercise_links');
    return [for (final r in rows) SkillExerciseLink.fromRecord(r)]
        .where((l) => skillKey == null || l.skillKey == null || l.skillKey == skillKey)
        .toList();
  }

  /// Whether any tracked skill currently exists (used by startup/sync hooks to skip all work immediately).
  Future<bool> hasTrackedSkills() async => (await trackedActivations()).isNotEmpty;
}
