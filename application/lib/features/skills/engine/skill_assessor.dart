// Skill assessment (RULES 6-10): stage placement, stage skipping, confidence, milestones, mastery.
// A pure function of (knowledge base, skill key, AssessInput). Nothing here is skill-specific:
// every threshold, stage and checkpoint comes from the KB, and skills are processed identically.
import 'assessment_models.dart';
import 'checkpoint_evaluator.dart';
import 'evidence.dart';
import 'kb_loader.dart' show perSetMetrics;
import 'kb_models.dart';

class _Completion {
  _Completion({required this.complete, required this.usedAttested, this.dates, this.required});
  final bool complete;
  final bool usedAttested;
  final int? dates;
  final int? required;
}

Assessment assessSkill(KnowledgeBase kb, String skillKey, AssessInput input) {
  final skill = kb.skills[skillKey];
  if (skill == null) throw ArgumentError('unknown skill: $skillKey');
  return _Assessor(kb, skill, input).run();
}

class _Assessor {
  _Assessor(this.kb, this.skill, this.input);
  final KnowledgeBase kb;
  final SkillDef skill;
  final AssessInput input;

  late final EvalContext ctx;
  final Map<String, CheckpointResult> cur = {};
  final Map<String, CheckpointResult> hist = {};

  List<StageDef> get stages => skill.stages;

