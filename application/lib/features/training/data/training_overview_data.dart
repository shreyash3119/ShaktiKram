import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'training_metrics.dart';
import 'training_models.dart';
import 'training_providers.dart';

/// Up to three muscle names a template mainly trains, from the primary muscles of its exercises, weighted by their
/// planned sets. Shown as small pills on the Today card.
final templateTargetMusclesProvider =
    FutureProvider.family<List<String>, String>((ref, templateVersionId) async {
      final exercises = await ref.watch(
        templateExercisesProvider(templateVersionId).future,
      );
      final links = await ref.watch(exerciseLinksProvider.future);
      final muscles = await ref.watch(musclesProvider.future);
      final label = {for (final m in muscles) m.id: m.label};
      final weight = <String, int>{};
      for (final e in exercises) {
        for (final l in links[e.exerciseId] ?? const []) {
          if (l.role != 'primary') continue;
          final name = label[l.muscleId];
          if (name != null) weight[name] = (weight[name] ?? 0) + e.targetSets;
        }
      }
      final ranked = weight.entries.toList()
        ..sort((a, b) {
          final c = b.value.compareTo(a.value);
          return c != 0 ? c : a.key.compareTo(b.key);
        });
      return [for (final e in ranked.take(3)) e.key];
    });

/// Planned working sets by movement group (Push / Pull / Legs / Core) over one week of a split: each non-rest day's
/// template, each exercise's planned sets counted for the movement group of its primary muscles (a set that trains
/// two groups as primary is split between them). A rolling split is scaled to seven days. Keyed by the split's
/// version id.
final splitBalanceProvider =
    FutureProvider.family<Map<MovementGroup, double>, String>((
      ref,
      splitVersionId,
    ) async {
      final repo = ref.watch(trainingRepositoryProvider);
      final splits = await ref.watch(splitsProvider.future);
      final matches = splits.where((s) => s.versionId == splitVersionId);
      if (matches.isEmpty) return {for (final g in MovementGroup.values) g: 0.0};
      final split = matches.first;
      final links = await ref.watch(exerciseLinksProvider.future);
      final muscles = {
        for (final m in await ref.watch(musclesProvider.future)) m.id: m,
      };
      final out = {for (final g in MovementGroup.values) g: 0.0};
      for (final d in split.days) {
        if (d.isRest || d.templateId == null) continue;
        final v = await repo.currentVersionOfTemplate(d.templateId!);
        if (v == null) continue;
        for (final e in await repo.templateExercises(v.id)) {
          final groups = <MovementGroup>{};
          for (final l in links[e.exerciseId] ?? const []) {
            if (l.role != 'primary') continue;
            final m = muscles[l.muscleId];
            final g = m == null ? null : movementGroupFor(m.groupKey, m.key);
            if (g != null) groups.add(g);
          }
          if (groups.isEmpty) continue;
          for (final g in groups) {
            out[g] = out[g]! + e.targetSets / groups.length;
          }
        }
      }
      final cycle = split.cycleLengthDays;
      final scale = (split.pattern != 'fixed_weekly' && cycle != null && cycle > 0)
          ? 7 / cycle
          : 1.0;
      return {for (final e in out.entries) e.key: e.value * scale};
    });

/// Planned working sets in a week of [split] (all movement groups together).
double plannedWeeklySets(Map<MovementGroup, double> balance) =>
    balance.values.fold(0.0, (a, b) => a + b);
