import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../../training/presentation/training_format.dart';
import '../data/progress_local.dart';
import '../data/progress_math.dart';
import 'progress_charts.dart';
import 'progress_overview.dart' show PillBadge;

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The weight goal drawn as a path: the 7-day average so far, a dashed projection at your recent pace with a cone for
/// a slower and a faster pace, and the target line.
class GoalTrajectoryCard extends ConsumerWidget {
  const GoalTrajectoryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final g = ref.watch(weightGoalProvider).valueOrNull;
    final points = ref.watch(weightPointsProvider).valueOrNull ?? const <WeightPoint>[];
    if (g == null || points.length < 2) {
      return const AppCard(
        key: Key('goal-trajectory'),
        child: MutedText('Set a weight goal and log your weight to see where you are heading.'),
      );
    }
    final trend = trend7(points);
    final d0 = trend.first.at;
    double day(DateTime t) => t.difference(d0).inHours / 24;
    final now = trend.last;
    final rate = weeklyRate(points); // kg per week, or null before 2 weeks of data

    ({List<Offset> mid, List<Offset> lo, List<Offset> hi})? projection;
    String forecast = 'Log two weeks of weight to see a projection.';
    Color forecastColor = p.muted;
    if (rate != null && rate.abs() > 0.01) {
      final toGo = g.target - now.kg;
      final weeks = toGo / rate; // negative: moving away from the target
      if (weeks > 0) {
        final capped = weeks.clamp(0.0, 52.0);
        final x1 = day(now.at) + capped * 7;
        final slow = rate * 0.7, fast = rate * 1.3;
        Offset at(double perWeek) {
          final w = (toGo / perWeek).clamp(0.0, 52.0);
          return Offset(day(now.at) + w * 7, now.kg + perWeek * w);
        }
        projection = (
          mid: [Offset(x1, now.kg + rate * capped)],
          lo: [at(slow)],
          hi: [at(fast)],
        );
        final arrive = now.at.add(Duration(days: (weeks * 7).round()));
        forecast = 'At ${rate.toStringAsFixed(2)} kg/week you reach ${g.target.toStringAsFixed(1)} kg around ${dateText(_ymd(arrive))}.';
        if (g.goal.targetDate != null) {
          final late = arrive.difference(DateTime.parse(g.goal.targetDate!)).inDays;
          forecast += late > 3 ? ' That is $late days after your target date.' : (late < -3 ? ' That is ${-late} days early.' : ' That is on schedule.');
          forecastColor = late > 3 ? p.amber : p.green;
        }
      } else {
        forecast = 'Your weight is moving away from the target at ${rate.abs().toStringAsFixed(2)} kg/week.';
        forecastColor = p.amber;
      }
    }

    return AppCard(
      key: const Key('goal-trajectory'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(g.goal.title, style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w800))),
              if (g.goal.targetDate != null)
                PillBadge(
                  g.aheadKg.abs() < 0.05 ? 'On pace' : '${g.aheadKg.abs().toStringAsFixed(1)} kg ${g.aheadKg > 0 ? 'ahead' : 'behind'}',
                  g.aheadKg >= -0.05 ? p.green : p.amber,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _Stat('Start', '${g.start.toStringAsFixed(1)} kg')),
              Expanded(child: _Stat('Now', '${g.current.toStringAsFixed(1)} kg')),
              Expanded(child: _Stat('Target', '${g.target.toStringAsFixed(1)} kg')),
            ],
          ),
          const SizedBox(height: 14),
          SeriesChart(
            values: [for (final t in trend) t.kg],
            xs: [for (final t in trend) day(t.at)],
            xLabels: {0: dateText(_ymd(trend.first.at)).split(', ').last, trend.length - 1: 'Today'},
            referenceY: (y: g.target, label: 'Target ${g.target.toStringAsFixed(1)}'),
            projection: projection,
            height: 200,
          ),
          const SizedBox(height: 8),
          Text(forecast, key: const Key('goal-forecast'), style: TextStyle(color: forecastColor, fontSize: 13)),
          if (rate != null)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: MutedText('The shaded cone is a pace 30% slower to 30% faster than your last week.', size: 12),
            ),
          const IntelligenceObservationsCard(
            screen: IntelligenceScreen.progressGoals,
            title: 'Body context',
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
        Text(value, style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w800)),
      ],
    );
  }
}
