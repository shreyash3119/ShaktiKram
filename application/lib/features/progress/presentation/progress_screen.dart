import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/insights/insight_providers.dart';
import '../../../core/insights/insight_repository.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/time/local_stamp.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/insight_status.dart';
import '../../../core/widgets/meters.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../../core/widgets/tab_slider.dart';
import '../../training/presentation/training_dialogs.dart' show ModalCard;
import '../data/progress_insights.dart';
import '../data/progress_service.dart' show measuredMetrics;
import 'progress_body.dart';
import 'progress_editors.dart';
import 'progress_goals.dart';
import 'progress_muscles.dart';
import 'progress_overview.dart';
import 'progress_strength.dart';
import '../data/progress_models.dart';
import '../data/progress_providers.dart';

/// Progress section: Overview, Strength, Body, Muscles and Goals.
///
/// Two kinds of data, kept visibly apart:
///  - records the phone holds (personal records, achievements, goals, measurements) are shown straight from SQLite;
///  - values the server calculates (trends, goal progress, body-composition estimates, exposure, ratings, streak) come from
///    the insight cache, labelled with how old they are. They are never recalculated here.
class ProgressScreen extends ConsumerStatefulWidget {
  const ProgressScreen({super.key});

  @override
  ConsumerState<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends ConsumerState<ProgressScreen> {
  static const _tabs = ['Overview', 'Strength', 'Body', 'Muscles', 'Goals'];
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _takeTabRequest(initial: true);
  }

  /// Another screen (the Training exercise sheet) asks for a tab; take it once.
  void _takeTabRequest({bool initial = false}) {
    final want = ref.read(progressTabRequestProvider);
    if (want == null) return;
    if (initial) {
      _tab = want;
    } else {
      setState(() => _tab = want);
    }
    Future.microtask(
      () => ref.read(progressTabRequestProvider.notifier).state = null,
    );
  }

  void _goTo(int tab) => setState(() => _tab = tab);

