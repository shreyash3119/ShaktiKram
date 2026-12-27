// Assessment input and output models (contract section 6 + A1/A2 extension fields). Pure Dart.
// Dates are ISO `YYYY-MM-DD` strings (the app's local_date); they compare correctly as strings.

num? _num(Object? o) => o is num ? o : null;

class SetEntry {
  SetEntry({required this.setId, required this.setType, required this.completed, this.reps, this.weightKg, this.durationS, this.rpe, this.rir});
  final String setId;
  final String setType; // working | warmup
  final bool completed;
  final num? reps;
  final num? weightKg;
  final num? durationS;
  final num? rpe;
  final num? rir;

  factory SetEntry.fromJson(Map<String, dynamic> j) => SetEntry(
        setId: j['set_id'].toString(),
        setType: (j['set_type'] ?? 'working') as String,
        completed: j['completed'] == true,
        reps: _num(j['reps']),
        weightKg: _num(j['weight_kg']),
        durationS: _num(j['duration_s']),
        rpe: _num(j['rpe']),
        rir: _num(j['rir']),
      );
}

class SessionEntry {
  SessionEntry({required this.sessionId, required this.localDate, required this.sets});
  final String sessionId;
  final String localDate;
  final List<SetEntry> sets;

  factory SessionEntry.fromJson(Map<String, dynamic> j) => SessionEntry(
        sessionId: j['session_id'].toString(),
        localDate: j['local_date'] as String,
        sets: [for (final s in (j['sets'] as List? ?? const [])) SetEntry.fromJson(Map<String, dynamic>.from(s as Map))],
      );
}

class HistoryEntry {
  HistoryEntry({required this.exerciseKey, required this.type, required this.sessions});
  final String exerciseKey;
  final String type; // the exercise's effective type as the app sees it
  final List<SessionEntry> sessions;

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        exerciseKey: j['exercise_key'] as String,
        type: (j['type'] ?? '') as String,
        sessions: [for (final s in (j['sessions'] as List? ?? const [])) SessionEntry.fromJson(Map<String, dynamic>.from(s as Map))],
      );
}

class Attestation {
  Attestation({required this.checkpointKey, required this.confirmedOn});
  final String checkpointKey;
  final String confirmedOn;
  factory Attestation.fromJson(Map<String, dynamic> j) =>
      Attestation(checkpointKey: j['checkpoint_key'] as String, confirmedOn: j['confirmed_on'] as String);
}

/// Owner override: start_at / skip / reset (stored as skill_events of kind `override`).
class OverrideEntry {
  OverrideEntry({required this.stageKey, required this.kind, required this.on});
  final String stageKey;
  final String kind;
  final String on;
  factory OverrideEntry.fromJson(Map<String, dynamic> j) =>
      OverrideEntry(stageKey: j['stage_key'] as String, kind: j['kind'] as String, on: j['on'] as String);
}

class BodyweightEntry {
  BodyweightEntry({required this.localDate, required this.kg});
  final String localDate;
  final num? kg;
  factory BodyweightEntry.fromJson(Map<String, dynamic> j) => BodyweightEntry(localDate: j['local_date'] as String, kg: _num(j['kg']));
}

class AssessInput {
  AssessInput({
    required this.asOf,
    this.bodyweightKg,
    this.bodyweightSeries = const [],
    this.history = const [],
    this.attestations = const [],
    this.overrides = const [],
  });
  final String asOf;
  final num? bodyweightKg; // undated fallback, used only when the series is empty (A2 1.2)
  final List<BodyweightEntry> bodyweightSeries;
  final List<HistoryEntry> history;
  final List<Attestation> attestations;
  final List<OverrideEntry> overrides;

  factory AssessInput.fromJson(Map<String, dynamic> j) => AssessInput(
        asOf: j['as_of'] as String,
        bodyweightKg: _num(j['bodyweight_kg']),
        bodyweightSeries: [for (final b in (j['bodyweight_series'] as List? ?? const [])) BodyweightEntry.fromJson(Map<String, dynamic>.from(b as Map))],
        history: [for (final h in (j['history'] as List? ?? const [])) HistoryEntry.fromJson(Map<String, dynamic>.from(h as Map))],
        attestations: [for (final a in (j['attestations'] as List? ?? const [])) Attestation.fromJson(Map<String, dynamic>.from(a as Map))],
        overrides: [for (final o in (j['overrides'] as List? ?? const [])) OverrideEntry.fromJson(Map<String, dynamic>.from(o as Map))],
      );
}

// ------------------------------------------------------------------ output

class EvidenceRef {
  EvidenceRef(this.sessionId, this.setId);
  final String sessionId;
  final String setId;
  Map<String, dynamic> toJson() => {'session_id': sessionId, 'set_id': setId};
  @override
  bool operator ==(Object other) => other is EvidenceRef && other.sessionId == sessionId && other.setId == setId;
  @override
  int get hashCode => Object.hash(sessionId, setId);
}

class IgnoredSet {
  IgnoredSet(this.setId, this.reasonCode);
  final String setId;
  final String reasonCode; // FUTURE_DATED BEFORE_RESET TYPE_MISMATCH NOT_WORKING NOT_COMPLETED INVALID_VALUE ...
  Map<String, dynamic> toJson() => {'set_id': setId, 'reason_code': reasonCode};
}

class CheckpointResult {
  CheckpointResult({
    required this.key,
    required this.status,
    this.bestValue,
    this.achievedOn,
    this.evidence = const [],
    this.impliedByHigherStage = false,
    this.evidenceGap,
    this.staleOnly = false,
    this.historicalBestValue,
    this.regressed = false,
    this.ignoredSets = const [],
  });

