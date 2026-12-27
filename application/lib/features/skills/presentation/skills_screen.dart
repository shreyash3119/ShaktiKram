import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/section_widgets.dart';
import '../data/skill_models.dart';
import '../data/skills_providers.dart';
import '../engine/skills_engine.dart';
import 'skills_format.dart';
import 'skills_recommendation_flow.dart';
import 'skills_widgets.dart';

/// Skills overview (approved A+C layout): summary, active skill cards, one consolidated recommendations section and
/// the achievements entry. Everything comes from the Skills providers; nothing is calculated here.
class SkillsScreen extends ConsumerWidget {
  const SkillsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activations = ref.watch(skillActivationsProvider);
    return ScreenFrame(
      title: 'Skills',
      subtitle: 'Stages, checkpoints & workout-based progress',
      trailing: HeaderIconButton(
        icon: Icons.history_rounded,
        tooltip: 'Achievement history',
        onTap: () => context.push(AppRoutes.skillsAchievements),
      ),
      children: [
        const OfflineNote(),
        AsyncBody(
          value: activations,
          onRetry: () => ref.invalidate(skillActivationsProvider),
          builder: (list) => list.isEmpty ? const _EmptyStart() : _Overview(activations: list),
        ),
      ],
    );
  }
}

class _EmptyStart extends StatelessWidget {
  const _EmptyStart();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('No skills started', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const MutedText(
                'Pick a skill to follow. Starting one places you using the workouts you have already logged, so you do not begin at stage 1 unless your history says so.',
              ),
              const SizedBox(height: 16),
              AppButton.primary('Explore skills', onPressed: () => context.push(AppRoutes.skillsLibrary)),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.gap),
        const SkillsDisclaimer(),
      ],
    );
  }
}

class _Overview extends ConsumerWidget {
  const _Overview({required this.activations});

  final List<SkillActivation> activations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snaps = ref.watch(trackedSkillSnapshotsProvider);
    final paused = [for (final a in activations) if (a.isPaused) a];
    final kb = ref.watch(skillsKnowledgeBaseProvider).valueOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AsyncBody(
          value: snaps,
          onRetry: () => ref.invalidate(trackedSkillSnapshotsProvider),
          builder: (list) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Summary(snapshots: list, activations: activations),
              const SizedBox(height: AppTheme.gap),
              SectionHeader('Active skills', link: '+ Explore', onLink: () => context.push(AppRoutes.skillsLibrary)),
              const SizedBox(height: 12),
              if (list.isEmpty)
                const AppCard(child: MutedText('Nothing is being tracked right now. Resume a paused skill or explore others.')),
              for (final s in list) ...[
                SkillCard(snapshot: s),
                const SizedBox(height: 12),
              ],
              if (paused.isNotEmpty && kb != null) ...[
                const SizedBox(height: 4),
                const GroupLabel('Paused'),
                AppCard(
                  child: RowList([
                    for (final a in paused)
                      RowItem(
                        title: kb.skill(a.skillKey)?.name ?? humanize(a.skillKey),
                        subtitle: 'Paused. Not evaluated or notified.',
                        chevron: true,
                        onTap: () => context.push(AppRoutes.skillDetail(a.skillKey)),
                      ),
                  ]),
                ),
              ],
              const SizedBox(height: AppTheme.gap),
              _RecommendationsSection(snapshots: list),
              const SizedBox(height: AppTheme.gap),
              _AchievementsEntry(),
              const SizedBox(height: AppTheme.gap),
              const SkillsDisclaimer(),
            ],
          ),
        ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.snapshots, required this.activations});

  final List<SkillSnapshot> snapshots;
  final List<SkillActivation> activations;

  @override
  Widget build(BuildContext context) {
    // Verified stages only: implied and self-confirmed stages are never counted as cleared.
    var verified = 0;
    for (final s in snapshots) {
      for (final r in s.assessment.stages) {
        if (toneOf(r) == StageTone.verified) verified++;
      }
    }
    final mastered = snapshots.where((s) => s.activation.isMastered || s.assessment.mastered).length;
    final active = activations.where((a) => a.isActive).length;
    return AppCard(
      child: Row(
        children: [
          Expanded(child: StatBlock('$active', 'Active skills')),
          Expanded(child: StatBlock('$verified', 'Verified stages')),
          Expanded(child: StatBlock('$mastered', 'Mastered')),
        ],
      ),
    );
  }
}

/// One tracked skill: name, practising stage, numbered segments and the next checkpoints.
class SkillCard extends StatelessWidget {
  const SkillCard({super.key, required this.snapshot});