  List<Widget> _content(int tab) {
    switch (tab) {
      case 1:
        return const [ProgressStrength(), _PrHistory()];
      case 2:
        return const [ProgressBody()];
      case 3:
        return const [ProgressMuscles(), _MuscleRatings(), _WeakPoints()];
      case 4:
        return const [GoalTrajectoryCard(), _GoalsTab()];
      default:
        return [ProgressOverview(onOpenTab: _goTo)];
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(progressTabRequestProvider, (_, want) {
      if (want != null) _takeTabRequest();
    });
    return ScreenFrame(
      title: 'Progress',
      subtitle: 'Worked out on this phone from your logs',
      trailing: HeaderIconButton(
        key: const Key('progress-info'),
        icon: Icons.info_outline,
        tooltip: 'About these numbers',
        onTap:
            () => showDialog<void>(
              context: context,
              builder: (_) => const _AboutDialog(),
            ),
      ),
      children: [
        UnderlineTabs(
          labels: _tabs,
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        TabSlider(
          index: _tab,
          count: _tabs.length,
          onChanged: _goTo,
          builder: (i) => TabSlider.page(_content(i)),
        ),
      ],
    );
  }
}

class _AboutDialog extends ConsumerWidget {
  const _AboutDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = localStampOf(DateTime.now()).localDate;
    return ModalCard(
      title: 'About these numbers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Records, weights and goals are kept on this phone. Trends, goal progress, exposure and ratings are calculated by the server and shown with how old they are. They are never recalculated here.\n\nNot medical advice.',
            style: TextStyle(color: p.text, fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 16),
          AppButton(
            'Refresh now',
            key: const Key('progress-refresh'),
            onPressed: () {
              for (final spec in [
                dailyBriefingSpec(today),
                exerciseTrendsSpec,
                exerciseSessionBestSpec,
                goalProgressSpec,
                goalMilestonesSpec,
                muscleExposureSpec,
                muscleRatingsSpec,
                bodyCompositionSpec,
              ]) {
                ref.read(insightProvider(spec).notifier).refresh();
              }
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}

// ---- helpers ----

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _dateText(String localDate) {
  final d = DateTime.tryParse(localDate);
  return d == null ? localDate : '${_months[d.month - 1]} ${d.day}';
}

String _kg(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _cap(String s) =>
    s.isEmpty
        ? s
        : '${s[0].toUpperCase()}${s.substring(1).replaceAll('_', ' ')}';

String _prKind(String kind) => switch (kind) {
  'max_weight' => 'Heaviest weight',
  'est_1rm' => 'Estimated 1RM',
  'best_reps_at_weight' => 'Most reps at this weight',
  'session_volume' => 'Session volume',
  'workout_volume' => 'Workout volume',
  _ => _cap(kind),
};

String _prValue(PersonalRecord r) => switch (r.kind) {
  'best_reps_at_weight' =>
    '${r.reps ?? _kg(r.value)} reps${r.weightKg == null ? '' : ' @ ${_kg(r.weightKg!)} kg'}',
  _ => '${_kg(r.value)} kg',
};

Widget _gap([double h = 12]) => SizedBox(height: h);

/// Shows the freshness line for a cached answer and refreshes it on request.
class _Status extends ConsumerWidget {
  const _Status(this.spec, this.snapshot);

  final InsightSpec spec;
  final InsightSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) => InsightStatusLine(
    snapshot: snapshot,
    onRefresh: () => ref.read(insightProvider(spec).notifier).refresh(),
  );
}

/// Shown under a card when its server answer could not be loaded or is old. Healthy answers add nothing.
class _Problem extends ConsumerWidget {
  const _Problem(this.spec, this.snapshot);

  final InsightSpec spec;
  final InsightSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final healthy =
        snapshot.hasData &&
        snapshot.error == null &&
        snapshot.freshness != InsightFreshness.stale;
    if (healthy) return const SizedBox.shrink();
    return _Status(spec, snapshot);
  }
}

// ---- Overview ----

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.text, {this.sub});

  final String text;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: TextStyle(
              color: p.text,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 6),
            Text(sub!, style: TextStyle(color: p.muted, fontSize: 16)),
          ],
        ],
      ),
    );
  }
}

class _PrHistory extends ConsumerWidget {
  const _PrHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records =
        ref.watch(personalRecordsProvider).valueOrNull ??
        const <PersonalRecord>[];
    final names = ref.watch(exerciseNamesProvider);
    final shown = records.take(3);
    return TitledCard(
      title: 'PR history',
      children: [
        if (records.isEmpty)
          const MutedText(
            'Personal records are found by the server after a workout syncs. They appear here when they arrive.',
          )
        else
          RowList([
            for (final r in shown)
              RowItem(
                title: names[r.exerciseId] ?? 'Workout',
                subtitle:
                    '${_prKind(r.kind)} · ${_dateText(r.achievedOn)}${r.previousValue == null ? '' : ' · was ${_kg(r.previousValue!)}'}',
                trailing: _prValue(r),
              ),
          ]),
      ],
    );
  }
}

class _MuscleRatings extends ConsumerWidget {
  const _MuscleRatings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratings = ref.watch(muscleRatingsProvider);
    final rated = [
      for (final r in ratings.rows)
        if (r.currentLevel != null) r,
    ]..sort((a, b) => a.muscleKey.compareTo(b.muscleKey));
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardTitle(
            'Your ratings',
            sub: 'Ratings you entered yourself. Not calculated from training.',
          ),
          if (rated.isNotEmpty) ...[
            RowList([
              for (final r in rated)
                RowItem(
                  title: _cap(r.muscleKey),
                  subtitle:
                      '${r.category == null ? '' : '${_cap(r.category!)} · '}${r.ratedOn == null ? '' : _dateText(r.ratedOn!)}',
                  trailing:
                      '${r.currentLevel}${r.previousLevel == null ? '' : ' (was ${r.previousLevel})'}',
                ),
            ]),
            _gap(12),
          ] else if (!ratings.snapshot.hasData) ...[
            const MutedText(
              'Ratings appear once they have loaded from the server.',
            ),
            _gap(12),
          ],
          AppButton.primary(
            rated.isEmpty ? 'Rate your muscles' : 'Update your ratings',
            height: 58,
            onPressed: () => showAssessmentSheet(context),
          ),
          _Problem(muscleRatingsSpec, ratings.snapshot),
        ],
      ),
    );
  }
}

