import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../training/presentation/training_format.dart' show dateText;
import '../data/skill_models.dart';
import '../data/skills_providers.dart';
import '../engine/skills_engine.dart';
import 'skills_format.dart';
import 'skills_recommendation_flow.dart';
import 'skills_widgets.dart';

String _ignoredText(String code) {
  switch (code) {
    case 'FUTURE_DATED':
      return 'dated in the future';
    case 'BEFORE_RESET':
      return 'before your reset date';
    case 'TYPE_MISMATCH':
      return 'logged with a different exercise type than the skill needs';
    case 'NOT_WORKING':
      return 'warm-up sets';
    case 'NOT_COMPLETED':
      return 'not marked complete';
    case 'INVALID_VALUE':
      return 'missing or invalid values';
    default:
      return reasonText(code).toLowerCase();
  }
}

/// Details of one checkpoint: the rule, the status, the evidence behind it and what is missing. Missing evidence is
/// shown as "no evidence yet", never as a failure.
Future<void> showCheckpointSheet(
  BuildContext context, {
  required SkillDef skill,
  required KnowledgeBase kb,
  required CheckpointDef checkpoint,
  required CheckpointResult? result,
  required SkillSnapshot? snapshot,
}) {
  return showEditorSheet<void>(
    context,
    title: checkpoint.label,
    builder: (sheet) => _CheckpointBody(skill: skill, kb: kb, cp: checkpoint, result: result, snapshot: snapshot),
  );
}

class _CheckpointBody extends ConsumerWidget {
  const _CheckpointBody({required this.skill, required this.kb, required this.cp, required this.result, required this.snapshot});

  final SkillDef skill;
  final KnowledgeBase kb;
  final CheckpointDef cp;
  final CheckpointResult? result;
  final SkillSnapshot? snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final r = result;
    final stage = stageOfCheckpoint(skill, cp.key);
    final tone = checkpointTone(r);
    final canAttest = snapshot != null && snapshot!.activation.isActive && cp.evidence != EvidenceKind.logged && !(r?.status == 'attested');
    final ignored = <String, int>{};
    for (final i in r?.ignoredSets ?? const <IgnoredSet>[]) {
      ignored[i.reasonCode] = (ignored[i.reasonCode] ?? 0) + 1;
    }

    final exerciseKeys = cp.exerciseKeys;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(cp.label, style: TextStyle(color: p.text, fontSize: 21, fontWeight: FontWeight.w800)),
        if (stage != null) MutedText('Stage ${stageNumber(skill, stage.key)}: ${stage.name}'),
        const SizedBox(height: 12),
        ToneBadge(
          tone,
          label: r == null ? 'Not assessed (skill not started)' : checkpointStatusLabel(r),
        ),
        const SizedBox(height: 12),
        InnerTile(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Target', style: TextStyle(color: p.muted, fontSize: 12)),
              Text(checkpointRule(cp), style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text('Evidence from', style: TextStyle(color: p.muted, fontSize: 12)),
              Text(evidenceKindLabel(cp.evidence), style: TextStyle(color: p.text, fontSize: 15)),
              if (cp.status != null) ...[
                const SizedBox(height: 8),
                Text(
                  cp.status == 'approved' ? 'Target approved' : 'Provisional target (a coaching convention)',
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        if (r != null) ...[
          const SizedBox(height: 12),
          const GroupLabel('Your evidence'),
          if (r.bestValue != null)
            InfoLine('Best recorded: ${r.bestValue! == r.bestValue!.roundToDouble() ? r.bestValue!.toStringAsFixed(0) : r.bestValue!.toStringAsFixed(1)}${cp.unit != null ? ' ${cp.unit}' : ''}'
                '${r.achievedOn != null ? ' on ${dateText(r.achievedOn!)}' : ''}'),
          if (r.evidence.isNotEmpty) InfoLine('${r.evidence.length} logged sets count towards this.'),
          if (r.impliedByHigherStage) const InfoLine('Counted as implied by a higher stage, not by its own logged sets.'),
          if (r.staleOnly) const InfoLine('Only older workouts show this, outside the recent window.'),
          if (r.regressed && r.historicalBestValue != null) InfoLine('You reached ${r.historicalBestValue} before; your recent best is lower.'),
          if (r.evidenceGap == 'side_missing') const InfoLine('Needs sets logged on both sides. One side has no sets yet.'),
          if (r.evidenceGap == 'side_unknown') const InfoLine('Some sets have no side recorded, so they cannot be counted.'),
          if (r.evidence.isEmpty && r.bestValue == null && r.status != 'attested')
            const InfoLine('No matching logged sets yet. That is not a failed attempt.'),
          if (ignored.isNotEmpty)
            InfoLine('Not counted: ${ignored.entries.map((e) => '${e.value} ${_ignoredText(e.key)}').join(', ')}.'),
        ],
        if (exerciseKeys.isNotEmpty) ...[
          const SizedBox(height: 12),
          const GroupLabel('Exercises'),
          for (final k in exerciseKeys)
            _ExerciseLine(kb: kb, exerciseKey: k, mapping: snapshot?.mappings[k]),
        ],
        if (cp.safetyNote != null) ...[const SizedBox(height: 8), InfoLine(cp.safetyNote!)],
        if (canAttest) ...[
          const SizedBox(height: 16),
          AppButton(
            cp.evidence == EvidenceKind.selfReport ? 'Confirm I can do this' : 'Confirm this myself',
            onPressed: () => _attest(context, ref),
          ),
          const MutedText('Self-confirmation is kept separate from verified, logged evidence.', size: 12),
        ],
      ],
    );
  }

  Future<void> _attest(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Confirm this checkpoint'),
        content: Text(cp.attestationPrompt ?? 'Do you confirm that you can meet: ${checkpointRule(cp)}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Yes, confirm')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final done = await runSkillsAction(context, () async {
      final service = await ref.read(skillsServiceProvider.future);
      await service.attestCheckpoint(skill.key, cp.key);
    }, done: 'Saved as self-confirmed.');
    if (done && context.mounted) Navigator.of(context).pop();
  }
}

class _ExerciseLine extends ConsumerWidget {
  const _ExerciseLine({required this.kb, required this.exerciseKey, required this.mapping});

  final KnowledgeBase kb;
  final String exerciseKey;
  final ExerciseMappingResult? mapping;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final id = mapping?.exerciseId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(exerciseName(kb, exerciseKey), style: TextStyle(color: p.text, fontSize: 15)),
                if (mapping != null && !mapping!.isMapped)
                  Text('Not linked to one of your exercises', style: TextStyle(color: p.amber, fontSize: 12))
                else if (mapping != null && mapping!.exerciseName != null && mapping!.exerciseName != exerciseName(kb, exerciseKey))
                  Text('Your exercise: ${mapping!.exerciseName}', style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
          if (id != null)
            LinkText('Progress', onTap: () {
              openExerciseProgress(ref, context, id);
              Navigator.of(context).pop();
            }),
        ],
      ),
    );
  }
}
