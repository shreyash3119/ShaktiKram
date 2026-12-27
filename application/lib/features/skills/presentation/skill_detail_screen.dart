import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../../training/presentation/training_format.dart' show dateText;
import '../data/skill_models.dart';
import '../data/skills_providers.dart';
import '../data/skills_service.dart';
import '../engine/skills_engine.dart';
import 'skill_checkpoint_sheet.dart';
import 'skill_mapping_sheet.dart';
import 'skills_format.dart';
import 'skills_recommendation_flow.dart';
import 'skills_screen.dart' show RowListSpaced;
import 'skills_widgets.dart';

/// One skill: assessment, roadmap of stages and checkpoints, mastery, recommendations, exercise links and lifecycle.
/// A skill that has not been started can still be explored (requirements and stages only; nothing is assessed or saved).
class SkillDetailScreen extends ConsumerWidget {
  const SkillDetailScreen({super.key, required this.skillKey});

  final String skillKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kbAsync = ref.watch(skillsKnowledgeBaseProvider);
    return kbAsync.when(
      loading: () => const ScreenFrame(title: 'Skill', leading: SkillsBack(), children: [LoadingView()]),
      error: (e, _) => ScreenFrame(
        title: 'Skill',
        leading: const SkillsBack(),
        children: [ErrorView(message: skillsErrorText(e), onRetry: () => ref.invalidate(skillsKnowledgeBaseProvider))],
      ),
      data: (kb) {
        final skill = kb.skill(skillKey);
        if (skill == null) {
          return const ScreenFrame(
            title: 'Skill',
            leading: SkillsBack(),
            children: [EmptyView(title: 'Skill not found', message: 'It is not in this version of the app.')],
          );
        }
        return _Detail(skill: skill, kb: kb);
      },
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.skill, required this.kb});

  final SkillDef skill;
  final KnowledgeBase kb;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(skillActivationHistoryProvider).valueOrNull ?? const <SkillActivation>[];
    final mine = [for (final a in history) if (a.skillKey == skill.key) a];
    final live = mine.where((a) => !a.isStopped).firstOrNull;
    final stopped = live == null ? mine.firstOrNull : null;
    final snapAsync = live == null ? null : ref.watch(skillSnapshotProvider(skill.key));
    final snap = snapAsync?.valueOrNull;
    final status = live?.status ?? (stopped != null ? 'stopped' : null);

    return ScreenFrame(
      title: skill.name,
      subtitle: status == null ? 'Not started' : skillStatusLabel(status),
      leading: const SkillsBack(),
      children: [
        const OfflineNote(),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(skill.summary, style: TextStyle(color: context.pal.text, fontSize: 15)),
              if (snap?.kbVersionChanged ?? false) ...[
                const SizedBox(height: 10),
                InfoLine('The skill definition was updated (${live!.kbVersion} to ${skill.kbVersion}). Your progress is re-read with the new rules.'),
              ],
              if (live != null && live.isPaused) ...[
                const SizedBox(height: 10),
                const InfoLine('Paused: nothing is evaluated, recommended or notified until you resume.'),
              ],
              if (status == null) ...[
                const SizedBox(height: 10),
                const InfoLine('Passive until you start it: no recommendations or reminders.'),
              ],
            ],
          ),
        ),
        _LifecycleCard(skill: skill, live: live, stopped: stopped),
        if (live != null && snapAsync != null)
          AsyncBody(
            value: snapAsync,
            onRetry: () => ref.invalidate(skillSnapshotProvider(skill.key)),
            builder: (s) => s == null
                ? const AppCard(child: MutedText('This skill is not being tracked.'))
                : _Assessment(snapshot: s, kb: kb),
          ),
        if (snap != null) _Mapping(snapshot: snap),
        if (snap != null && live!.isActive) _SkillRecommendations(snapshot: snap, kb: kb),
        _Roadmap(skill: skill, kb: kb, snapshot: snap),
        _MasteryCard(skill: skill, kb: kb, snapshot: snap),
        if (skill.readiness.isNotEmpty) _Readiness(skill: skill, kb: kb, snapshot: snap),
        if (skill.dependencies.isNotEmpty) _Related(skill: skill, kb: kb),
        const SkillsDisclaimer(),
      ],
    );
  }
}

