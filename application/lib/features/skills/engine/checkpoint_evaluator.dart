// Checkpoint evaluation (RULES 4 and 5): nine metrics, window vs session scope, unilateral sides,
// attestations. Pure functions over an EvalContext; no state, no I/O.
import 'assessment_models.dart';
import 'evidence.dart';
import 'kb_loader.dart' show perSetMetrics;
import 'kb_models.dart';

const _eps = 1e-9;

bool satisfies(String op, double actual, double target) {
  switch (op) {
    case '>=':
      return actual >= target - _eps;
    case '>':
      return actual > target + _eps;
    case '<=':
      return actual <= target + _eps;
    case '<':
      return actual < target - _eps;
  }
  return false;
}

class EvalContext {
  EvalContext({required this.skill, required this.kb, required this.input, required this.pool, required this.bodyweight, required this.attestations});
  final SkillDef skill;
  final KnowledgeBase kb;
  final AssessInput input;
  final EvidencePool pool;
  final BodyweightLookup bodyweight;

  /// Latest attestation per checkpoint with confirmed_on <= as_of (RULES 8). Later date wins.
  final Map<String, Attestation> attestations;

  static Map<String, Attestation> pickAttestations(AssessInput input) {
    final m = <String, Attestation>{};
    for (final a in input.attestations) {
      if (a.confirmedOn.compareTo(input.asOf) > 0) continue;
      final cur = m[a.checkpointKey];
      if (cur == null || a.confirmedOn.compareTo(cur.confirmedOn) >= 0) m[a.checkpointKey] = a;
    }
    return m;
  }
}

class _Valued {
  _Valued(this.set, this.value);
  final QSet set;
  final double value;
}

/// Result for one exercise key (a side row, the parent, or the only key).
class KeyEval {
  KeyEval({required this.status, this.best, this.achievedOn, this.evidence = const [], this.ignored = const [], this.hasSets = false});
  final String status; // met | not_met | unverified
  final double? best;
  final String? achievedOn;
  final List<QSet> evidence;
  final List<IgnoredSet> ignored;
  final bool hasSets;
  bool get evidenced => best != null;
}

/// Value of one qualifying set under a metric, or the reason the set is unusable for this checkpoint.
({double? value, String? reason}) _setValue(CheckpointDef cp, QSet s, EvalContext ctx) {
  final m = cp.metric!;
  double? v;
  String? reason;
  switch (m) {
    case MetricType.bestReps:
      v = s.reps?.toDouble();
      break;
    case MetricType.bestHoldS:
      v = s.durationS?.toDouble();
      break;
    case MetricType.bestAddedKg:
      if (s.weightKg == null || s.weightKg! <= 0) {
        reason = 'NO_ADDED_LOAD';
      } else {
        v = s.weightKg;
      }
      break;
    case MetricType.bestAssistanceKg:
      if (s.weightKg == null) {
        reason = 'NO_ASSISTANCE_RECORDED';
      } else if (s.weightKg! < 0) {
        reason = 'INVALID_VALUE';
      } else {
        v = s.weightKg;
      }
      break;
    case MetricType.relativeAddedLoad:
      if (s.weightKg == null || s.weightKg! <= 0) {
        reason = 'NO_ADDED_LOAD';
      } else {
        final bw = ctx.bodyweight.on(s.date);
        if (bw == null) {
          reason = 'NO_BODYWEIGHT';
        } else {
          v = s.weightKg! / bw;
        }
      }
      break;
    case MetricType.e1rm:
      v = epleyE1rm(s.weightKg, s.reps);
      if (v == null) reason = (s.reps != null && s.reps! > 12) ? 'NO_ESTIMATE' : 'INVALID_VALUE';
      break;
    default:
      v = (s.reps ?? s.durationS)?.toDouble();
  }
  if (reason != null) return (value: null, reason: reason);
  if (cp.minReps != null && (s.reps ?? 0) < cp.minReps!) return (value: null, reason: 'QUALIFIER_NOT_MET');
  if (cp.minHoldS != null && (s.durationS ?? 0) < cp.minHoldS!) return (value: null, reason: 'QUALIFIER_NOT_MET');
  return (value: v, reason: null);
}