  Assessment run() {
    final keys = {...skill.checkpointExerciseKeys, if (skill.maintenance != null) skill.maintenance!.exerciseKey};
    final pool = EvidencePool.build(
      input: input,
      relevantKeys: keys,
      types: {for (final e in kb.exercises.values) e.key: e.type},
    );
    ctx = EvalContext(
      skill: skill,
      kb: kb,
      input: input,
      pool: pool,
      bodyweight: BodyweightLookup(input.bodyweightSeries, input.bodyweightKg, input.asOf),
      attestations: EvalContext.pickAttestations(input),
    );

    for (final s in stages) {
      for (final c in s.checkpoints) {
        final r = evaluateCheckpoint(c, ctx, historical: false);
        final h = evaluateCheckpoint(c, ctx, historical: true);
        if (c.evidence != EvidenceKind.selfReport) {
          r.historicalBestValue = h.bestValue;
          final anyCur = c.exerciseKeys.any((k) => pool.hasCurrent(k, c.withinDays));
          final anyHist = c.exerciseKeys.any(pool.hasHistorical);
          r.staleOnly = !anyCur && anyHist;
        }
        r.regressed = h.status == 'met' && !r.satisfied;
        cur[c.key] = r;
        hist[c.key] = h;
      }
    }

    // ---- completion, engagement -------------------------------------------------------------
    final complete = {for (final s in stages) s.key: _complete(s, historical: false, allowAttested: true)};
    final histComplete = {for (final s in stages) s.key: _complete(s, historical: true, allowAttested: false)};
    final engaged = {for (final s in stages) s.key: _engaged(s, historical: false)};
    final histEngaged = {for (final s in stages) s.key: _engaged(s, historical: true)};

    int topIdx(Map<String, bool> m) {
      var t = -1;
      for (var i = 0; i < stages.length; i++) {
        if (m[stages[i].key] == true) t = i;
      }
      return t;
    }

    final top = topIdx(engaged);
    final histTop = topIdx(histEngaged);

    // ---- owner override ---------------------------------------------------------------------
    OverrideEntry? ov;
    for (final o in input.overrides) {
      if (o.on.compareTo(input.asOf) > 0 || skill.stage(o.stageKey) == null) continue;
      if (ov == null || o.on.compareTo(ov.on) >= 0) ov = o;
    }
    var floor = -1;
    if (ov != null) {
      final i = stages.indexWhere((s) => s.key == ov!.stageKey);
      floor = ov.kind == 'skip' ? (i + 1 < stages.length ? i + 1 : i) : i;
    }

    // ---- placement --------------------------------------------------------------------------
    var idx = 0;
    var basis = 'none';
    if (top >= 0) {
      idx = complete[stages[top].key]!.complete ? (top + 1 < stages.length ? top + 1 : top) : top;
      basis = 'current_evidence';
      for (var i = 0; i < idx; i++) {
        final s = stages[i];
        if (!s.skippableByHigherEvidence && !complete[s.key]!.complete && engaged[s.key] != true) {
          idx = i; // a stage that must not be skipped caps the estimate
          break;
        }
      }
    } else if (ov == null && histTop >= 0) {
      final o = skill.policy.staleReentryStageOffset;
      idx = (histTop + o).clamp(0, stages.length - 1);
      basis = 'stale_reentry';
    }
    if (ov != null && floor >= 0 && (top < 0 || floor > idx)) {
      idx = floor;
      basis = 'override';
    }
    final estimated = stages[idx];

    // ---- stage results ----------------------------------------------------------------------
    final implReason = basis == 'current_evidence'
        ? 'implied_by_higher_stage'
        : basis == 'stale_reentry'
            ? 'implied_by_historical_stage'
            : basis == 'override'
                ? 'owner_override'
                : null;
    final results = <StageResult>[];
    final implied = <String>[];
    for (var i = 0; i < stages.length; i++) {
      final s = stages[i];
      final comp = complete[s.key]!;
      final cps = [for (final c in s.checkpoints) cur[c.key]!];
      final adv = {...s.advance.all, for (final g in s.advance.anyOf) ...g};
      final anySat = adv.any((k) => cur[k]?.satisfied == true);
      String status;
      String sb;
      if (comp.complete) {
        status = comp.usedAttested ? 'attested' : 'verified';
        sb = comp.usedAttested ? 'self_attested_complete' : 'logged_complete';
      } else if (engaged[s.key] == true || anySat) {
        status = 'partially_verified';
        sb = 'engaged_incomplete';
      } else if ((i < idx || (basis == 'stale_reentry' && i == idx)) && implReason != null) {
        status = 'unverified';
        sb = implReason;
        implied.add(s.key);
        if (implReason != 'owner_override') {
          for (final c in s.checkpoints) {
            if (c.inferenceEligible && !cur[c.key]!.satisfied) cur[c.key]!.impliedByHigherStage = true;
          }
        }
      } else if (histEngaged[s.key] == true) {
        status = 'unverified';
        sb = 'stale_only';
      } else {
        status = 'not_started';
        sb = 'none';
      }
      results.add(StageResult(
        key: s.key,
        status: status,
        basis: sb,
        checkpoints: cps,
        datesCurrent: s.advance.minSessions == null ? null : comp.dates,
        datesRequired: s.advance.minSessions,
      ));
    }

    // ---- stage skips ------------------------------------------------------------------------
    final skips = <StageSkip>[];
    if (implied.isNotEmpty) {
      final evidence = <EvidenceRef>[];
      void add(StageDef d, Map<String, CheckpointResult> src) {
        for (final c in d.checkpoints.where((c) => c.placement)) {
          for (final e in src[c.key]!.evidence) {
            if (!evidence.contains(e)) evidence.add(e);
          }
        }
      }

      if (basis == 'current_evidence') add(stages[top], cur);
      if (basis == 'stale_reentry') add(stages[histTop], hist);
      skips.add(StageSkip(from: implied.first, to: estimated.key, reason: implReason!, evidenceIds: evidence));
    }

    // ---- confidence -------------------------------------------------------------------------
    var confidence = 'low';
    if (top >= 0) {
      final d = stages[top];
      final placeAdv = [for (final c in d.checkpoints) if (c.placement && c.scope == 'advance') c];
      final gap = placeAdv.any((c) => cur[c.key]!.evidenceGap != null);
      if (!gap) {
        final dates = <String>{};
        for (final c in placeAdv) {
          for (final k in c.exerciseKeys) {
            for (final s in ctx.pool.sets(k, withinDays: c.withinDays, historical: false)) {
              dates.add(s.date);
            }
          }
        }
        final met = placeAdv.any((c) => cur[c.key]!.status == 'met');
        confidence = met && dates.length >= skill.policy.confidenceHighMinSessions ? 'high' : 'medium';
      }
    }

    // ---- highest stages ---------------------------------------------------------------------
    String? highest(bool Function(StageResult) test) {
      String? k;
      for (final r in results) {
        if (test(r)) k = r.key;
      }
      return k;
    }

    String? histAchieved;
    for (final s in stages) {
      if (histComplete[s.key]!.complete) histAchieved = s.key;
    }
    final achievedOrder = histAchieved == null ? 0 : stages.indexWhere((s) => s.key == histAchieved) + 1;
    final exceeds = histAchieved != null && achievedOrder - (top + 1) >= skill.policy.historicalExceedsCurrentMinStageGap;

    // ---- milestones -------------------------------------------------------------------------
    final milestones = <String, MilestoneState>{
      'first_achievement': _milestone(skill.firstAchievement, technique: true),
      'proficiency': _milestone(skill.proficiency),
      'mastery': _mastery(),
    };

    final readiness = [
      for (final r in skill.readiness)
        ReadinessState(r.checkpointKey, ctx.attestations.containsKey(r.checkpointKey) ? 'attested' : 'unverified'),
    ];

    return Assessment(
      skillKey: skill.key,
      kbVersion: skill.kbVersion,
      estimatedStageKey: estimated.key,
      confidence: confidence,
      placementBasis: basis == 'current_evidence' ? 'current_evidence' : basis,
      stageSkips: skips,
      stages: results,
      mastered: milestones['mastery']!.state == 'current',
      highestVerifiedStageKey: highest((r) => r.status == 'verified'),
      highestAttestedStageKey: highest((r) => r.status == 'attested'),
      highestHistoricalStageKey: histAchieved,
      highestHistoricalEngagedStageKey: histTop >= 0 ? stages[histTop].key : null,
      historicalExceedsCurrent: exceeds,
      milestones: milestones,
      readiness: readiness,
      ignoredEvidence: ctx.pool.ignored,
    );
  }

