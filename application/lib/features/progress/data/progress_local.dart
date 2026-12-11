import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/anatomy/muscle_exposure_mapper.dart';
import '../../../core/anatomy/muscle_mapping.dart';
import '../../lifestyle/data/lifestyle_models.dart';
import '../../lifestyle/data/lifestyle_providers.dart';
import '../../training/data/training_metrics.dart';
import '../../training/data/training_models.dart';
import '../../training/data/training_providers.dart';
import '../../training/presentation/exercise_sheet.dart' show muscleBundleProvider;
import '../../training/presentation/training_format.dart';
import 'progress_math.dart';
import 'progress_models.dart';
import 'progress_providers.dart';

// Progress is worked out on the phone from the logs it holds, so it works offline and matches Training exactly.

/// Every finished exercise with all its completed sets, grouped by exercise id.
final logsByExerciseProvider = FutureProvider<Map<String, List<ExerciseLog>>>((ref) async {
  final logs = await ref.watch(fullLogProvider.future);
  final out = <String, List<ExerciseLog>>{};
  for (final l in logs) {
    (out[l.exerciseId] ??= []).add(l);
  }
  return out;
});

/// Which body-map groups each exercise trains (primary / secondary), from the same muscle mapping Training uses.
final groupRolesProvider = FutureProvider<Map<String, GroupRoles>>((ref) async {
  final links = await ref.watch(exerciseLinksProvider.future);
  final muscles = await ref.watch(musclesProvider.future);
  final keyById = {for (final m in muscles) m.id: m.key};
  final out = <String, GroupRoles>{};
  links.forEach((exerciseId, list) {
    final primary = <String>{};
    final secondary = <String>{};
    for (final l in list) {
      final g = anatomyGroupFor(keyById[l.muscleId] ?? '');
      if (g == null) continue;
      (l.role == 'primary' ? primary : secondary).add(g);
    }
    out[exerciseId] = GroupRoles(primary, secondary);
  });
  return out;
});

const _trackedKey = 'progress_tracked_lifts';

/// The lifts on the Strength change card. Chosen with "Edit lifts" and kept on this phone. Until one is chosen, the 6
/// compound lifts with the most sessions in the last 90 days.
class TrackedLifts extends Notifier<List<String>?> {
  @override
  List<String>? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList(_trackedKey);
      if (saved != null) state = saved;
    } catch (_) {}
  }

  Future<void> set(List<String> ids) async {
    state = ids;
    try {
      await (await SharedPreferences.getInstance()).setStringList(_trackedKey, ids);
    } catch (_) {}
  }
}

final trackedLiftsSettingProvider = NotifierProvider<TrackedLifts, List<String>?>(TrackedLifts.new);

/// Exercise ids that are worth tracking: logged at least twice, most-logged first.
final loggedExercisesProvider = FutureProvider<List<String>>((ref) async {
  final by = await ref.watch(logsByExerciseProvider.future);
  final ids = [for (final e in by.entries) if (e.value.length >= 2) e.key]
    ..sort((a, b) => by[b]!.length.compareTo(by[a]!.length));
  return ids;
});

final trackedLiftsProvider = FutureProvider<List<String>>((ref) async {
  final saved = ref.watch(trackedLiftsSettingProvider);
  if (saved != null) return saved;
  final by = await ref.watch(logsByExerciseProvider.future);
  final library = await ref.watch(exerciseLibraryProvider.future);
  final compound = {for (final e in library) if (e.category == 'compound') e.id};
  final since = datePlus(todayDate(), -90);
  final ids = [
    for (final e in by.entries)
      if (compound.contains(e.key) && e.value.where((l) => l.localDate.compareTo(since) >= 0).length >= 2) e.key,
  ]..sort((a, b) => by[b]!.length.compareTo(by[a]!.length));
  return ids.take(6).toList();
});

/// The 30-day change of the tracked lifts and its median.
final strengthChangeProvider = FutureProvider<({List<LiftChange> lifts, double? median})>((ref) async {
  final by = await ref.watch(logsByExerciseProvider.future);
  final tracked = await ref.watch(trackedLiftsProvider.future);
  return strengthChange(by, tracked, todayDate());
});

/// Median change for the 30 days ending each of the last 12 weeks (oldest first).
final rollingMedianProvider = FutureProvider<List<double?>>((ref) async {
  final by = await ref.watch(logsByExerciseProvider.future);
  final tracked = await ref.watch(trackedLiftsProvider.future);
  return rollingMedian(by, tracked, todayDate());
});