class _WeakPoints extends ConsumerWidget {
  const _WeakPoints();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = localStampOf(DateTime.now()).localDate;
    final briefing = ref.watch(dailyBriefingProvider(today));
    final weak = briefing.briefing?.weakPoints ?? const <BriefingWeakPoint>[];
    final exposure = ref.watch(muscleExposureProvider);
    final ratings = ref.watch(muscleRatingsProvider);
    final cutoff = DateTime.now().subtract(const Duration(days: 28));
    final hasSets = exposure.rows.any(
      (e) =>
          e.directSets > 0 &&
          (DateTime.tryParse(e.weekStart) ?? DateTime(2000)).isAfter(cutoff),
    );
    final hasRatings = ratings.rows.any((r) => r.currentLevel != null);
    final String empty;
    if (!briefing.snapshot.hasData) {
      empty = 'Suggestions appear once the daily briefing has loaded.';
    } else if (!hasSets && !hasRatings) {
      empty =
          'Log workouts with sets, or rate your muscles, to get suggestions.';
    } else {
      empty = 'No low-exposure muscles detected from the data you have.';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle('Muscles with little direct work'),
            if (weak.isEmpty)
              NoteRow(empty)
            else ...[
              RowList([
                for (final w in weak)
                  RowItem(
                    title: _cap(w.muscleKey),
                    subtitle:
                        '${w.directSets28d} direct sets in 4 weeks${w.suggestions.isEmpty ? '' : ' · e.g. ${w.suggestions.join(', ')}'}',
                  ),
              ]),
              _gap(10),
              const MutedText(
                'Suggestions to consider within your split and recovery, not instructions.',
                size: 14,
              ),
            ],
            _Problem(dailyBriefingSpec(today), briefing.snapshot),
          ],
        ),
      ),
    );
  }
}

// ---- Goals ----

class _GoalsTab extends ConsumerWidget {
  const _GoalsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final goals = ref.watch(goalsProvider).valueOrNull ?? const <Goal>[];
    final all = ref.watch(allGoalsProvider).valueOrNull ?? const <Goal>[];
    final shownIds = {for (final g in goals) g.id};
    final archived = [
      for (final g in all)
        if (!shownIds.contains(g.id)) g,
    ];
    final progress = ref.watch(goalProgressProvider);
    final byGoal = {for (final g in progress.rows) g.goalId: g};

