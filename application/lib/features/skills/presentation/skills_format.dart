import '../engine/skills_engine.dart';

/// `hanging_leg_raise` -> `Hanging leg raise`.
String humanize(String key) {
  final t = key.replaceAll('_', ' ').trim();
  return t.isEmpty ? key : '${t[0].toUpperCase()}${t.substring(1)}';
}

String exerciseName(KnowledgeBase kb, String key) => kb.exercise(key)?.name ?? humanize(key);

String stageName(SkillDef skill, String? key) {
  if (key == null) return '';
  return skill.stage(key)?.name ?? humanize(key);
}

/// Number (1-based) of a stage within its skill, or null.
int? stageNumber(SkillDef skill, String? key) {
  final i = skill.stages.indexWhere((s) => s.key == key);
  return i < 0 ? null : i + 1;
}

/// How a stage was established. Verified (from logged sets), self-confirmed (owner attestation) and implied (by a
/// higher stage or an override) are always shown as different things; they are never merged into one badge.
enum StageTone { verified, selfConfirmed, implied, inProgress, none }

StageTone toneOf(StageResult r) {
  if (r.basis == 'implied_by_higher_stage' || r.basis == 'implied_by_historical_stage' || r.basis == 'owner_override') {
    return StageTone.implied;
  }
  switch (r.status) {
    case 'verified':
      return StageTone.verified;
    case 'attested':
      return StageTone.selfConfirmed;
    case 'partially_verified':
      return StageTone.inProgress;
    default:
      return StageTone.none;
  }
}

String toneLabel(StageTone t) {
  switch (t) {
    case StageTone.verified:
      return 'Verified';
    case StageTone.selfConfirmed:
      return 'Self-confirmed';
    case StageTone.implied:
      return 'Implied';
    case StageTone.inProgress:
      return 'In progress';
    case StageTone.none:
      return 'Not established';
  }
}

String basisLabel(String basis) {
  switch (basis) {
    case 'logged_complete':
      return 'From your logged workouts';
    case 'self_attested_complete':
      return 'Confirmed by you';
    case 'engaged_incomplete':
      return 'Practised, checkpoints not all met';
    case 'implied_by_higher_stage':
      return 'Implied by a higher stage';
    case 'implied_by_historical_stage':
      return 'Implied by an earlier achievement';
    case 'owner_override':
      return 'Set by you';
    case 'stale_only':
      return 'Only old evidence';
    default:
      return 'No evidence yet';
  }
}

String confidenceLabel(String c) => '${humanize(c)} confidence';

String placementLabel(String basis) {
  switch (basis) {
    case 'current_evidence':
      return 'Based on recent workouts';
    case 'stale_reentry':
      return 'Based on older workouts';
    case 'override':
      return 'Set by you';
    default:
      return 'Not assessed yet';
  }
}

/// True when the assessment has any evidence to place the owner; otherwise the UI shows "not assessed".
bool hasPlacement(Assessment a) => a.placementBasis != 'none';

const _ops = {'>=': '≥', '<=': '≤', '>': '>', '<': '<', '==': '='};

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// A short human sentence for what a checkpoint asks. Numbers come from the knowledge base (proposed values).
String checkpointRule(CheckpointDef c) {
  if (c.metric == null || c.value == null) return c.label;
  final op = _ops[c.op] ?? c.op ?? '≥';
  final v = _num(c.value!);
  String core;
  switch (c.metric!) {
    case MetricType.bestReps:
      core = '$op $v reps in a set';
    case MetricType.bestHoldS:
      core = 'hold $op $v s';
    case MetricType.bestAddedKg:
      core = 'added load $op $v kg';
    case MetricType.bestAssistanceKg:
      core = 'assistance $op $v kg';
    case MetricType.totalRepsInSession:
      core = '$op $v reps in a session';
    case MetricType.sessionsCount:
      core = '$op $v sessions';
    case MetricType.weeklyFrequency:
      core = '$op $v times a week';
    case MetricType.relativeAddedLoad:
      core = 'added load $op ${_num(c.value! * 100)}% of bodyweight';
    case MetricType.e1rm:
      core = 'estimated 1RM $op $v kg';
  }
  final extra = <String>[
    if (c.setsRequired > 1) '${c.setsRequired} sets',
    if (c.isUnilateral) 'both sides',
    if (c.withinDays != null) 'within ${c.withinDays} days',
  ];
  return extra.isEmpty ? core : '$core, ${extra.join(', ')}';
}