  final String key;
  String status; // met | not_met | unverified | attested
  final double? bestValue;
  final String? achievedOn;
  final List<EvidenceRef> evidence;
  bool impliedByHigherStage;
  final String? evidenceGap; // side_missing | side_unknown
  bool staleOnly;
  double? historicalBestValue;
  bool regressed;
  final List<IgnoredSet> ignoredSets;

  bool get satisfied => status == 'met' || status == 'attested';

  Map<String, dynamic> toJson() => {
        'checkpoint_key': key,
        'status': status,
        'best_value': bestValue,
        'achieved_on': achievedOn,
        'evidence': [for (final e in evidence) e.toJson()],
        'implied_by_higher_stage': impliedByHigherStage,
        'evidence_gap': evidenceGap,
        'stale_only': staleOnly,
        'historical_best_value': historicalBestValue,
        'regressed': regressed,
        'ignored_sets': [for (final i in ignoredSets) i.toJson()],
      };
}

class StageResult {
  StageResult({required this.key, required this.status, required this.basis, required this.checkpoints, this.datesCurrent, this.datesRequired});
  final String key;
  String status; // verified | attested | partially_verified | unverified | not_started
  String basis; // logged_complete self_attested_complete engaged_incomplete implied_by_higher_stage implied_by_historical_stage owner_override stale_only none
  final List<CheckpointResult> checkpoints;
  int? datesCurrent;
  int? datesRequired;

  Map<String, dynamic> toJson() => {
        'stage_key': key,
        'status': status,
        'basis': basis,
        'dates_current': datesCurrent,
        'dates_required': datesRequired,
        'checkpoints': [for (final c in checkpoints) c.toJson()],
      };
}

class StageSkip {
  StageSkip({required this.from, required this.to, required this.reason, required this.evidenceIds});
  final String from;
  final String to;
  final String reason; // implied_by_higher_stage | implied_by_historical_stage | owner_override
  final List<EvidenceRef> evidenceIds;
  Map<String, dynamic> toJson() => {'from': from, 'to': to, 'reason': reason, 'evidence_ids': [for (final e in evidenceIds) e.toJson()]};
}

class MilestoneState {
  MilestoneState({required this.state, this.firstAchievedOn, this.techniqueConfirmed, this.datesCurrent, this.datesRequired});
  final String state; // current | historical_only | not_reached
  final String? firstAchievedOn;
  final bool? techniqueConfirmed;
  final int? datesCurrent;
  final int? datesRequired;
  Map<String, dynamic> toJson() => {
        'state': state,
        if (firstAchievedOn != null) 'first_achieved_on': firstAchievedOn,
        if (techniqueConfirmed != null) 'technique_confirmed': techniqueConfirmed,
        if (datesCurrent != null) 'dates_current': datesCurrent,
        if (datesRequired != null) 'dates_required': datesRequired,
      };
}

class ReadinessState {
  ReadinessState(this.checkpointKey, this.state);
  final String checkpointKey;
  final String state; // attested | unverified
  Map<String, dynamic> toJson() => {'checkpoint_key': checkpointKey, 'state': state};
}

class Assessment {
  Assessment({
    required this.skillKey,
    required this.kbVersion,
    required this.estimatedStageKey,
    required this.confidence,
    required this.placementBasis,
    required this.stageSkips,
    required this.stages,
    required this.mastered,
    required this.highestVerifiedStageKey,
    required this.highestAttestedStageKey,
    required this.highestHistoricalStageKey,
    required this.highestHistoricalEngagedStageKey,
    required this.historicalExceedsCurrent,
    required this.milestones,
    required this.readiness,
    required this.ignoredEvidence,
  });

  final String skillKey;
  final String kbVersion;
  final String estimatedStageKey;
  final String confidence; // high | medium | low
  final String placementBasis; // current_evidence | stale_reentry | override | none
  final List<StageSkip> stageSkips;
  final List<StageResult> stages;
  final bool mastered;
  final String? highestVerifiedStageKey;
  final String? highestAttestedStageKey;
  final String? highestHistoricalStageKey;
  final String? highestHistoricalEngagedStageKey;
  final bool historicalExceedsCurrent;
  final Map<String, MilestoneState> milestones; // first_achievement | proficiency | mastery
  final List<ReadinessState> readiness;
  final List<IgnoredSet> ignoredEvidence;

  StageResult? stage(String key) {
    for (final s in stages) {
      if (s.key == key) return s;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'skill_key': skillKey,
        'kb_version': kbVersion,
        'estimated_stage_key': estimatedStageKey,
        'confidence': confidence,
        'placement_basis': placementBasis,
        'stage_skips': [for (final s in stageSkips) s.toJson()],
        'stages': [for (final s in stages) s.toJson()],
        'mastered': mastered,
        'highest_verified_stage_key': highestVerifiedStageKey,
        'highest_attested_stage_key': highestAttestedStageKey,
        'highest_historical_stage_key': highestHistoricalStageKey,
        'highest_historical_engaged_stage_key': highestHistoricalEngagedStageKey,
        'historical_exceeds_current': historicalExceedsCurrent,
        'milestones': {for (final e in milestones.entries) e.key: e.value.toJson()},
        'readiness': [for (final r in readiness) r.toJson()],
        'ignored_evidence': [for (final i in ignoredEvidence) i.toJson()],
      };
}
