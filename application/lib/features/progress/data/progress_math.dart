import 'dart:math' as math;

import '../../training/data/exercise_sets.dart';
import '../../training/data/exercise_type.dart';
import '../../training/data/training_metrics.dart';
import '../../training/data/training_models.dart';

// Everything in this file is plain arithmetic on logged sets and measurements, so it can be tested without a phone.

// ---------------------------------------------------------------------------------------------------------- sets

/// How a logged set is treated by the Exercise strength card.
enum SetClass {
  /// Light set before the first set that reaches 85% of the heaviest weight, or a set logged as a warm-up.
  warmup,

  /// Counts as a working set, but is not one of the two best.
  counted,

  /// One of the two best counted sets: the Working e1RM is their average.
  working,

  /// Left out: more than 12 reps, or an estimated 1RM under 92% of the session best (a fatigue set).
  dropped,
}

class ClassifiedSet {
  const ClassifiedSet(this.set, this.cls, this.e1rm, this.credit);
  final LoggedSet set;
  final SetClass cls;

  /// Epley estimate of this set, kg.
  final double e1rm;

  /// weight x reps x (weight / best e1RM in view)^2, the intensity-weighted points of this set.
  final double credit;
}

/// One exercise in one finished workout, with every completed set classified.
class StrengthSession {
  const StrengthSession({
    required this.sessionId,
    required this.localDate,
    required this.exerciseId,
    required this.sets,
    required this.credit,
    required this.rawKg,
    this.workingE1rm,
    this.bestE1rm,
  });

  final String sessionId;
  final String localDate;
  final String exerciseId;
  final List<ClassifiedSet> sets;

  /// Sum of the credit of every set (warm-ups and fatigue sets included).
  final double credit;

  /// Sum of weight x reps over every set.
  final double rawKg;

  /// Average of the two best counted sets (the one, if only one counts). Null when no set counts.
  final double? workingE1rm;

  /// The single best counted set, for record detection.
  final double? bestE1rm;
}

bool _valid(LoggedSet s) => s.completed && (s.weightKg ?? 0) > 0 && (s.reps ?? 0) > 0;

/// Classifies [sets] of one session. [viewBest] is the best e1RM in the period on screen, used for the credit.
List<ClassifiedSet> classifySets(List<LoggedSet> sets, double viewBest) {
  final all = [for (final s in sets) if (_valid(s)) s]..sort((a, b) => a.setNumber.compareTo(b.setNumber));
  if (all.isEmpty) return const [];
  final heaviest = all.map((s) => s.weightKg!).reduce(math.max);
  final firstHeavy = all.indexWhere((s) => s.weightKg! >= 0.85 * heaviest);
  final warm = <bool>[
    for (var i = 0; i < all.length; i++) all[i].setType == 'warmup' || i < firstHeavy,
  ];
  double est(LoggedSet s) => e1rm(s.weightKg!, s.reps!);
  final eligible = [
    for (var i = 0; i < all.length; i++)
      if (!warm[i] && all[i].reps! <= 12) i,
  ];
  final best = eligible.isEmpty ? 0.0 : eligible.map((i) => est(all[i])).reduce(math.max);
  final counted = [for (final i in eligible) if (est(all[i]) >= 0.92 * best) i]
    ..sort((a, b) => est(all[b]).compareTo(est(all[a])));
  final top = counted.take(2).toSet();
  return [
    for (var i = 0; i < all.length; i++)
      ClassifiedSet(
        all[i],
        warm[i]
            ? SetClass.warmup
            : top.contains(i)
            ? SetClass.working
            : counted.contains(i)
            ? SetClass.counted
            : SetClass.dropped,
        est(all[i]),
        viewBest <= 0 ? 0 : all[i].weightKg! * all[i].reps! * math.pow(all[i].weightKg! / viewBest, 2).toDouble(),
      ),
  ];
}