  // ------------------------------------------------------------------------------------------

  bool _engaged(StageDef s, {required bool historical}) {
    for (final c in s.checkpoints) {
      if (!c.placement || c.exerciseKey == null || c.evidence == EvidenceKind.selfReport) continue;
      for (final k in c.exerciseKeys) {
        if (historical ? ctx.pool.hasHistorical(k) : ctx.pool.hasCurrent(k, c.withinDays)) return true;
      }
    }
    return false;
  }

  bool _sat(String key, bool historical, bool allowAttested) {
    final r = (historical ? hist : cur)[key];
    if (r == null) return false;
    return r.status == 'met' || (allowAttested && r.status == 'attested');
  }

  int _countDates(List<String> group, StageDef s, bool historical) {
    final out = <String>{};
    for (final k in group) {
      final c = s.checkpoint(k);
      if (c == null || c.evidence == EvidenceKind.selfReport || c.metric == null || !perSetMetrics.contains(c.metric)) continue;
      out.addAll(valueDates(c, ctx, historical: historical));
    }
    return out.length;
  }

  _Completion _complete(StageDef s, {required bool historical, required bool allowAttested}) {
    final a = s.advance;
    final groups = a.anyOf.isEmpty ? [a.all] : [for (final g in a.anyOf) [...a.all, ...g]];
    final min = a.minSessions;
    _Completion? firstSat;
    _Completion? mostDates;
    for (final g in groups) {
      if (g.isEmpty) continue;
      final satisfied = g.every((k) => _sat(k, historical, allowAttested));
      final dates = min == null ? null : _countDates(g, s, historical);
      final ok = satisfied && (min == null || dates! >= min);
      bool usedAtt() => g.any((k) => (historical ? hist : cur)[k]?.status == 'attested');
      final c = _Completion(complete: ok, usedAttested: ok && usedAtt(), dates: dates, required: min);
      if (ok) return c;
      if (satisfied && firstSat == null) firstSat = c;
      if (mostDates == null || (dates ?? 0) > (mostDates.dates ?? 0)) mostDates = c;
    }
    return firstSat ?? mostDates ?? _Completion(complete: false, usedAttested: false, dates: min == null ? null : 0, required: min);
  }