KeyEval evaluateKey(CheckpointDef cp, String key, EvalContext ctx, {required bool historical}) {
  final m = cp.metric!;
  final lower = ctx.kb.metricSpecs[m]?.lowerIsBetter ?? (m == MetricType.bestAssistanceKg);
  final raw = ctx.pool.sets(key, withinDays: cp.withinDays, historical: historical);
  final ignored = <IgnoredSet>[];
  final valued = <_Valued>[];
  for (final s in raw) {
    final r = _setValue(cp, s, ctx);
    if (r.reason != null) {
      ignored.add(IgnoredSet(s.setId, r.reason!));
    } else {
      valued.add(_Valued(s, r.value!));
    }
  }
  if (valued.isEmpty) return KeyEval(status: 'unverified', ignored: ignored, hasSets: raw.isNotEmpty);
  final target = cp.value!;
  bool ok(double v) => satisfies(cp.op!, v, target);

  int byBest(_Valued a, _Valued b) {
    final c = lower ? a.value.compareTo(b.value) : b.value.compareTo(a.value);
    return c != 0 ? c : compareSetOrder(a.set, b.set);
  }

  switch (m) {
    case MetricType.sessionsCount:
    case MetricType.weeklyFrequency:
      final bestPerDate = <String, _Valued>{};
      for (final v in valued) {
        final cur = bestPerDate[v.set.date];
        if (cur == null || byBest(v, cur) < 0) bestPerDate[v.set.date] = v;
      }
      final dates = bestPerDate.keys.toList()..sort();
      final evidence = [for (final d in dates) bestPerDate[d]!.set];
      if (m == MetricType.sessionsCount) {
        final count = dates.length.toDouble();
        final met = ok(count);
        String? at;
        if (met) {
          final need = cp.op == '>' ? target.floor() + 1 : target.ceil();
          final idx = (need < 1 ? 1 : need) - 1;
          at = dates[idx < dates.length ? idx : dates.length - 1];
        }
        return KeyEval(status: met ? 'met' : 'not_met', best: count, achievedOn: at, evidence: evidence, ignored: ignored, hasSets: true);
      }
      final rate = dates.length * 7.0 / cp.withinDays!;
      final met = ok(rate);
      return KeyEval(status: met ? 'met' : 'not_met', best: rate, achievedOn: met ? dates.last : null, evidence: evidence, ignored: ignored, hasSets: true);

    case MetricType.totalRepsInSession:
      final bySession = <String, List<_Valued>>{};
      for (final v in valued) {
        bySession.putIfAbsent(v.set.sessionId, () => []).add(v);
      }
      double total(List<_Valued> l) => l.fold<double>(0, (a, b) => a + b.value);
      final sessions = bySession.values.toList()
        ..sort((a, b) {
          final c = total(b).compareTo(total(a));
          if (c != 0) return c;
          final d = a.first.set.date.compareTo(b.first.set.date);
          return d != 0 ? d : a.first.set.sessionId.compareTo(b.first.set.sessionId);
        });
      final best = sessions.first;
      final ordered = [...best]..sort(byBest);
      final met = ok(total(best));
      String? at;
      if (met) {
        final hit = [for (final s in sessions) if (ok(total(s))) s]
          ..sort((a, b) {
            final d = a.first.set.date.compareTo(b.first.set.date);
            return d != 0 ? d : a.first.set.sessionId.compareTo(b.first.set.sessionId);
          });
        at = hit.first.first.set.date;
      }
      return KeyEval(status: met ? 'met' : 'not_met', best: total(best), achievedOn: at, evidence: [for (final v in ordered) v.set], ignored: ignored, hasSets: true);

    default:
      break;
  }

  // per-set metrics
  assert(perSetMetrics.contains(m));
  final n = cp.setsRequired;
  final sorted = [...valued]..sort(byBest);
  final overallBest = sorted.first.value;
  if (cp.setsScope == 'session') {
    final bySession = <String, List<_Valued>>{};
    for (final v in valued) {
      bySession.putIfAbsent(v.set.sessionId, () => []).add(v);
    }
    final groups = [for (final g in bySession.values) ([...g]..sort(byBest))];
    int cap(List<_Valued> g) => g.length < n ? g.length : n;
    int rank(List<_Valued> a, List<_Valued> b) {
      final c = cap(b).compareTo(cap(a));
      if (c != 0) return c;
      final va = a[cap(a) - 1].value, vb = b[cap(b) - 1].value;
      final d = lower ? va.compareTo(vb) : vb.compareTo(va);
      if (d != 0) return d;
      final e = a.first.set.date.compareTo(b.first.set.date);
      return e != 0 ? e : a.first.set.sessionId.compareTo(b.first.set.sessionId);
    }

    groups.sort(rank);
    final top = groups.first;
    bool groupOk(List<_Valued> g) => g.length >= n && ok(g[n - 1].value);
    final met = groupOk(top);
    String? at;
    if (met) {
      final hit = [for (final g in groups) if (groupOk(g)) g]
        ..sort((a, b) {
          final d = a.first.set.date.compareTo(b.first.set.date);
          return d != 0 ? d : a.first.set.sessionId.compareTo(b.first.set.sessionId);
        });
      at = hit.first.first.set.date;
    }
    return KeyEval(
        status: met ? 'met' : 'not_met',
        best: overallBest,
        achievedOn: at,
        evidence: [for (final v in top.take(n)) v.set],
        ignored: ignored,
        hasSets: true);
  }
  final met = sorted.length >= n && ok(sorted[n - 1].value);
  String? at;
  if (met) {
    final hit = [for (final v in valued) if (ok(v.value)) v]..sort((a, b) => compareSetOrder(a.set, b.set));
    at = hit[n - 1].set.date;
  }
  return KeyEval(
      status: met ? 'met' : 'not_met', best: overallBest, achievedOn: at, evidence: [for (final v in sorted.take(n)) v.set], ignored: ignored, hasSets: true);
}