// ---------------- Lifecycle ----------------

class _LifecycleCard extends ConsumerWidget {
  const _LifecycleCard({required this.skill, required this.live, required this.stopped});

  final SkillDef skill;
  final SkillActivation? live;
  final SkillActivation? stopped;

  Future<bool> _confirm(BuildContext context, String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function(SkillsService service) action, String done) async {
    await runSkillsAction(context, () async {
      final service = await ref.read(skillsServiceProvider.future);
      await action(service);
    }, done: done);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = live;
    final buttons = <Widget>[];
    if (a == null && stopped == null) {
      buttons.add(AppButton.primary('Start this skill', onPressed: () async {
        final ok = await _confirm(
          context,
          'Start ${skill.name}?',
          'Your logged workouts place you at a stage automatically, so you will not start from stage 1 unless your history says so. Anything you have already achieved is recorded quietly and will not trigger notifications.',
          'Start',
        );
        if (ok && context.mounted) await _run(context, ref, (s) => s.startSkill(skill.key), 'Started. Placed from your workout history.');
      }));
    } else if (a == null && stopped != null) {
      buttons.add(AppButton.primary('Restart this skill', onPressed: () async {
        final ok = await _confirm(context, 'Restart ${skill.name}?', 'A new baseline is taken from your workouts now. Earlier achievements stay in your history.', 'Restart');
        if (ok && context.mounted) await _run(context, ref, (s) => s.restartSkill(skill.key), 'Restarted.');
      }));
    } else if (a != null) {
      if (a.isPaused) {
        buttons.add(AppButton.primary('Resume', onPressed: () => _run(context, ref, (s) => s.resumeSkill(skill.key), 'Resumed. Anything already achieved is recorded quietly.')));
      } else if (a.isActive) {
        buttons.add(AppButton('Pause', onPressed: () => _run(context, ref, (s) => s.pauseSkill(skill.key), 'Paused.')));
      }
      buttons.add(AppButton('Stop tracking', kind: ButtonKind.danger, onPressed: () async {
        final ok = await _confirm(context, 'Stop ${skill.name}?', 'Tracking, recommendations and reminders for this skill end. Your workouts and history stay, and you can restart later.', 'Stop');
        if (ok && context.mounted) await _run(context, ref, (s) => s.stopSkill(skill.key), 'Stopped.');
      }));
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          buttons[i],
        ],
      ],
    );
  }
}

// ---------------- Assessment ----------------

class _Assessment extends StatelessWidget {
  const _Assessment({required this.snapshot, required this.kb});

  final SkillSnapshot snapshot;
  final KnowledgeBase kb;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final skill = snapshot.skill;
    final a = snapshot.assessment;
    final placed = hasPlacement(a);
    Widget line(String label, String? key, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text('$label: ', style: TextStyle(color: p.muted, fontSize: 14)),
          Expanded(
            child: Text(
              key == null ? 'None yet' : stageName(skill, key),
              style: TextStyle(color: key == null ? p.muted : (color ?? p.text), fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            placed ? 'Practising: ${stageName(skill, a.estimatedStageKey)}' : 'Not assessed yet',
            style: TextStyle(color: p.link, fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          MutedText(placed ? '${placementLabel(a.placementBasis)} · ${confidenceLabel(a.confidence)}' : 'Log workouts with the linked exercises, or confirm a checkpoint yourself.', size: 13),
          const SizedBox(height: 12),
          StageSegments(skill: skill, assessment: a),
          const SizedBox(height: 10),
          const StageLegend(),
          const SizedBox(height: 12),
          Divider(color: p.divider, height: 1),
          const SizedBox(height: 8),
          line('Verified', a.highestVerifiedStageKey, color: p.green),
          line('Self-confirmed', a.highestAttestedStageKey, color: p.link),
          line('Reached before', a.highestHistoricalStageKey),
          if (a.historicalExceedsCurrent)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: InfoLine('Your history includes a higher stage than your recent workouts show. It is shown as a hint and does not move your estimate.'),
            ),
          if (a.stageSkips.isNotEmpty)
            for (final s in a.stageSkips)
              InfoLine('${stageName(skill, s.from)} to ${stageName(skill, s.to)}: ${basisLabel(s.reason)}.'),
        ],
      ),
    );
  }
}