String evidenceKindLabel(EvidenceKind k) {
  switch (k) {
    case EvidenceKind.logged:
      return 'Logged workouts';
    case EvidenceKind.selfReport:
      return 'Self-confirmed';
    case EvidenceKind.either:
      return 'Logged or self-confirmed';
  }
}

String checkpointStatusLabel(CheckpointResult r) {
  switch (r.status) {
    case 'met':
      return 'Met';
    case 'attested':
      return 'Self-confirmed';
    case 'unverified':
      return 'No evidence yet';
    default:
      return 'Not met yet';
  }
}

String recommendationVerb(String kind) {
  switch (kind) {
    case 'add':
      return 'Suggested addition';
    case 'modify':
      return 'Suggested change';
    case 'replace':
      return 'Suggested swap';
    case 'remove':
      return 'Suggested removal';
    case 'continue':
      return 'Already in your split';
    default:
      return 'Note';
  }
}

String reasonText(String code) => humanize(code.toLowerCase());

String roleLabel(String role) => humanize(role);

String skillStatusLabel(String status) {
  switch (status) {
    case 'active':
      return 'Active';
    case 'paused':
      return 'Paused';
    case 'mastered':
      return 'Mastered';
    case 'stopped':
      return 'Stopped';
    default:
      return humanize(status);
  }
}

/// Checkpoints that must be met to advance a stage (`scope: advance`), the ones the overview counts.
List<CheckpointDef> advanceCheckpoints(StageDef s) => [for (final c in s.checkpoints) if (c.scope == 'advance') c];

/// The stage that owns [checkpointKey], or null (milestone and mastery checkpoints may sit outside the stage list).
StageDef? stageOfCheckpoint(SkillDef skill, String checkpointKey) {
  for (final s in skill.stages) {
    if (s.checkpoints.any((c) => c.key == checkpointKey)) return s;
  }
  return null;
}

StageTone checkpointTone(CheckpointResult? r) {
  if (r == null) return StageTone.none;
  if (r.impliedByHigherStage && r.status == 'met') return StageTone.implied;
  switch (r.status) {
    case 'met':
      return StageTone.verified;
    case 'attested':
      return StageTone.selfConfirmed;
    default:
      return StageTone.none;
  }
}

String exerciseRoleLabel(String role) {
  switch (role) {
    case 'main':
      return 'Required';
    case 'foundation':
      return 'Foundation';
    case 'mobility':
      return 'Mobility';
    default:
      return 'Supporting';
  }
}

// ---- Prescriptions as shown on suggestion cards ----

String _range(List<int> v) => v.length >= 2 && v[0] != v[1] ? '${v[0]}\u2013${v[1]}' : '${v[0]}';

String _setsText(int n) => n == 1 ? '1 set' : '$n sets';

/// The hold or repetition target alone (`10-20 s`, `8-12`), or null when the prescription has neither.
String? prescriptionAmount(Prescription p) {
  final hold = p.holdS;
  if (hold != null && hold.isNotEmpty) return '${_range(hold)} s';
  final reps = p.reps;
  if (reps != null && reps.isNotEmpty) return _range(reps);
  return null;
}

/// `3 sets x 10-20 seconds`, `3 sets x 8-12 reps per side`, or just `3 sets` when no hold or repetitions are given.
String prescriptionSummary(Prescription p) {
  final side = p.perSide ? ' per side' : '';
  final hold = p.holdS;
  if (hold != null && hold.isNotEmpty) return '${_setsText(p.sets)} \u00d7 ${_range(hold)} seconds$side';
  final reps = p.reps;
  if (reps != null && reps.isNotEmpty) return '${_setsText(p.sets)} \u00d7 ${_range(reps)} reps$side';
  return _setsText(p.sets);
}

/// A short label for a stage on the roadmap: the part before " and ", without the skill's own name
/// (`Foot-supported L-sit and support foundation` becomes `Foot-supported`). Falls back to the full name.
String shortStageName(SkillDef skill, StageDef stage) {
  var n = stage.name;
  final cut = n.indexOf(' and ');
  if (cut > 0) n = n.substring(0, cut);
  final stripped = n
      .replaceFirst(RegExp(RegExp.escape(skill.name), caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return stripped.isEmpty ? n : stripped;
}