  MilestoneState _milestone(MilestoneDef def, {bool technique = false}) {
    if (def.checkpoints.isEmpty) return MilestoneState(state: 'not_reached');
    final curOk = def.checkpoints.every((k) => cur[k]?.status == 'met');
    final histOk = def.checkpoints.every((k) => hist[k]?.status == 'met');
    final tech = technique ? _technique() : null;
    if (!curOk && !histOk) return MilestoneState(state: 'not_reached', techniqueConfirmed: tech);
    String? first;
    for (final k in def.checkpoints) {
      final a = hist[k]!.achievedOn;
      if (a != null && (first == null || a.compareTo(first) > 0)) first = a;
    }
    return MilestoneState(state: curOk ? 'current' : 'historical_only', firstAchievedOn: first, techniqueConfirmed: tech);
  }

  bool? _technique() {
    final tech = [
      for (final k in skill.mastery.checkpoints)
        if (skill.checkpoint(k)?.role == 'technique') k,
    ];
    if (tech.isEmpty) return null;
    return tech.every((k) => ctx.attestations.containsKey(k));
  }

  /// Sessions (id -> date) in which one session holds the complete prescription of [cp] on [key].
  Map<String, String> _prescriptionSessions(CheckpointDef cp, String key, bool historical) {
    final lower = kb.metricSpecs[cp.metric!]?.lowerIsBetter ?? false;
    final out = <String, String>{};
    final bySession = <String, List<double>>{};
    final dateOf = <String, String>{};
    for (final s in ctx.pool.sets(key, withinDays: cp.withinDays, historical: historical)) {
      final v = _valueOf(cp, s);
      if (v == null) continue;
      bySession.putIfAbsent(s.sessionId, () => []).add(v);
      dateOf[s.sessionId] = s.date;
    }
    for (final e in bySession.entries) {
      final vals = e.value..sort((a, b) => lower ? a.compareTo(b) : b.compareTo(a));
      bool ok;
      if (cp.metric == MetricType.totalRepsInSession) {
        ok = satisfies(cp.op!, vals.fold<double>(0, (a, b) => a + b), cp.value!);
      } else if (perSetMetrics.contains(cp.metric)) {
        ok = vals.length >= cp.setsRequired && satisfies(cp.op!, vals[cp.setsRequired - 1], cp.value!);
      } else {
        ok = false;
      }
      if (ok) out[e.key] = dateOf[e.key]!;
    }
    return out;
  }

  double? _valueOf(CheckpointDef cp, QSet s) {
    final ev = evaluateSingleSet(cp, s, ctx);
    return ev;
  }

  MilestoneState _mastery() {
    final m = skill.mastery;
    final cps = [for (final k in m.checkpoints) if (skill.checkpoint(k) != null) skill.checkpoint(k)!];
    final logged = [for (final c in cps) if (c.evidence != EvidenceKind.selfReport && c.metric != null && c.exerciseKey != null) c];

    int dates(bool historical) {
      if (logged.isEmpty) return m.minSessions; // nothing logged to repeat (attested-only mastery)
      Set<String> forSide(String? side) {
        Set<String>? sessions;
        final dateOfSession = <String, String>{};
        for (final c in logged) {
          final key = c.isUnilateral ? (side == 'right' ? c.rightKey! : c.leftKey!) : c.exerciseKey!;
          final ok = _prescriptionSessions(c, key, historical);
          dateOfSession.addAll(ok);
          sessions = sessions == null ? ok.keys.toSet() : sessions.intersection(ok.keys.toSet());
        }
        return {for (final id in sessions ?? <String>{}) dateOfSession[id]!};
      }

      if (logged.any((c) => c.isUnilateral)) {
        final l = forSide('left').length, r = forSide('right').length;
        return l < r ? l : r;
      }
      return forSide(null).length;
    }

    final dCur = dates(false);
    final dHist = dates(true);
    final curSat = cps.isNotEmpty && cps.every((c) => cur[c.key]?.satisfied == true);
    final histSat = cps.isNotEmpty && cps.every((c) => hist[c.key]?.satisfied == true);
    final tech = _technique();
    String state;
    if (curSat && dCur >= m.minSessions) {
      state = 'current';
    } else if (histSat && dHist >= m.minSessions) {
      state = 'historical_only';
    } else {
      state = 'not_reached';
    }
    return MilestoneState(state: state, techniqueConfirmed: tech, datesCurrent: dCur, datesRequired: m.minSessions);
  }
}
