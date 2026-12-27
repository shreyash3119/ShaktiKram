import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/sync/sync_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../training/presentation/training_format.dart' show dateText;
import '../data/skill_models.dart';
import '../data/skills_providers.dart';
import 'skills_format.dart';
import 'skills_widgets.dart';

/// One milestone from the append-only event log, with the skill it belongs to.
class MilestoneRow {
  const MilestoneRow({required this.event, required this.skillKey});

  final SkillEvent event;
  final String skillKey;

  bool get silent => event.payload['silent'] == true;
  String get kind => (event.payload['milestone_kind'] as String?) ?? '';
}

/// Milestones across every activation (including stopped ones), newest first.
final skillMilestoneHistoryProvider = FutureProvider<List<MilestoneRow>>((ref) async {
  ref.watch(dataRevisionProvider);
  final activations = await ref.watch(skillActivationHistoryProvider.future);
  final repo = ref.watch(skillsRepositoryProvider);
  final rows = <MilestoneRow>[];
  for (final a in activations) {
    for (final e in await repo.eventsFor(a.id)) {
      if (e.kind == 'milestone') rows.add(MilestoneRow(event: e, skillKey: a.skillKey));
    }
  }
  rows.sort((x, y) {
    final byDate = y.event.localDate.compareTo(x.event.localDate);
    return byDate != 0 ? byDate : y.event.occurredAt.compareTo(x.event.occurredAt);
  });
  return rows;
});

/// Milestone history (not raw exercise analytics: charts live in Progress).
class SkillAchievementsScreen extends ConsumerWidget {
  const SkillAchievementsScreen({super.key});

  static IconData _icon(String kind) {
    switch (kind) {
      case 'mastery':
        return Icons.emoji_events_rounded;
      case 'proficiency':
        return Icons.military_tech_rounded;
      case 'stage_reached':
        return Icons.stairs_rounded;
      case 'maintenance_lapse':
        return Icons.update_rounded;
      default:
        return Icons.flag_rounded;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(skillMilestoneHistoryProvider);
    final kb = ref.watch(skillsKnowledgeBaseProvider).valueOrNull;
    final p = context.pal;
    return ScreenFrame(
      title: 'Achievements',
      subtitle: 'Milestones and mastery history',
      leading: const SkillsBack(),
      children: [
        AsyncBody(
          value: history,
          onRetry: () => ref.invalidate(skillMilestoneHistoryProvider),
          builder: (rows) {
            if (rows.isEmpty) {
              return const AppCard(
                child: MutedText('No milestones yet. They appear here as your logged workouts reach stages, proficiency and mastery.'),
              );
            }
            return AppCard(
              child: RowList([
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(_icon(r.kind), color: p.amber, size: 26),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (r.event.payload['title'] as String?) ?? humanize(r.kind.isEmpty ? 'milestone' : r.kind),
                                style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${kb?.skill(r.skillKey)?.name ?? humanize(r.skillKey)} · ${dateText(r.event.localDate)}',
                                style: TextStyle(color: p.muted, fontSize: 13),
                              ),
                              if (r.silent)
                                Text('Already reached when you started tracking', style: TextStyle(color: p.muted, fontSize: 12)),
                              if (!r.silent && (r.event.payload['body'] as String?)?.isNotEmpty == true)
                                Text(r.event.payload['body'] as String, style: TextStyle(color: p.muted, fontSize: 13)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ]),
            );
          },
        ),
      ],
    );
  }
}