/// Combines left and right side evaluations (RULES 4.6). The weaker side governs.
CheckpointResult _combineSides(CheckpointDef cp, KeyEval l, KeyEval r, KeyEval parent, EvalContext ctx) {
  final lower = ctx.kb.metricSpecs[cp.metric!]?.lowerIsBetter ?? false;
  double? weaker(double? a, double? b) {
    if (a == null) return b;
    if (b == null) return a;
    return lower ? (a > b ? a : b) : (a < b ? a : b);
  }

  final ev = [...l.evidence, ...r.evidence];
  final ign = [...l.ignored, ...r.ignored];
  CheckpointResult out(String status, {double? best, String? at, List<QSet>? evidence, String? gap}) => CheckpointResult(
      key: cp.key,
      status: status,
      bestValue: best,
      achievedOn: at,
      evidence: [for (final e in (evidence ?? ev)) e.ref],
      evidenceGap: gap,
      ignoredSets: ign);

  if (l.status == 'met' && r.status == 'met') {
    final at = l.achievedOn!.compareTo(r.achievedOn!) >= 0 ? l.achievedOn : r.achievedOn;
    return out('met', best: weaker(l.best, r.best), at: at);
  }
  if (l.status == 'not_met' || r.status == 'not_met') return out('not_met', best: weaker(l.best, r.best));
  if (l.evidenced || r.evidenced) {
    final one = l.evidenced ? l : r;
    return out('unverified', best: one.best, evidence: one.evidence, gap: 'side_missing');
  }
  // no side evidence: unsided parent sets may only show a shortfall, never satisfy the checkpoint
  if (parent.status == 'not_met') return out('not_met', best: parent.best, evidence: parent.evidence);
  if (parent.hasSets && parent.evidenced) return out('unverified', gap: 'side_unknown');
  return out('unverified');
}

CheckpointResult evaluateCheckpoint(CheckpointDef cp, EvalContext ctx, {required bool historical}) {
  final att = ctx.attestations[cp.key];
  CheckpointResult attested() => CheckpointResult(key: cp.key, status: 'attested', achievedOn: att!.confirmedOn);
  if (cp.evidence == EvidenceKind.selfReport) {
    return att != null ? attested() : CheckpointResult(key: cp.key, status: 'unverified');
  }
  CheckpointResult logged;
  if (cp.isUnilateral) {
    final l = evaluateKey(cp, cp.leftKey!, ctx, historical: historical);
    final r = evaluateKey(cp, cp.rightKey!, ctx, historical: historical);
    final p = evaluateKey(cp, cp.exerciseKey!, ctx, historical: historical);
    logged = _combineSides(cp, l, r, p, ctx);
  } else {
    final e = evaluateKey(cp, cp.exerciseKey!, ctx, historical: historical);
    logged = CheckpointResult(
        key: cp.key,
        status: e.status,
        bestValue: e.best,
        achievedOn: e.achievedOn,
        evidence: [for (final s in e.evidence) s.ref],
        ignoredSets: e.ignored);
  }
  if (cp.evidence == EvidenceKind.either && logged.status != 'met' && att != null) {
    return CheckpointResult(
        key: cp.key,
        status: 'attested',
        achievedOn: att.confirmedOn,
        bestValue: logged.bestValue,
        evidence: logged.evidence,
        ignoredSets: logged.ignoredSets);
  }
  return logged;
}

/// Distinct local dates on which at least one qualifying set meets the checkpoint's target VALUE
/// (stage repeatability, A2 2.3). Unilateral checkpoints count per side and the lower side governs;
/// unsided sets never count. Sets-per-day and sets_required do not apply to this count.
Set<String> valueDates(CheckpointDef cp, EvalContext ctx, {required bool historical}) {
  Set<String> forKey(String key) {
    final out = <String>{};
    for (final s in ctx.pool.sets(key, withinDays: cp.withinDays, historical: historical)) {
      final r = _setValue(cp, s, ctx);
      if (r.reason == null && satisfies(cp.op!, r.value!, cp.value!)) out.add(s.date);
    }
    return out;
  }

  if (cp.isUnilateral) {
    final l = forKey(cp.leftKey!), r = forKey(cp.rightKey!);
    return l.length <= r.length ? l : r;
  }
  return forKey(cp.exerciseKey!);
}

/// Per-set value of one qualifying set for a checkpoint, or null when the set cannot be used by it.
double? evaluateSingleSet(CheckpointDef cp, QSet s, EvalContext ctx) {
  final r = _setValue(cp, s, ctx);
  return r.reason == null ? r.value : null;
}
