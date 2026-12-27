import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../intelligence/data/intelligence_composer_providers.dart';
import '../../intelligence/data/intelligence_providers.dart';
import '../../intelligence/engine/m1_strength/m1_formulas.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../data/progress_local.dart';
import '../data/progress_math.dart';
import '../data/progress_providers.dart';
import 'progress_charts.dart';

String signed(double v, {int digits = 1}) => '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(digits)}';

Color liftColor(BuildContext context, LiftStatus s) {
  final p = context.pal;
  return switch (s) {
    LiftStatus.gaining => p.green,
    LiftStatus.holding => p.amber,
    LiftStatus.slipping => p.red,
  };
}

String liftLabel(LiftStatus s) => switch (s) {
  LiftStatus.gaining => 'Gaining',
  LiftStatus.holding => 'Holding',
  LiftStatus.slipping => 'Slipping',
};

class PillBadge extends StatelessWidget {
  const PillBadge(this.text, this.color, {super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
    child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
  );
}

/// Overview: how strength changed over 30 days, how balanced the muscles are, and whether the weight goal is on pace.
class ProgressOverview extends ConsumerWidget {
  const ProgressOverview({super.key, required this.onOpenTab});
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      StrengthChangeCard(onOpenStrength: () => onOpenTab(1)),
      const SizedBox(height: AppTheme.gap),
      MuscleBalanceCard(onOpen: () => onOpenTab(3)),
      const SizedBox(height: AppTheme.gap),
      GoalPaceCard(onOpen: () => onOpenTab(4)),
      const IntelligenceObservationsCard(
        screen: IntelligenceScreen.progressOverview,
        title: 'Intelligence overview',
      ),
    ],
  );
}

class StrengthChangeCard extends ConsumerWidget {
  const StrengthChangeCard({super.key, required this.onOpenStrength});
  final VoidCallback onOpenStrength;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final allowM1Trend = ref.watch(
      intelligenceDirectOutputAllowedProvider((
        modelId: 'm1',
        outputId: 'f11_theil_sen_trend',
      )),
    );
    final tracked = ref.watch(trackedLiftsProvider).valueOrNull ?? const <String>[];
    final names = ref.watch(exerciseNamesProvider);

    Widget header() => Row(
      children: [
        Expanded(
          child: Text(
            allowM1Trend
                ? 'STRENGTH TREND · 90 DAYS (M1)'
                : 'STRENGTH CHANGE · 30 DAYS',
            style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8),
          ),
        ),
        TextButton(
          key: const Key('edit-lifts'),
          onPressed: () => showEditLifts(context, ref),
          child: Text('Edit lifts · ${tracked.length}'),
        ),
      ],
    );

    if (allowM1Trend) {
      final focusId = tracked.isEmpty ? null : tracked.first;
      final now = DateTime.now().toUtc();
      final anchor = DateTime.utc(now.year, now.month, now.day, 23, 59, 59);
      final results = focusId == null
          ? null
          : ref.watch(
              intelligenceM1ResultsProvider((
                exerciseId: focusId,
                formula: E1rmFormula.epley,
                asOfUtc: anchor,
              )),
            ).valueOrNull;
      final trend = results
          ?.where((r) => r.outputId == 'f11_theil_sen_trend')
          .firstOrNull;
      final slope = trend?.value is num ? (trend!.value as num).toDouble() : null;
      return AppCard(
        key: const Key('strength-change'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            if (trend == null || slope == null)
              const MutedText(
                'Insufficient eligible history for a 90-day Theil–Sen trend (needs 4+ sessions spanning 21+ days).',
              )
            else ...[
              Row(
                children: [
                  Text(
                    '${signed(slope, digits: 2)}% / mo',
                    key: const Key('strength-median'),
                    style: TextStyle(color: slope >= 0 ? p.green : p.amber, fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 10),
                  PillBadge(trend.availabilityStatus.wire, p.muted),
                ],
              ),
              Text(
                '${names[focusId] ?? 'Tracked lift'} · Epley display formula',
                style: TextStyle(color: p.muted, fontSize: 13),
              ),
            ],
          ],
        ),
      );
    }

    final change = ref.watch(strengthChangeProvider).valueOrNull;
    final rolling = ref.watch(rollingMedianProvider).valueOrNull ?? const <double?>[];
    final median = change?.median;

    if (median == null) {
      return AppCard(
        key: const Key('strength-change'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(),
            const MutedText('Log a lift in at least two workouts within 30 days to see how your strength is changing.'),
          ],
        ),
      );
    }

    final status = liftStatus(median);
    final color = liftColor(context, status);
    // Momentum: the rolling median now against 4 weeks earlier.
    String? momentumText;
    Color? momentumColor;
    if (rolling.length == 12 && rolling[11] != null && rolling[7] != null) {
      final d = rolling[11]! - rolling[7]!;
      if (d < 0) {
        momentumText = 'Slowing · ${d.abs().toStringAsFixed(1)} points lower than 4 weeks ago';
        momentumColor = p.amber;
      } else {
        momentumText = 'Building · ${d.toStringAsFixed(1)} points higher than 4 weeks ago';
        momentumColor = p.green;
      }
    }
    return AppCard(
      key: const Key('strength-change'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '${signed(median)}%',
                key: const Key('strength-median'),
                style: TextStyle(color: color, fontSize: 32, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 10),
              PillBadge(liftLabel(status), color),
              if (momentumText != null) ...[
                const SizedBox(width: 6),
                PillBadge(momentumText.split(' · ').first, momentumColor!),
              ],
            ],
          ),
          Text('Median of ${change!.lifts.length} lifts', style: TextStyle(color: p.muted, fontSize: 13)),
          if (momentumText != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                momentumText.split(' · ').last,
                key: const Key('strength-momentum'),
                style: TextStyle(color: p.muted, fontSize: 13),
              ),
            ),
          const SizedBox(height: 8),
          Sparkline(values: rolling, color: color),
          const SizedBox(height: 6),
          for (final l in change.lifts)
            InkWell(
              key: Key('lift-${l.exerciseId}'),
              onTap: () {
                ref.read(strengthFocusProvider.notifier).state = l.exerciseId;
                onOpenStrength();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: liftColor(context, l.status), shape: BoxShape.circle)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        names[l.exerciseId] ?? 'Exercise',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${signed(l.pct)}%',
                      style: TextStyle(color: liftColor(context, l.status), fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Choose which lifts the card follows (kept on this phone).
Future<void> showEditLifts(BuildContext context, WidgetRef ref) {
  final ids = ref.read(loggedExercisesProvider).valueOrNull ?? const <String>[];
  final names = ref.read(exerciseNamesProvider);
  final chosen = {...?ref.read(trackedLiftsProvider).valueOrNull};
  return showEditorSheet<void>(
    context,
    title: 'Lifts to follow',
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MutedText('Only lifts logged in at least two workouts can be followed.'),
          const SizedBox(height: 8),
          if (ids.isEmpty) const MutedText('Nothing to follow yet.'),
          for (final id in ids)
            CheckboxListTile(
              key: Key('track-$id'),
              contentPadding: EdgeInsets.zero,
              value: chosen.contains(id),
              title: Text(names[id] ?? 'Exercise'),
              onChanged: (v) => set(() => v == true ? chosen.add(id) : chosen.remove(id)),
            ),
          const SizedBox(height: 12),
          AppButton(
            'Save',
            key: const Key('track-save'),
            kind: ButtonKind.primary,
            onPressed: () {
              ref.read(trackedLiftsSettingProvider.notifier).set([for (final i in ids) if (chosen.contains(i)) i]);
              Navigator.of(ctx).pop();
            },
          ),
        ],
      ),
    ),
  );
}