/// Every workout of one exercise as a [StrengthSession], oldest first. [logs] must hold ALL completed sets
/// (warm-ups included) of that exercise; [from] / [to] (`YYYY-MM-DD`) limit the view.
List<StrengthSession> strengthSessions(Iterable<ExerciseLog> logs, {String? from, String? to}) {
  final inView = [
    for (final l in logs)
      // The 1RM estimate only means something where a real load is lifted. Bodyweight, assisted and timed exercises are
      // measured by reps or time (see repSessions), and are never dragged into the strength figures as 0 kg.
      if (l.type.hasE1rm &&
          (from == null || l.localDate.compareTo(from) >= 0) &&
          (to == null || l.localDate.compareTo(to) <= 0))
        l,
  ]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  var viewBest = 0.0;
  for (final l in inView) {
    for (final s in l.sets.where(_valid)) {
      viewBest = math.max(viewBest, e1rm(s.weightKg!, s.reps!));
    }
  }
  final out = <StrengthSession>[];
  for (final l in inView) {
    final sets = classifySets(l.sets, viewBest);
    if (sets.isEmpty) continue;
    final working = sets.where((c) => c.cls == SetClass.working).map((c) => c.e1rm).toList();
    final counted = sets.where((c) => c.cls == SetClass.working || c.cls == SetClass.counted).map((c) => c.e1rm);
    out.add(
      StrengthSession(
        sessionId: l.sessionId,
        localDate: l.localDate,
        exerciseId: l.exerciseId,
        sets: sets,
        credit: sets.fold(0.0, (a, c) => a + c.credit),
        rawKg: sets.fold(0.0, (a, c) => a + c.set.weightKg! * c.set.reps!),
        workingE1rm: working.isEmpty ? null : working.reduce((a, b) => a + b) / working.length,
        bestE1rm: counted.isEmpty ? null : counted.reduce(math.max),
      ),
    );
  }
  return out;
}

// ---------------------------------------------------------------------------------------------- reps and time

/// One exercise in one finished workout measured by reps, assistance or time: the figures for bodyweight, weighted
/// bodyweight, assisted and timed exercises, which have no e1RM from 0 kg. Units are never mixed: reps stay reps, time
/// stays seconds, assistance and added weight stay kg and are kept apart.
class RepSession {
  const RepSession({
    required this.sessionId,
    required this.localDate,
    required this.exerciseId,
    required this.type,
    required this.sets,
    required this.totalReps,
    required this.bestReps,
    this.bestDurationSeconds,
    this.totalDurationSeconds = 0,
    this.leastAssistKg,
    this.mostAddedKg,
  });

  final String sessionId;
  final String localDate;
  final String exerciseId;
  final ExerciseType type;

  /// Completed sets that carry the measure.
  final int sets;
  final int totalReps;

  /// The most reps in one set.
  final int bestReps;
  final int? bestDurationSeconds;
  final int totalDurationSeconds;

  /// Assisted: the smallest assistance used in the workout (null when none was recorded).
  final double? leastAssistKg;

  /// Weighted bodyweight: the most weight added (null when none was).
  final double? mostAddedKg;

  /// The one number the trend follows: best reps in a set, or the longest time for a timed exercise.
  double get headline => type == ExerciseType.duration ? (bestDurationSeconds ?? 0).toDouble() : bestReps.toDouble();
}

/// The workouts of one exercise that is measured by reps or time, oldest first, limited by [from] / [to] (`YYYY-MM-DD`).
/// Weighted exercises have no entry here (they are in [strengthSessions]); a weighted bodyweight exercise has both.
List<RepSession> repSessions(Iterable<ExerciseLog> logs, {String? from, String? to}) {
  final out = <RepSession>[];
  final inView = [
    for (final l in logs)
      if (l.type != ExerciseType.weighted &&
          (from == null || l.localDate.compareTo(from) >= 0) &&
          (to == null || l.localDate.compareTo(to) <= 0))
        l,
  ]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  for (final l in inView) {
    final counted = [for (final s in l.sets) if (s.isWorking && setCounts(s, l.type)) s];
    if (counted.isEmpty) continue;
    final reps = [for (final s in counted) s.reps ?? 0];
    final times = [for (final s in counted) s.durationSeconds ?? 0];
    final assists = [for (final s in counted) if (s.weightKg != null) s.weightKg!];
    final added = [for (final s in counted) if ((s.weightKg ?? 0) > 0) s.weightKg!];
    out.add(
      RepSession(
        sessionId: l.sessionId,
        localDate: l.localDate,
        exerciseId: l.exerciseId,
        type: l.type,
        sets: counted.length,
        totalReps: reps.fold(0, (a, b) => a + b),
        bestReps: reps.fold(0, math.max),
        bestDurationSeconds: l.type == ExerciseType.duration ? times.fold<int>(0, math.max) : null,
        totalDurationSeconds: times.fold(0, (a, b) => a + b),
        leastAssistKg: l.type == ExerciseType.assisted && assists.isNotEmpty ? assists.reduce(math.min) : null,
        mostAddedKg: l.type == ExerciseType.weightedBodyweight && added.isNotEmpty ? added.reduce(math.max) : null,
      ),
    );
  }
  return out;
}

