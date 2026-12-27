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
import 'skill_assets.dart';
import 'skills_format.dart';
import 'skills_widgets.dart';

enum _Filter { all, active, notStarted, paused }

/// Every skill in the knowledge base, searchable and filterable. Skills can be explored without starting them.
class SkillsLibraryScreen extends ConsumerStatefulWidget {
  const SkillsLibraryScreen({super.key});

  @override
  ConsumerState<SkillsLibraryScreen> createState() => _SkillsLibraryScreenState();
}

class _SkillsLibraryScreenState extends ConsumerState<SkillsLibraryScreen> {
  String _query = '';
  _Filter _filter = _Filter.all;

  static const _labels = ['All', 'Active', 'Not started', 'Paused'];

  bool _matches(SkillDef s) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return s.name.toLowerCase().contains(q) ||
        s.summary.toLowerCase().contains(q) ||
        s.aliases.any((a) => a.toLowerCase().contains(q)) ||
        s.stages.any((st) => st.name.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final skills = ref.watch(availableSkillsProvider);
    final activations = ref.watch(skillActivationHistoryProvider).valueOrNull ?? const <SkillActivation>[];
    final live = {for (final a in activations) if (!a.isStopped) a.skillKey: a};

    return ScreenFrame(
      title: 'Explore skills',
      subtitle: 'Browse requirements and stages without starting anything',
      leading: const SkillsBack(),
      children: [
        FieldBox(
          hint: 'Search skills, stages or aliases',
          textAlign: TextAlign.start,
          onChanged: (v) => setState(() => _query = v),
        ),
        PillTabs(
          labels: _labels,
          layout: PillLayout.scroll,
          index: _filter.index,
          onChanged: (i) => setState(() => _filter = _Filter.values[i]),
        ),
        AsyncBody(
          value: skills,
          onRetry: () => ref.invalidate(availableSkillsProvider),
          builder: (all) {
            final shown = [
              for (final s in all)
                if (_matches(s) && _passes(live[s.key])) s,
            ];
            if (shown.isEmpty) {
              return AppCard(
                child: MutedText(all.isEmpty ? 'No skills are available in this version of the app.' : 'No skills match.'),
              );
            }
            return Column(
              children: [
                for (final s in shown) ...[
                  _LibraryCard(skill: s, activation: live[s.key]),
                  const SizedBox(height: 12),
                ],
              ],
            );
          },
        ),
        const SkillsDisclaimer(),
      ],
    );
  }

  bool _passes(SkillActivation? a) {
    switch (_filter) {
      case _Filter.all:
        return true;
      case _Filter.active:
        return a != null && a.isTracked;
      case _Filter.notStarted:
        return a == null;
      case _Filter.paused:
        return a != null && a.isPaused;
    }
  }
}

class _LibraryCard extends StatelessWidget {
  const _LibraryCard({required this.skill, required this.activation});

  final SkillDef skill;
  final SkillActivation? activation;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final a = activation;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      onTap: () => context.push(AppRoutes.skillDetail(skill.key)),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SkillIconTile(skill.key),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(skill.name, style: TextStyle(color: p.text, fontSize: 19, fontWeight: FontWeight.w800)),
                ),
                if (a != null) StatusPill(skillStatusLabel(a.status), color: a.isPaused ? p.amber : p.green),
              ],
            ),
            const SizedBox(height: 6),
            Text(skill.summary, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 14)),
            const SizedBox(height: 10),
            Text(
              '${skill.stages.length} stages · ${skill.stages.fold<int>(0, (n, s) => n + advanceCheckpoints(s).length)} advance checkpoints',
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