  final SkillSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final skill = snapshot.skill;
    final a = snapshot.assessment;
    final placed = hasPlacement(a);
    final stage = skill.stage(a.estimatedStageKey);
    final verifiedCount = [for (final r in a.stages) if (toneOf(r) == StageTone.verified) r].length;
    final result = a.stages.where((r) => r.key == a.estimatedStageKey).firstOrNull;
    final checks = stage == null ? <CheckpointDef>[] : advanceCheckpoints(stage);
    final metCount = result == null
        ? 0
        : [for (final c in checks) if (result.checkpoints.where((r) => r.key == c.key).firstOrNull?.satisfied ?? false) c].length;
    final mastered = snapshot.activation.isMastered || a.mastered;

    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      onTap: () => context.push(AppRoutes.skillDetail(skill.key)),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(AppTheme.radius)),
                  child: Icon(Icons.workspace_premium_rounded, color: p.link),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(skill.name, style: TextStyle(color: p.text, fontSize: 19, fontWeight: FontWeight.w800)),
                      Text(
                        mastered ? 'Mastered' : '${skill.stages.length} stages',
                        style: TextStyle(color: p.muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.muted),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    placed ? 'Practising: ${stageName(skill, a.estimatedStageKey)}' : 'Not assessed yet',
                    style: TextStyle(color: p.link, fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '$verifiedCount of ${skill.stages.length} verified',
                    textAlign: TextAlign.end,
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            StageSegments(skill: skill, assessment: a),
            if (placed && stage != null) ...[
              const SizedBox(height: 10),
              Divider(color: p.divider, height: 1),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Checkpoints for ${stage.name}',
                      style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('$metCount/${checks.length} met', style: TextStyle(color: p.amber, fontSize: 14, fontWeight: FontWeight.w600)),
                ],
              ),
            ] else if (!placed) ...[
              const SizedBox(height: 10),
              const MutedText('No logged evidence yet. Train the linked exercises and this updates by itself.', size: 13),
            ],
            if (snapshot.unmappedKeys.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${snapshot.unmappedKeys.length} exercises not linked yet',
                style: TextStyle(color: p.amber, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecommendationsSection extends ConsumerWidget {
  const _RecommendationsSection({required this.snapshots});

  final List<SkillSnapshot> snapshots;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final recs = ref.watch(skillRecommendationsProvider);
    final kb = ref.watch(skillsKnowledgeBaseProvider).valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Training recommendations',
          link: snapshots.isEmpty ? null : 'View all ›',
          onLink: () => context.push(AppRoutes.skillsRecommendations),
        ),
        const SizedBox(height: 12),
        if (snapshots.isEmpty)
          const AppCard(child: MutedText('Recommendations appear once a skill is active.'))
        else
          recs.when(
            loading: () => const AppCard(child: MutedText('Checking your split...')),
            error: (e, _) => AppCard(
              child: Row(
                children: [
                  Expanded(child: Text('Recommendations are unavailable right now.', style: TextStyle(color: p.text))),
                  LinkText('Retry', onTap: () => ref.invalidate(skillRecommendationsProvider)),
                ],
              ),
            ),
            data: (r) {
              final rows = [
                ...r.cards,
                ...r.informational.where((i) => i.kind == 'continue'),
              ].take(4).toList();
              if (rows.isEmpty || kb == null) {
                return const AppCard(child: MutedText('No recommendations right now. Your split already covers your skills.'));
              }
              return AppCard(
                child: RowListSpaced([
                  for (final i in rows) RecommendationTile(item: i, kb: kb, snapshots: snapshots),
                ]),
              );
            },
          ),
      ],
    );
  }
}

/// Rows with dividers and no extra padding (the tiles carry their own).
class RowListSpaced extends StatelessWidget {
  const RowListSpaced(this.rows, {super.key});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final out = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) out.add(Divider(height: 1, thickness: 1, color: p.divider));
      out.add(rows[i]);
    }
    return Column(children: out);
  }
}

class _AchievementsEntry extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      onTap: () => context.push(AppRoutes.skillsAchievements),
      child: Container(
        padding: const EdgeInsets.all(AppTheme.cardPadding),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          border: Border.all(color: p.divider),
        ),
        child: Row(
          children: [
            Icon(Icons.emoji_events_rounded, color: p.amber, size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Skill achievements', style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w800)),
                  const MutedText('View your milestones and mastery history', size: 13),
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