/// How a reps-, assistance- or time-measured exercise changed between the first and the last sessions in view.
class RepChange {
  const RepChange(this.exerciseId, this.type, this.start, this.end, this.sessions, {required this.byAssistance});
  final String exerciseId;
  final ExerciseType type;
  final double start;
  final double end;
  final int sessions;

  /// The change is measured on assistance (less is better) rather than on reps or time.
  final bool byAssistance;

  /// Percent improvement; positive is better for every type (for assistance it is the reduction).
  double get pct {
    if (start <= 0) return 0;
    return (byAssistance ? start - end : end - start) / start * 100;
  }

  LiftStatus get status => liftStatus(pct);
}

/// Compares the average of the last 2 sessions with the first 2 (the first and the last when there are 2 or 3).
/// Assisted exercises are compared on assistance when every session recorded it (a falling assistance is progress),
/// otherwise on reps. Fewer than 2 sessions: null.
RepChange? repChange(String exerciseId, List<RepSession> sessions) {
  if (sessions.length < 2) return null;
  final type = sessions.first.type;
  final n = sessions.length >= 4 ? 2 : 1;
  final byAssist = type == ExerciseType.assisted && sessions.every((s) => s.leastAssistKg != null && s.leastAssistKg! > 0);
  double value(RepSession s) => byAssist ? s.leastAssistKg! : s.headline;
  double avg(Iterable<RepSession> l) => l.map(value).reduce((a, b) => a + b) / l.length;
  return RepChange(
    exerciseId,
    type,
    avg(sessions.take(n)),
    avg(sessions.skip(sessions.length - n)),
    sessions.length,
    byAssistance: byAssist,
  );
}

// ------------------------------------------------------------------------------------------------- strength change

enum LiftStatus { gaining, holding, slipping }

/// Gaining above +1.0%, Holding from -0.5% to +1.0%, Slipping below -0.5%.
LiftStatus liftStatus(double pct) => pct > 1.0 ? LiftStatus.gaining : (pct < -0.5 ? LiftStatus.slipping : LiftStatus.holding);

class LiftChange {
  const LiftChange(this.exerciseId, this.startKg, this.endKg, this.sessions);
  final String exerciseId;
  final double startKg;
  final double endKg;
  final int sessions;
  double get pct => startKg <= 0 ? 0 : (endKg - startKg) / startKg * 100;
  LiftStatus get status => liftStatus(pct);
}

/// Average Working e1RM of the last 2 sessions against the first 2 in [sessions] (already limited to the window).
/// With only 2 or 3 sessions the first and the last one are compared. Fewer than 2 sessions: null.
LiftChange? liftChange(String exerciseId, List<StrengthSession> sessions) {
  final s = [for (final x in sessions) if (x.workingE1rm != null) x];
  if (s.length < 2) return null;
  final n = s.length >= 4 ? 2 : 1;
  double avg(Iterable<StrengthSession> l) => l.map((x) => x.workingE1rm!).reduce((a, b) => a + b) / l.length;
  return LiftChange(exerciseId, avg(s.take(n)), avg(s.skip(s.length - n)), s.length);
}