class MuscleBalanceCard extends ConsumerWidget {
  const MuscleBalanceCard({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final rows = ref.watch(muscleRowsProvider).valueOrNull;
    final regions = rows == null ? const <({String label, double percent})>[] : regionPercents(rows);
    final any = rows?.any((r) => r.effective > 0) ?? false;
    final lowest = regions.isEmpty ? null : (List.of(regions)..sort((a, b) => a.percent.compareTo(b.percent))).first;
    return AppCard(
      key: const Key('muscle-balance'),
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MUSCLE BALANCE · 4 WEEKS',
              style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8),
            ),
            const SizedBox(height: 8),
            if (!any)
              const MutedText('Log a few workouts to see which regions you train.')
            else ...[
              RegionRadar(labels: [for (final r in regions) r.label], percents: [for (final r in regions) r.percent]),
              if (lowest != null)
                Text(
                  'Furthest from target: ${lowest.label} (${lowest.percent.round()}%)',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class GoalPaceCard extends ConsumerWidget {
  const GoalPaceCard({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final g = ref.watch(weightGoalProvider).valueOrNull;
    return AppCard(
      key: const Key('goal-pace'),
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'GOAL PROGRESS',
              style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8),
            ),
            const SizedBox(height: 8),
            if (g == null)
              const MutedText('Set a weight goal with a target date in Goals to follow your pace.')
            else ...[
              Text(g.goal.title, style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              _PaceBar(progress: g.progress, elapsed: g.elapsed),
              const SizedBox(height: 8),
              Text(
                '${g.current.toStringAsFixed(1)} kg now · target ${g.target.toStringAsFixed(1)} kg',
                style: TextStyle(color: p.muted, fontSize: 13),
              ),
              if (g.goal.targetDate != null)
                Text(
                  g.aheadKg.abs() < 0.05
                      ? 'On pace'
                      : '${g.aheadKg.abs().toStringAsFixed(1)} kg ${g.aheadKg > 0 ? 'ahead of' : 'behind'} pace',
                  key: const Key('goal-pace-text'),
                  style: TextStyle(color: g.aheadKg >= -0.05 ? p.green : p.amber, fontSize: 13, fontWeight: FontWeight.w700),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Distance covered (filled bar) against the share of the time used (marker).
class _PaceBar extends StatelessWidget {
  const _PaceBar({required this.progress, required this.elapsed});
  final double progress;
  final double elapsed;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return LayoutBuilder(
      builder: (context, c) => SizedBox(
        height: 14,
        child: Stack(
          children: [
            Container(decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(7))),
            Container(
              width: c.maxWidth * progress.clamp(0.0, 1.0),
              decoration: BoxDecoration(color: p.link, borderRadius: BorderRadius.circular(7)),
            ),
            Positioned(
              left: (c.maxWidth * elapsed.clamp(0.0, 1.0) - 1).clamp(0.0, c.maxWidth - 2),
              top: 0,
              bottom: 0,
              child: Container(width: 2, color: p.text),
            ),
          ],
        ),
      ),
    );
  }
}
