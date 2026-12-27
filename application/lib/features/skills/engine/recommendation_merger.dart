import 'dart:convert';

import 'evidence.dart';
import 'kb_models.dart';
import 'recommendation_models.dart';

typedef _Entry = ({Recommendation item, int index});
int _compare(_Entry a, _Entry b) {
  final priority = a.item.priority.compareTo(b.item.priority);
  if (priority != 0) return priority;
  final skill = a.item.skillKey.compareTo(b.item.skillKey);
  return skill != 0 ? skill : a.index.compareTo(b.index);
}

MergeResult mergeRecommendations(
  List<SkillRecommendationBundle> skills,
  MergePolicy policy, {
  List<DismissalRecord> dismissals = const [],
}) {
  final bundles = {for (final s in skills) s.skillKey: s};
  final groups = <(String, String, String), List<_Entry>>{};
  for (final s in skills) {
    for (final (index, original) in s.recommendations.indexed) {
      var r = original;
      final target = switch (r.kind) {
        'remove' => r.exerciseKey,
        'replace' => r.replacesExerciseKey,
        _ => null,
      };
      if (target != null &&
          r.reasonCode != 'RESTRICTED_EXERCISE_IN_SPLIT' &&
          skills.any(
            (other) =>
                other.skillKey != s.skillKey &&
                other.protectedExerciseKeys.contains(target),
          )) {
        const reason = 'PROTECTED_BY_OTHER_SKILL';
        r = Recommendation(
          id: shortHash16('${s.skillKey}|note|$target|$reason|'),
          skillKey: s.skillKey,
          kind: 'note',
          exerciseKey: target,
          reasonCode: reason,
          priority: 55,
          text:
              '${target.replaceAll('_', ' ')} is needed by another active skill, so this skill will not replace or remove it.',
        );
      }
      final key = (
        r.kind,
        r.exerciseKey,
        r.kind == 'note' ? r.reasonCode : r.replacesExerciseKey ?? '',
      );
      (groups[key] ??= []).add((item: r, index: index));
    }
  }
  final folded = <(String, String, String), List<_Entry>>{};
  for (final key in groups.keys.where((k) => k.$1 == 'add').toList()) {
    final continued = ('continue', key.$2, '');
    final targets =
        groups.containsKey(continued)
            ? [continued]
            : groups.keys
                .where((k) => k.$1 == 'replace' && k.$2 == key.$2)
                .toList();
    if (targets.isEmpty) continue;
    final adds = groups.remove(key)!;
    for (final target in targets) {
      folded[target] = adds;
    }
  }
  final ranked = groups.entries.toList();
  final encounterOrder = {for (final (i, g) in ranked.indexed) g.key: i};
  final deferredOrder = <String, int>{};
  for (final group in ranked) {
    group.value.sort(_compare);
  }
  ranked.sort((a, b) => _compare(a.value.first, b.value.first));
  final cards = <MergedRecommendation>[],
      info = <MergedRecommendation>[],
      deferred = <MergedRecommendation>[];
  final suppressed = <String>[], replaced = <String>{};
  for (final group in ranked) {
    final members = [...group.value, ...?folded[group.key]];
    final r = members.first.item;
    final contributors =
        members.map((m) => m.item.skillKey).toSet().toList()..sort();
    final informational = r.kind == 'note' || r.kind == 'continue';
    final prefix = '${r.kind}|${r.exerciseKey}';
    final suffix = r.replacesExerciseKey ?? '';
    final id = shortHash16('$prefix|${r.reasonCode}|$suffix');
    final dismissalKey = informational ? id : shortHash16('$prefix|$suffix');
    final conflict = r.kind == 'replace' && !replaced.add(suffix);
    bool valid(DismissalRecord d) {
      // Accept note decisions written using the three-field identity as well
      // as the merged display ID used by the C2.2 wire format.
      final matches =
          d.dismissalKey == dismissalKey ||
          (r.kind == 'note' &&
              d.dismissalKey == shortHash16('$prefix|${r.reasonCode}'));
      if (policy.asOf.isEmpty || d.decision != 'dismissed' || !matches) {
        return false;
      }
      final age = daysBetween(policy.asOf, d.decidedOn);
      return age >= 0 &&
          age < policy.dismissalDays &&
          contributors.every((k) {
            final s = bundles[k]!;
            return d.stageContext.containsKey(k) &&
                d.stageContext[k] == s.estimatedStageKey &&
                (s.activationId == null ||
                    d.activationIds.contains(s.activationId));
          });
    }

    if (!conflict &&
        r.kind != 'continue' &&
        (policy.dismissedIds.contains(id) || dismissals.any(valid))) {
      suppressed.add(id);
      continue;
    }
    final reason =
        conflict
            ? 'CONFLICTING_REPLACEMENT'
            : !informational && cards.length >= policy.maxActionableCards
            ? 'CAP_EXCEEDED'
            : null;
    final prescriptions = {jsonEncode(r.prescription?.toJson())};
    final alternatives = <Prescription>[];
    for (final m in members.skip(1)) {
      final p = m.item.prescription;
      if (p != null && prescriptions.add(jsonEncode(p.toJson()))) {
        alternatives.add(AlternativePrescription(m.item.skillKey, p));
      }
    }
    final card = MergedRecommendation(
      id: id,
      dismissalKey: dismissalKey,
      kind: r.kind,
      exerciseKey: r.exerciseKey,
      replacesExerciseKey: r.replacesExerciseKey,
      resolvedExerciseKeys: r.resolvedExerciseKeys,
      replacesResolvedKeys: r.replacesResolvedKeys,
      reasonCode: r.reasonCode,
      reasonCodes: members.map((m) => m.item.reasonCode).toSet().toList(),
      skillKeys: contributors,
      priority: r.priority,
      text: r.text,
      dayLabel: r.dayLabel,
      nextCheckpointKey: r.nextCheckpointKey,
      prescription: r.prescription,
      alternativePrescriptions: alternatives,
      deferredReason: reason,
    );
    if (reason != null) deferredOrder[id] = encounterOrder[group.key]!;
    (informational
            ? info
            : reason != null
            ? deferred
            : cards)
        .add(card);
  }
  // Preserve input order within each deferred priority after selecting the cards.
  deferred.sort((a, b) {
    final p = a.priority.compareTo(b.priority);
    return p != 0 ? p : deferredOrder[a.id]!.compareTo(deferredOrder[b.id]!);
  });
  info.sort((a, b) {
    final p = a.priority.compareTo(b.priority);
    if (p != 0) return p;
    final e = a.exerciseKey.compareTo(b.exerciseKey);
    return e != 0 ? e : a.reasonCode.compareTo(b.reasonCode);
  });
  return MergeResult(
    cards: cards,
    informational: info,
    deferred: deferred,
    suppressedIds: suppressed,
  );
}