double? median(List<double> v) {
  if (v.isEmpty) return null;
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

String datePlusDays(String date, int days) {
  final d = DateTime.parse(date);
  final n = DateTime.utc(d.year, d.month, d.day + days);
  return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

/// The change of each lift in the [days] days ending [end], and the median of them.
({List<LiftChange> lifts, double? median}) strengthChange(
  Map<String, List<ExerciseLog>> logsByExercise,
  Iterable<String> tracked,
  String end, {
  int days = 30,
}) {
  final from = datePlusDays(end, -(days - 1));
  final lifts = <LiftChange>[];
  for (final id in tracked) {
    final all = logsByExercise[id] ?? const <ExerciseLog>[];
    final best = strengthSessions(all, from: from, to: end);
    final c = liftChange(id, best);
    if (c != null) lifts.add(c);
  }
  return (lifts: lifts, median: median([for (final l in lifts) l.pct]));
}

/// Median change of the tracked lifts for the 30-day window ending each of the last [weeks] weeks (oldest first, null
/// where no lift had two sessions).
List<double?> rollingMedian(
  Map<String, List<ExerciseLog>> logsByExercise,
  Iterable<String> tracked,
  String today, {
  int weeks = 12,
}) => [
  for (var k = weeks - 1; k >= 0; k--) strengthChange(logsByExercise, tracked, datePlusDays(today, -7 * k)).median,
];

// -------------------------------------------------------------------------------------------------------- muscles

/// Sets that count toward a muscle group over the last 28 days.
class GroupSets {
  const GroupSets({this.direct = 0, this.indirect = 0, this.weekly = const [0, 0, 0, 0]});

  /// Working sets with this group as a primary muscle.
  final int direct;

  /// Working sets that train it only as a secondary muscle (they count half).
  final int indirect;

  /// Effective sets per week, oldest first.
  final List<double> weekly;

  double get effective => direct + indirect * 0.5;
}

/// What an exercise trains, as body-map group ids.
class GroupRoles {
  const GroupRoles(this.primary, this.secondary);
  final Set<String> primary;
  final Set<String> secondary;
}

/// Effective sets per body-map group over the 28 days ending [today]: primary 1.0, secondary 0.5. A set counts once per
/// group however many of the group's muscles it trains.
Map<String, GroupSets> groupSets(
  Iterable<ExerciseLog> logs,
  Map<String, GroupRoles> rolesByExercise,
  String today,
) {
  final start = datePlusDays(today, -27);
  final direct = <String, int>{};
  final indirect = <String, int>{};
  final weekly = <String, List<double>>{};
  for (final l in logs) {
    if (l.localDate.compareTo(start) < 0 || l.localDate.compareTo(today) > 0) continue;
    final roles = rolesByExercise[l.exerciseId];
    if (roles == null) continue;
    final week = (DateTime.parse(l.localDate).difference(DateTime.parse(start)).inDays ~/ 7).clamp(0, 3);
    final n = l.sets.where((s) => s.isWorking && setCounts(s, l.type)).length;
    if (n == 0) continue;
    for (final g in roles.primary) {
      direct[g] = (direct[g] ?? 0) + n;
      (weekly[g] ??= [0, 0, 0, 0])[week] += n.toDouble();
    }
    for (final g in roles.secondary.difference(roles.primary)) {
      indirect[g] = (indirect[g] ?? 0) + n;
      (weekly[g] ??= [0, 0, 0, 0])[week] += n * 0.5;
    }
  }
  return {
    for (final g in {...direct.keys, ...indirect.keys})
      g: GroupSets(direct: direct[g] ?? 0, indirect: indirect[g] ?? 0, weekly: weekly[g] ?? const [0, 0, 0, 0]),
  };
}

enum MuscleTier { idle, underworked, building, optimal }

MuscleTier tierOf(double effective, double targetMin) {
  if (effective <= 0) return MuscleTier.idle;
  final pct = targetMin <= 0 ? 1.0 : effective / targetMin;
  return pct < 0.5 ? MuscleTier.underworked : (pct < 1 ? MuscleTier.building : MuscleTier.optimal);
}

// ------------------------------------------------------------------------------------------------------ rep zones

/// Zone of a rep count: 0 is 1-5, 1 is 6-8, 2 is 9-12, 3 is 13+.
int repZone(int reps) => reps <= 5 ? 0 : (reps <= 8 ? 1 : (reps <= 12 ? 2 : 3));

/// Share (0-1) of working sets in each rep zone, per Monday-based week, oldest first.
List<({String weekStart, List<double> share})> repZoneWeeks(Iterable<ExerciseLog> logs) {
  final counts = <String, List<int>>{};
  for (final l in logs) {
    final d = DateTime.parse(l.localDate);
    final monday = datePlusDays(l.localDate, -(d.weekday - 1));
    if (!l.type.usesReps) continue;
    for (final s in l.sets.where((s) => s.isWorking && setCounts(s, l.type))) {
      (counts[monday] ??= [0, 0, 0, 0])[repZone(s.reps!)]++;
    }
  }
  final keys = counts.keys.toList()..sort();
  return [
    for (final k in keys)
      (
        weekStart: k,
        share: [for (final c in counts[k]!) c / counts[k]!.reduce((a, b) => a + b)],
      ),
  ];
}

// ---------------------------------------------------------------------------------------------------- session load

enum LoadFlag { normal, spike, drop }

/// Each session against the average of up to the 4 sessions before it (needs 2 before it): above +25% is a spike,
/// below -25% a drop.
List<LoadFlag> loadFlags(List<double> loads) {
  return [
    for (var i = 0; i < loads.length; i++)
      () {
        final prev = loads.sublist(math.max(0, i - 4), i);
        if (prev.length < 2) return LoadFlag.normal;
        final avg = prev.reduce((a, b) => a + b) / prev.length;
        if (avg <= 0) return LoadFlag.normal;
        final r = loads[i] / avg;
        return r > 1.25 ? LoadFlag.spike : (r < 0.75 ? LoadFlag.drop : LoadFlag.normal);
      }(),
  ];
}

// ------------------------------------------------------------------------------------------------------------ body

class WeightPoint {
  const WeightPoint(this.at, this.kg);
  final DateTime at;
  final double kg;
}

/// The 7-day moving average at each [points] date: the mean of the weigh-ins in the 7 days up to and including it.
List<WeightPoint> trend7(List<WeightPoint> points) {
  final sorted = [...points]..sort((a, b) => a.at.compareTo(b.at));
  return [
    for (final p in sorted)
      WeightPoint(
        p.at,
        () {
          final w = sorted.where((q) => !q.at.isAfter(p.at) && p.at.difference(q.at).inHours < 24 * 7).toList();
          return w.map((q) => q.kg).reduce((a, b) => a + b) / w.length;
        }(),
      ),
  ];
}

/// Change of the 7-day trend over the last week in kg per week, or null with fewer than 14 days of data.
double? weeklyRate(List<WeightPoint> points) {
  if (points.length < 2) return null;
  final t = trend7(points);
  final last = t.last;
  if (last.at.difference(t.first.at).inDays < 14) return null;
  final before = t.lastWhere((p) => last.at.difference(p.at).inDays >= 7, orElse: () => t.first);
  final days = last.at.difference(before.at).inHours / 24;
  return days <= 0 ? null : (last.kg - before.kg) / days * 7;
}

/// U.S. Navy body fat estimate in percent, or null if the numbers do not allow it.
double? navyBodyFat({
  required bool female,
  required double heightCm,
  required double neckCm,
  required double waistCm,
  double? hipCm,
}) {
  if (heightCm <= 0 || neckCm <= 0 || waistCm <= 0) return null;
  double v;
  if (female) {
    if (hipCm == null || hipCm <= 0 || waistCm + hipCm - neckCm <= 0) return null;
    v = 495 / (1.29579 - 0.35004 * _log10(waistCm + hipCm - neckCm) + 0.22100 * _log10(heightCm)) - 450;
  } else {
    if (waistCm - neckCm <= 0) return null;
    v = 495 / (1.0324 - 0.19077 * _log10(waistCm - neckCm) + 0.15456 * _log10(heightCm)) - 450;
  }
  return v.isFinite && v > 0 && v < 70 ? v : null;
}

double _log10(double x) => math.log(x) / math.ln10;

// ----------------------------------------------------------------------------------------------------------- goals

/// Progress toward a target: (start - current) / (start - target). 1.0 is done.
double? goalProgress(double start, double current, double target) =>
    (start - target).abs() < 1e-9 ? null : (start - current) / (start - target);

/// Share of the time between [start] and [end] that has passed by [today], 0-1.
double timeElapsed(String start, String end, String today) {
  final total = DateTime.parse(end).difference(DateTime.parse(start)).inDays;
  if (total <= 0) return 1;
  return (DateTime.parse(today).difference(DateTime.parse(start)).inDays / total).clamp(0.0, 1.0);
}