// ---------------- Exercise mapping ----------------

class _Mapping extends StatelessWidget {
  const _Mapping({required this.snapshot});

  final SkillSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final todo = snapshot.unmappedKeys.length + snapshot.typeMismatches.length;
    final p = context.pal;
    return AppCard(
      child: InkWell(
        onTap: () => showMappingSheet(context, skillKey: snapshot.skill.key),
        child: Row(
          children: [
            Icon(todo == 0 ? Icons.link_rounded : Icons.link_off_rounded, color: todo == 0 ? p.green : p.amber),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Exercises', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16)),
                  MutedText(
                    todo == 0
                        ? 'All linked to your exercises'
                        : '${snapshot.unmappedKeys.length} not linked, ${snapshot.typeMismatches.length} with a different logging type',
                    size: 13,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: p.muted),
          ],
        ),
      ),
    );
  }
}

// ---------------- Recommendations for this skill ----------------

class _SkillRecommendations extends ConsumerWidget {
  const _SkillRecommendations({required this.snapshot, required this.kb});

  final SkillSnapshot snapshot;
  final KnowledgeBase kb;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recs = ref.watch(skillRecommendationsProvider).valueOrNull;
    if (recs == null) return const SizedBox.shrink();
    final snaps = ref.watch(trackedSkillSnapshotsProvider).valueOrNull ?? const <SkillSnapshot>[];
    final mine = [
      for (final r in [...recs.cards, ...recs.informational])
        if (r.skillKeys.contains(snapshot.skill.key) && r.kind != 'note') r,
    ];
    if (mine.isEmpty) return const SizedBox.shrink();
    return TitledCard(
      title: 'Suggestions for this skill',
      children: [
        RowListSpaced([for (final r in mine) RecommendationTile(item: r, kb: kb, snapshots: snaps)]),
      ],
    );
  }
}

// ---------------- Roadmap ----------------

class _Roadmap extends ConsumerWidget {
  const _Roadmap({required this.skill, required this.kb, required this.snapshot});

