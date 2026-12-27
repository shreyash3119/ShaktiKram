import 'assessment_models.dart';
import 'evidence.dart';
import 'kb_models.dart';
import 'recommendation_models.dart';

String? _nextCheckpoint(StageDef stage, Map<String, CheckpointResult> results) {
  bool met(String key) => results[key]?.satisfied == true;
  for (final k in stage.advance.all) {
    if (!met(k)) return k;
  }
  final alternatives = stage.advance.anyOf.where((g) => g.isNotEmpty);
  if (alternatives.isNotEmpty && !alternatives.any((g) => g.every(met))) {
    return alternatives.first.first;
  }
  return stage.checkpoints
      .where((c) => c.scope == 'milestone' && c.isLoggable && !met(c.key))
      .firstOrNull
      ?.key;
}

String _dose(Prescription p) {
  final range = p.holdS ?? p.reps;
  return [
    '${p.sets} sets',
    if (range != null)
      'of ${range.join('-')} ${p.holdS != null ? 'seconds' : 'reps'}',
    if (p.perSide) 'per side',
  ].join(' ');
}

List<Recommendation> recommend(
  KnowledgeBase kb,
  String skillKey,
  Assessment assessment,
  AssessInput input,
  RecommendContext context,
) {
  final skill = kb.skills[skillKey]!;
  final stage = skill.stage(assessment.estimatedStageKey)!;
  final rules = {
    for (final rule in kb.recommendationRules['rules']) rule['rule_id']: rule,
  };
  final days =
      context.splitDays.where((d) => !d.isRest).toList()
        ..sort((a, b) => a.position.compareTo(b.position));
  final split =
      context.splitExerciseKeys.where((k) => !k.startsWith('_')).toSet();
  final results = {
    for (final s in assessment.stages)
      for (final cp in s.checkpoints) cp.key: cp,
  };
  List<String> rows(String k) {
    final e = kb.exercises[k]!;
    return e.leftKey != null && e.rightKey != null
        ? [e.leftKey!, e.rightKey!]
        : [k];
  }

  List<String> present(String k) =>
      {k, ...rows(k)}.where(split.contains).toList();
  bool allowed(String k) =>
      !k.startsWith('_') &&
      kb.exercises.containsKey(k) &&
      {k, ...rows(k)}.every((key) {
        final equipment = kb.exercise(key)?.equipment;
        return !context.restrictedExerciseKeys.contains(key) &&
            (context.equipmentAvailable == null ||
                equipment == null ||
                context.equipmentAvailable!.contains(equipment));
      });
  final candidates = <Recommendation>[];
  void emit(
    String ruleId,
    StageDef origin,
    String key, {
    String? replaces,
    List<String>? resolved,
    List<String>? removed,
    String? day,
    String? next,
    Prescription? dose,
    Map<String, String> values = const {},
  }) {
    final rule = rules[ruleId]!;
    final kind = rule['kind'] as String, reason = rule['reason_code'] as String;
    final replacements =
        removed ?? (replaces == null ? <String>[] : present(replaces));
    final variables = {
      'stage_name': origin.name,
      'exercise': kb.exercises[key]!.name,
      'old_exercise': kb.exercise(replaces ?? '')?.name ?? '',
      'day_label': day ?? '',
      'next_checkpoint_label':
          skill.checkpoint(next ?? '')?.label ?? 'maintain your practice',
      'prescription': dose == null ? '' : _dose(dose),
      ...values,
    };
    final text = (rule['text_template'] as String).replaceAllMapped(
      RegExp(r'\{(\w+)\}'),
      (m) => variables[m[1]]!,
    );
    candidates.add(
      Recommendation(
        id: shortHash16('$skillKey|$kind|$key|$reason|${replaces ?? ''}'),
        skillKey: skillKey,
        kind: kind,
        exerciseKey: key,
        replacesExerciseKey: replaces,
        resolvedExerciseKeys: resolved ?? rows(key),
        replacesResolvedKeys: replacements,
        reasonCode: reason,
        priority: rule['priority'],
        text: text,
        stageKey: origin.key,
        dayLabel: day,
        nextCheckpointKey: next,
        prescription: dose,
      ),
    );
  }

  for (final e in stage.exercises) {
    final key = e.exerciseKey;
    final restricted =
        present(key)
            .where(
              (r) =>
                  context.restrictedExerciseKeys.contains(key) ||
                  context.restrictedExerciseKeys.contains(r),
            )
            .toList();
    if (restricted.isNotEmpty) emit('RR12', stage, key, resolved: restricted);
  }
  final mains =
      stage.exercises
          .where((e) => e.role == 'main' && allowed(e.exerciseKey))
          .toList();
  final main =
      mains.where((e) => present(e.exerciseKey).isNotEmpty).firstOrNull ??
      mains.firstOrNull;
  final maintenance = skill.maintenance;
  final maintaining =
      maintenance != null &&
      assessment.milestones[maintenance.appliesFromMilestone]?.state ==
          'current';
  if (main != null) {
    final key = main.exerciseKey;
    final existing = present(key), sides = rows(key);
    final missing = sides.where((k) => !split.contains(k)).toList();
    if (existing.isEmpty) {
      var replaced = false;
      final lower = skill.stages.where(
        (s) =>
            s.order < stage.order &&
            const {
              'verified',
              'attested',
            }.contains(assessment.stage(s.key)?.status),
      );
      for (final s in lower.toList().reversed) {
        final old =
            s.exercises
                .where(
                  (e) => e.role == 'main' && present(e.exerciseKey).isNotEmpty,
                )
                .firstOrNull;
        if (old == null) continue;
        if ({
          old.exerciseKey,
          ...present(old.exerciseKey),
        }.any(context.protectedExerciseKeys.contains)) {
          emit('RR15', s, old.exerciseKey);
        } else {
          emit(
            'RR01',
            stage,
            key,
            replaces: old.exerciseKey,
            dose: main.prescription,
            values: {'stage_name': s.name},
          );
          replaced = true;
        }
        break;
      }
      if (!replaced && !maintaining) {
        emit('RR02', stage, key, dose: main.prescription);
      }
    } else if (missing.length == sides.length) {
      emit('RR13', stage, key, removed: [key], dose: main.prescription);
    } else if (missing.isNotEmpty) {
      emit('RR14', stage, key, resolved: missing, dose: main.prescription);
    } else {
      final containing = days.where(
        (d) => d.exerciseKeysInOrder.any(sides.contains),
      );
      if (main.placementHint == 'early_in_session') {
        for (final day in containing) {
          if (day.exerciseKeysInOrder.indexWhere(sides.contains) + 1 >
              skill.policy.repositionAfterPosition) {
            emit('RR10', stage, key, day: day.label, dose: main.prescription);
            break;
          }
        }
      }
      emit(
        'RR11',
        stage,
        key,
        day: containing.firstOrNull?.label,
        next: _nextCheckpoint(stage, results),
        dose: main.prescription,
      );
    }
  }

  final foundations = <String>{};
  for (final s in skill.stages.where(
    (s) =>
        s.order < stage.order &&
        assessment.stage(s.key)?.status == 'unverified',
  )) {
    for (final e in s.exercises.where((e) => e.reinforceAfterSkip)) {
      final key = e.exerciseKey;
      if (foundations.length < skill.policy.maxFoundationRecommendations &&
          allowed(key) &&
          present(key).isEmpty &&
          foundations.add(key)) {
        emit('RR03', s, key, dose: e.prescription);
      }
    }
  }
  for (final cp in stage.checkpoints) {
    final gap = results[cp.key]?.evidenceGap;
    if ((gap == 'side_missing' || gap == 'side_unknown') &&
        cp.exerciseKey != null) {
      emit(
        'RR05',
        stage,
        cp.exerciseKey!,
        values: {'checkpoint_label': cp.label},
      );
    }
  }
  final readiness = skill.readiness.where(
    (r) =>
        stage.prerequisites.any(
          (p) => p.readinessCheckpoint == r.checkpointKey,
        ) &&
        !assessment.readiness.any(
          (s) => s.checkpointKey == r.checkpointKey && s.state == 'attested',
        ),
  );
  if (readiness.isNotEmpty) {
    final mobility =
        stage.exercises
            .where(
              (e) =>
                  e.role == 'mobility' &&
                  allowed(e.exerciseKey) &&
                  present(e.exerciseKey).isEmpty &&
                  !foundations.contains(e.exerciseKey),
            )
            .firstOrNull;
    if (mobility != null) {
      emit('RR04', stage, mobility.exerciseKey, dose: mobility.prescription);
    }
    if (main != null) {
      emit(
        'RR06',
        stage,
        main.exerciseKey,
        values: {'advisory_text': readiness.first.advisoryText},
      );
    }
  }
  if (main != null &&
      assessment.milestones['first_achievement']?.state == 'current') {
    final form =
        skill.mastery.checkpoints
            .map(skill.checkpoint)
            .whereType<CheckpointDef>()
            .where(
              (c) => c.role == 'technique' && results[c.key]?.satisfied != true,
            )
            .firstOrNull;
    if (form != null) {
      emit(
        'RR07',
        stage,
        main.exerciseKey,
        values: {'attestation_prompt': form.attestationPrompt ?? form.label},
      );
    }
  }
  if (maintaining &&
      allowed(maintenance.exerciseKey) &&
      present(maintenance.exerciseKey).isEmpty) {
    final keys = {maintenance.exerciseKey, ...rows(maintenance.exerciseKey)};
    final pool = EvidencePool.build(
      input: input,
      relevantKeys: keys,
      types: {for (final k in keys) k: kb.exercises[k]!.type},
    );
    final recent = keys.any(
      (k) =>
          pool
              .sets(
                k,
                withinDays: skill.policy.maintenanceStaleDays,
                historical: false,
              )
              .isNotEmpty,
    );
    if (!recent) {
      emit(
        'RR08',
        stage,
        maintenance.exerciseKey,
        dose: maintenance.prescription,
        values: {
          'milestone_name': maintenance.appliesFromMilestone.replaceAll(
            '_',
            ' ',
          ),
          'days': skill.policy.maintenanceStaleDays.toString(),
        },
      );
    }
  }
  if (main != null && assessment.placementBasis == 'stale_reentry') {
    emit('RR09', stage, main.exerciseKey);
  }
  final continued =
      candidates
          .where((r) => r.kind == 'continue')
          .map((r) => r.exerciseKey)
          .toSet();
  int exerciseOrder(Recommendation r) => skill
      .stage(r.stageKey!)!
      .exercises
      .indexWhere((e) => e.exerciseKey == r.exerciseKey);
  candidates.sort((a, b) {
    final p = a.priority.compareTo(b.priority);
    if (p != 0) return p;
    final s = skill
        .stage(a.stageKey!)!
        .order
        .compareTo(skill.stage(b.stageKey!)!.order);
    return s != 0 ? s : exerciseOrder(a).compareTo(exerciseOrder(b));
  });
  final seen = <(String, String, String)>{};
  return [
    for (final r in candidates)
      if (!(r.kind == 'add' && continued.contains(r.exerciseKey)) &&
          seen.add((
            r.kind,
            r.exerciseKey,
            r.kind == 'note' ? r.reasonCode : '',
          )))
        r,
  ];
}