    final milestoneRows = <Widget>[];
    final reached = {
      for (final m in ref.watch(goalMilestonesProvider).rows)
        m.milestoneId: m.isReached,
    };
    var milestoneCount = 0;
    for (final g in [...goals, ...archived]) {
      final local =
          ref.watch(milestonesProvider(g.id)).valueOrNull ??
          const <Milestone>[];
      for (final m in local) {
        milestoneCount++;
        final r = reached[m.id];
        milestoneRows.add(
          RowItem(
            title: m.title,
            subtitle: g.title,
            trailing:
                r == true
                    ? 'Reached'
                    : (r == null
                        ? '${_kg(m.targetValue)} · not checked yet'
                        : '${_kg(m.targetValue)} target'),
            trailingColor: r == true ? p.green : null,
            chevron: true,
            onTap: () => showMilestoneEditor(context, g.id, milestone: m),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (goals.isEmpty)
          const AppCard(
            child: NoteRow('No goals yet. Create one to track it here.'),
          ),
        for (final g in goals) ...[
          InkWell(
            key: Key('goal-${g.id}'),
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            onTap: () => showGoalActions(context, g),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          g.title,
                          style: TextStyle(
                            color: p.text,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      StatusPill(_cap(g.status)),
                    ],
                  ),
                  if (_isOpen(g)) ...[
                    const SizedBox(height: 14),
                    MeterBar(
                      value:
                          ((byGoal[g.id]?.progressPct ?? 0) / 100)
                              .clamp(0, 1)
                              .toDouble(),
                      trackColor: p.tile,
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    _goalLine(g, byGoal[g.id]),
                    style: TextStyle(color: p.muted, fontSize: 16),
                  ),
                ],
              ),
            ),
          ),
          _gap(),
        ],
        AppButton.primary(
          'New goal',
          height: 58,
          onPressed: () => showGoalEditor(context),
        ),
        _gap(),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: RowList([
            RowItem(
              key: const Key('archived-goals-row'),
              title: 'Archived goals (${archived.length})',
              subtitle:
                  archived.isEmpty
                      ? 'None'
                      : '${archived.first.title} (${_closedWord(archived.first)})${_targetText(archived.first)}',
              chevron: true,
              onTap:
                  archived.isEmpty
                      ? null
                      : () => showDialog<void>(
                        context: context,
                        builder:
                            (dialog) => ModalCard(
                              title: 'Archived goals',
                              child: RowList([
                                for (final g in archived)
                                  RowItem(
                                    title: g.title,
                                    subtitle:
                                        '${_closedWord(g)}${_targetText(g)}',
                                    chevron: true,
                                    onTap: () {
                                      Navigator.of(dialog).pop();
                                      showGoalActions(context, g);
                                    },
                                  ),
                              ]),
                            ),
                      ),
            ),
            RowItem(
              key: const Key('milestones-row'),
              title: 'Milestones',
              subtitle:
                  milestoneCount == 0
                      ? 'None yet. Open a goal to add one.'
                      : '$milestoneCount across your goals',
              chevron: true,
              onTap:
                  milestoneCount == 0
                      ? null
                      : () => showDialog<void>(
                        context: context,
                        builder:
                            (_) => ModalCard(
                              title: 'Milestones',
                              child: RowList(milestoneRows),
                            ),
                      ),
            ),
          ]),
        ),
        _gap(),
        const InfoLine(
          'Tap a goal to edit, record progress, pause, complete or archive it.',
        ),
        _Problem(goalProgressSpec, progress.snapshot),
        _Problem(
          goalMilestonesSpec,
          ref.watch(goalMilestonesProvider).snapshot,
        ),
      ],
    );
  }

  static bool _isOpen(Goal g) => g.status == 'active' || g.status == 'paused';

  static String _closedWord(Goal g) =>
      g.status == 'abandoned' ? 'archived' : g.status;

  static String _targetText(Goal g) =>
      g.targetValue == null
          ? ''
          : ' · target ${_kg(g.targetValue!)}${g.targetUnit == null ? '' : ' ${g.targetUnit}'}';

  /// Completed goals are closed: the server's progress percentage no longer applies, so it is not shown.
  static String _goalLine(Goal g, GoalProgress? p) {
    if (!_isOpen(g)) return 'Finished${_targetText(g)}';
    if (p == null) return 'Progress not loaded yet${_targetText(g)}';
    if (p.progressStatus == 'insufficient_data') {
      return 'Not enough data yet. ${_missing(g)}';
    }
    final value =
        p.currentValue == null || p.targetValue == null
            ? ''
            : '${_kg(p.currentValue!)} / ${_kg(p.targetValue!)}${g.targetUnit == null ? '' : ' ${g.targetUnit}'} · ';
    return '$value${_cap(p.progressStatus)}${p.progressPct == null ? '' : ' (${p.progressPct!.round()}%)'}';
  }

  static String _missing(Goal g) {
    final m = g.targetMetric;
    if (g.targetValue == null) return 'Set a target value.';
    if (m == null || m.isEmpty) return 'Record values with "Record progress".';
    if (measuredMetrics.containsKey(m)) {
      return 'Log ${measuredMetrics[m]!.$1.toLowerCase()} on or after the start date.';
    }
    return 'Needs logged workouts for that exercise.';
  }
}