  final SkillDef skill;
  final KnowledgeBase kb;
  final SkillSnapshot? snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = snapshot?.assessment;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Stages and checkpoints'),
        const SizedBox(height: 12),
        for (var i = 0; i < skill.stages.length; i++) ...[
          _StageCard(
            skill: skill,
            kb: kb,
            index: i,
            snapshot: snapshot,
            result: a?.stages.where((s) => s.key == skill.stages[i].key).firstOrNull,
            current: a != null && hasPlacement(a) && a.estimatedStageKey == skill.stages[i].key,
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _StageCard extends ConsumerWidget {
  const _StageCard({
    required this.skill,
    required this.kb,
    required this.index,
    required this.snapshot,
    required this.result,
    required this.current,
  });

  final SkillDef skill;
  final KnowledgeBase kb;
  final int index;
  final SkillSnapshot? snapshot;
  final StageResult? result;
  final bool current;

  Future<void> _override(BuildContext context, WidgetRef ref, StageDef stage, String kind, String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await runSkillsAction(context, () async {
      final service = await ref.read(skillsServiceProvider.future);
      await service.addOverride(skill.key, stage.key, kind);
    }, done: 'Saved. It is recorded as set by you.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final stage = skill.stages[index];
    final tone = result == null ? StageTone.none : toneOf(result!);
    final canEdit = snapshot != null && snapshot!.activation.isActive;
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: current ? Border.all(color: p.link, width: 1.5) : null,
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey('stage-${skill.key}-${stage.key}'),
          initiallyExpanded: current,
          tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          title: Text('${index + 1}. ${stage.name}', style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w800)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 12,
              children: [
                if (result != null) ToneBadge(tone),
                if (current) Text('Current estimate', style: TextStyle(color: p.link, fontSize: 13, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stage.description.isNotEmpty) Text(stage.description, style: TextStyle(color: p.muted, fontSize: 14)),
            if (result != null) ...[const SizedBox(height: 6), MutedText(basisLabel(result!.basis), size: 13)],
            if (result?.datesRequired != null)
              MutedText('Repeated on ${result!.datesCurrent ?? 0} of ${result!.datesRequired} separate days', size: 13),
            const SizedBox(height: 10),
            const GroupLabel('Checkpoints'),
            for (final c in stage.checkpoints)
              _CheckpointRow(skill: skill, kb: kb, cp: c, result: result?.checkpoints.where((r) => r.key == c.key).firstOrNull, snapshot: snapshot),
            if (stage.exercises.isNotEmpty) ...[
              const SizedBox(height: 10),
              const GroupLabel('Exercises'),
              for (final e in stage.exercises) _StageExerciseRow(kb: kb, e: e, mapping: snapshot?.mappings[e.exerciseKey]),
            ],
            if (canEdit) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                children: [
                  LinkText('Start me at this stage', onTap: () => _override(context, ref, stage, 'start_at', 'Start at ${stage.name}?', 'Your estimate begins here from today. Your logged workouts are not changed.')),
                  LinkText('Treat as skipped', onTap: () => _override(context, ref, stage, 'skip', 'Skip ${stage.name}?', 'This stage is counted as passed because you chose to, and it is labelled that way.')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CheckpointRow extends StatelessWidget {
  const _CheckpointRow({required this.skill, required this.kb, required this.cp, required this.result, required this.snapshot});

  final SkillDef skill;
  final KnowledgeBase kb;
  final CheckpointDef cp;
  final CheckpointResult? result;
  final SkillSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = result;
    final tone = checkpointTone(r);
    final scope = cp.scope == 'advance' ? '' : ' (${humanize(cp.scope).toLowerCase()})';
    return InkWell(
      onTap: () => showCheckpointSheet(context, skill: skill, kb: kb, checkpoint: cp, result: r, snapshot: snapshot),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(toneIcon(tone), color: toneColor(context, tone), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${cp.label}$scope', style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(
                    r == null ? checkpointRule(cp) : '${checkpointRule(cp)} · ${checkpointStatusLabel(r)}',
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: p.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

class _StageExerciseRow extends ConsumerWidget {
  const _StageExerciseRow({required this.kb, required this.e, required this.mapping});

  final KnowledgeBase kb;
  final StageExercise e;
  final ExerciseMappingResult? mapping;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final id = mapping?.exerciseId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(exerciseName(kb, e.exerciseKey), style: TextStyle(color: p.text, fontSize: 15)),
                Text(
                  '${exerciseRoleLabel(e.role)} · ${humanize(e.relation)}${mapping != null && !mapping!.isMapped ? ' · not linked' : ''}',
                  style: TextStyle(color: mapping != null && !mapping!.isMapped ? p.amber : p.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (id != null) LinkText('Progress', onTap: () => openExerciseProgress(ref, context, id)),
        ],
      ),
    );
  }
}

// ---------------- Mastery ----------------

class _MasteryCard extends ConsumerWidget {
  const _MasteryCard({required this.skill, required this.kb, required this.snapshot});

  final SkillDef skill;
  final KnowledgeBase kb;
  final SkillSnapshot? snapshot;

  static const _titles = {
    'first_achievement': 'First achievement',
    'proficiency': 'Proficiency',
    'mastery': 'Mastery',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final ms = snapshot?.assessment.milestones;
    return TitledCard(
      title: 'Milestones',
      children: [
        const MutedText('A first achievement is not mastery. Mastery needs repeats across separate days and your own technique confirmation.', size: 13),
        const SizedBox(height: 8),
        for (final key in _titles.keys)
          _row(context, ref, p, key, ms?[key], skill),
      ],
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, AppPalette p, String key, MilestoneState? m, SkillDef skill) {
    final stageKey = key == 'first_achievement'
        ? skill.firstAchievement.stageKey
        : key == 'proficiency'
            ? skill.proficiency.stageKey
            : skill.mastery.stageKey;
    String state;
    StageTone tone;
    if (m == null) {
      state = 'Not assessed';
      tone = StageTone.none;
    } else if (m.state == 'current') {
      state = m.firstAchievedOn == null ? 'Reached' : 'Reached ${dateText(m.firstAchievedOn!)}';
      tone = StageTone.verified;
    } else if (m.state == 'historical_only') {
      state = 'Reached before, not in recent workouts';
      tone = StageTone.implied;
    } else {
      state = 'Not reached yet';
      tone = StageTone.none;
    }
    final needsTechnique = key == 'mastery' && m != null && m.techniqueConfirmed == false;
    final repeats = m?.datesRequired != null ? ' · ${m!.datesCurrent ?? 0} of ${m.datesRequired} days' : '';
    final badge = tone == StageTone.verified
        ? 'Reached'
        : tone == StageTone.implied
            ? 'Reached before'
            : 'Not yet';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(_titles[key]!, style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700))),
              const SizedBox(width: 8),
              Flexible(child: ToneBadge(tone, label: badge)),
            ],
          ),
          Text('${stageName(skill, stageKey)}$repeats', style: TextStyle(color: p.muted, fontSize: 13)),
          Text(state, style: TextStyle(color: p.muted, fontSize: 13)),
          if (needsTechnique && snapshot!.activation.isActive) ...[
            const SizedBox(height: 4),
            LinkText('Confirm technique', onTap: () => _confirmTechnique(context, ref)),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmTechnique(BuildContext context, WidgetRef ref) async {
    final cp = [
      for (final k in skill.mastery.checkpoints)
        if (skill.checkpoint(k) != null && skill.checkpoint(k)!.evidence != EvidenceKind.logged) skill.checkpoint(k)!,
    ].firstOrNull;
    if (cp == null) return;
    final res = snapshot?.assessment.stages
        .expand((s) => s.checkpoints)
        .where((c) => c.key == cp.key)
        .firstOrNull;
    await showCheckpointSheet(context, skill: skill, kb: kb, checkpoint: cp, result: res, snapshot: snapshot);
  }
}

// ---------------- Readiness and related skills ----------------

class _Readiness extends StatelessWidget {
  const _Readiness({required this.skill, required this.kb, required this.snapshot});

  final SkillDef skill;
  final KnowledgeBase kb;
  final SkillSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Before you push on',
      children: [
        for (final r in skill.readiness) ...[
          InfoLine(r.advisoryText),
          if (snapshot != null && snapshot!.activation.isActive && skill.checkpoint(r.checkpointKey) != null)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: LinkText(
                snapshot!.assessment.readiness.where((s) => s.checkpointKey == r.checkpointKey).firstOrNull?.state == 'attested'
                    ? 'Confirmed by you'
                    : 'Review and confirm',
                onTap: () => showCheckpointSheet(
                  context,
                  skill: skill,
                  kb: kb,
                  checkpoint: skill.checkpoint(r.checkpointKey)!,
                  result: snapshot!.assessment.stages.expand((s) => s.checkpoints).where((c) => c.key == r.checkpointKey).firstOrNull,
                  snapshot: snapshot,
                ),
              ),
            ),
        ],
        const InfoLine('This is advice, not a medical or safety clearance.'),
      ],
    );
  }
}

class _Related extends StatelessWidget {
  const _Related({required this.skill, required this.kb});

  final SkillDef skill;
  final KnowledgeBase kb;

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Related skills',
      children: [
        for (final d in skill.dependencies)
          InfoLine(
            '${kb.skill(d.skillKey)?.name ?? humanize(d.skillKey)}: ${d.kind == 'requires' ? 'builds on it' : d.kind == 'supports' ? 'supports it' : 'shares exercises with it'}'
            '${d.stageKey != null ? ' (from ${stageName(kb.skill(d.skillKey) ?? skill, d.stageKey)})' : ''}',
          ),
      ],
    );
  }
}