/// A body-map group with its 4-week target and mode: the saved one, else the built-in default of the body map file.
class MuscleRow {
  const MuscleRow(this.group, this.target, this.sets);
  final MuscleGroup group;
  final MuscleTarget target;
  final GroupSets sets;

  double get effective => sets.effective;
  MuscleTier get tier => tierOf(effective, target.min);
  double get percent => target.min <= 0 ? 0 : effective / target.min * 100;
  bool get isGoal => target.mode != MuscleMode.notAGoal;
}

final muscleRowsProvider = FutureProvider<List<MuscleRow>>((ref) async {
  final bundle = await ref.watch(muscleBundleProvider.future);
  final logs = await ref.watch(fullLogProvider.future);
  final roles = await ref.watch(groupRolesProvider.future);
  final saved = (await ref.watch(targetsProvider.future))?.muscleTargets ?? const <String, MuscleTarget>{};
  final sets = groupSets(logs, roles, todayDate());
  return [
    for (final g in bundle.groups)
      if (g.tappable)
        MuscleRow(
          g,
          saved[g.id] ?? MuscleTarget(g.targetMin, g.targetMax, MuscleMode.normal),
          sets[g.id] ?? const GroupSets(),
        ),
  ];
});

/// The six regions of the Muscle balance radar and the groups in each.
const radarRegions = <(String, List<String>)>[
  ('Chest', ['chest']),
  ('Back', ['back', 'traps']),
  ('Shoulders', ['shoulders']),
  ('Arms', ['biceps', 'triceps', 'forearms']),
  ('Legs', ['quads', 'hamstrings', 'glutes', 'calves-shins']),
  ('Core', ['abs', 'obliques-serratus']),
];

/// Percent of target reached per region (can be over 100), ignoring groups marked "Not a goal".
List<({String label, double percent})> regionPercents(List<MuscleRow> rows) => [
  for (final r in radarRegions)
    (
      label: r.$1,
      percent: () {
        final inRegion = rows.where((m) => r.$2.contains(m.group.id) && m.isGoal).toList();
        final target = inRegion.fold(0.0, (a, m) => a + m.target.min);
        final done = inRegion.fold(0.0, (a, m) => a + m.effective);
        return target <= 0 ? 0.0 : done / target * 100;
      }(),
    ),
];

// ---------------------------------------------------------------------------------------------------- body weight

/// Weight readings, oldest first.
final weightPointsProvider = FutureProvider<List<WeightPoint>>((ref) async {
  final all = await ref.watch(measurementsProvider('weight').future);
  return [
    for (final m in all)
      WeightPoint(m.occurredAt ?? DateTime.parse('${m.localDate}T12:00:00'), m.value),
  ]..sort((a, b) => a.at.compareTo(b.at));
});

/// The active weight goal against the readings: where it started, where it is now, and whether that is ahead of or
/// behind a straight line from start to target.
class WeightGoalState {
  const WeightGoalState({
    required this.goal,
    required this.start,
    required this.current,
    required this.target,
    required this.progress,
    required this.elapsed,
  });

  final Goal goal;
  final double start;
  final double current;
  final double target;

  /// 0-1+ share of the distance covered, and share of the time used.
  final double progress;
  final double elapsed;

  /// kg ahead (positive) or behind (negative) a straight line to the target date.
  double get aheadKg => (progress - elapsed) * (start - target).abs();
  bool get cutting => target < start;
}

final weightGoalProvider = FutureProvider<WeightGoalState?>((ref) async {
  final goals = await ref.watch(goalsProvider.future);
  final points = await ref.watch(weightPointsProvider.future);
  if (points.isEmpty) return null;
  final goal = goals
      .where((g) => g.status == 'active' && g.targetMetric == 'weight' && g.targetValue != null)
      .firstOrNull;
  if (goal == null) return null;
  final startAt = DateTime.parse(goal.startDate);
  final start = points.firstWhere((p) => !p.at.isBefore(startAt), orElse: () => points.first).kg;
  final current = trend7(points).last.kg;
  final progress = goalProgress(start, current, goal.targetValue!);
  if (progress == null) return null;
  final elapsed = goal.targetDate == null ? 0.0 : timeElapsed(goal.startDate, goal.targetDate!, todayDate());
  return WeightGoalState(
    goal: goal,
    start: start,
    current: current,
    target: goal.targetValue!,
    progress: progress,
    elapsed: elapsed,
  );
});
