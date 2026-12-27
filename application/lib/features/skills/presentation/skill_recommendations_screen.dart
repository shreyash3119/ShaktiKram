import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/section_widgets.dart';
import '../data/skill_models.dart';
import '../data/skills_providers.dart';
import 'skills_format.dart';
import 'skills_recommendation_flow.dart';
import 'skills_screen.dart' show RowListSpaced;
import 'skills_widgets.dart';

/// All consolidated recommendations: actionable cards, items already in the split, notes and anything deferred by
/// the card limit. The engine decides what appears and in which order; this only shows it.
class SkillRecommendationsScreen extends ConsumerWidget {
  const SkillRecommendationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recs = ref.watch(skillRecommendationsProvider);
    final snaps = ref.watch(trackedSkillSnapshotsProvider).valueOrNull ?? const <SkillSnapshot>[];
    final kb = ref.watch(skillsKnowledgeBaseProvider).valueOrNull;
    return ScreenFrame(
      title: 'Recommendations',
      subtitle: 'Nothing changes until you review and confirm',
      leading: const SkillsBack(),
      children: [
        const OfflineNote(),
        AsyncBody(
          value: recs,
          onRetry: () => ref.invalidate(skillRecommendationsProvider),
          builder: (r) {
            if (snaps.isEmpty) {
              return const AppCard(child: MutedText('Start a skill to get recommendations for your split.'));
            }
            if (kb == null) return const SizedBox.shrink();
            final continues = r.informational.where((i) => i.kind == 'continue').toList();
            final whyNot = r.informational.where((i) => i.kind == 'note' && i.reasonCode == 'PROTECTED_BY_OTHER_SKILL').toList();
            final notes = r.informational.where((i) => i.kind == 'note' && i.reasonCode != 'PROTECTED_BY_OTHER_SKILL').toList();
            final empty = r.cards.isEmpty && continues.isEmpty && notes.isEmpty;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (r.cards.isNotEmpty) ...[
                  const GroupLabel('Suggested changes'),
                  AppCard(
                    child: RowListSpaced([
                      for (final c in r.cards) RecommendationTile(item: c, kb: kb, snapshots: snaps, dismissible: true),
                    ]),
                  ),
                ],
                if (r.deferred.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: MutedText('${r.deferred.length} more suggestion${r.deferred.length == 1 ? ' is' : 's are'} waiting until these are dealt with.', size: 13),
                  ),
                if (continues.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const GroupLabel('Already in your split'),
                  AppCard(
                    child: RowListSpaced([
                      for (final c in continues) RecommendationTile(item: c, kb: kb, snapshots: snaps),
                    ]),
                  ),
                ],
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const GroupLabel('Notes'),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final n in notes)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: InfoLine('${exerciseName(kb, n.exerciseKey)}: ${n.text.isEmpty ? reasonText(n.reasonCode) : n.text}'),
                          ),
                      ],
                    ),
                  ),
                ],
                if (whyNot.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  AppCard(
                    child: Theme(
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text('Why not (${whyNot.length})', style: TextStyle(color: context.pal.text, fontWeight: FontWeight.w700)),
                        children: [
                          for (final n in whyNot)
                            InfoLine('${exerciseName(kb, n.exerciseKey)} stays as it is because another skill relies on it (${skillNamesOf(kb, n)}).'),
                        ],
                      ),
                    ),
                  ),
                ],
                if (empty && whyNot.isEmpty)
                  const AppCard(child: MutedText('No recommendations right now. Your split already covers your skills.')),
                const SizedBox(height: 16),
                const SkillsDisclaimer(),
              ],
            );
          },
        ),
      ],
    );
  }
}
