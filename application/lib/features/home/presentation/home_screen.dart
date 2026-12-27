import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/insights/insight_providers.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/sync/change_writer.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/time/local_stamp.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/insight_status.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../../core/widgets/meters.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../../lifestyle/data/lifestyle_models.dart';
import '../../lifestyle/data/lifestyle_providers.dart';
import '../../progress/data/progress_insights.dart';
import '../../progress/data/progress_models.dart';
import '../../progress/data/progress_providers.dart';
import '../../training/data/training_models.dart';
import '../../training/data/training_providers.dart';
import '../../training/data/training_repository.dart';
import '../../training/presentation/training_dialogs.dart';
import '../../training/presentation/workout_session_screen.dart';
import '../../training/data/training_metrics.dart' show ExerciseLog;
import '../../training/data/training_overview_data.dart';
import '../../training/presentation/training_format.dart' show weekStreak, mondayOf, datePlus;
import '../../training/presentation/training_screen.dart' show weekDayOutcomes;
import '../../lifestyle/data/lifestyle_readiness.dart';
import '../data/quick_note.dart';

part 'home_redesign_part.dart';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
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

String greetingFor(DateTime now) {
  if (now.hour < 12) return 'Good morning';
  if (now.hour < 17) return 'Good afternoon';
  return 'Good evening';
}

String dateLine(DateTime now) =>
    '${_weekdays[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}';

String _today() => localStampOf(DateTime.now()).localDate;

String _short(String localDate) {
  final d = DateTime.tryParse(localDate);
  return d == null ? localDate : '${_months[d.month - 1]} ${d.day}';
}

String _kg(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _words(String s) =>
    s.isEmpty
        ? s
        : '${s[0].toUpperCase()}${s.substring(1).replaceAll('_', ' ')}';

/// Home is a composition of what the phone holds (today's plan, the running session, recent sessions, logs) and what
/// the server calculated (the daily briefing: readiness, deload, streak, trends). Server answers come from the
/// insight cache and say how old they are; nothing is recalculated here.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    return ScreenFrame(
      title: greetingFor(now),
      subtitle: dateLine(now),
      trailing: const _HeaderButtons(),
      children: const [
        _TodayCard(),
        _QuickTiles(),
        _ReadinessAndConsistency(),
        _LifestyleCard(),
        _InsightsCard(),
        IntelligenceObservationsCard(
          screen: IntelligenceScreen.home,
          title: 'Intelligence summary',
        ),
        _FreshnessNote(),
      ],
    );
  }
}

/// Watches today's briefing and gives its freshness line for the cards that show server values.
class _FreshnessNote extends ConsumerWidget {
  const _FreshnessNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = _today();
    final snap = ref.watch(dailyBriefingProvider(today)).snapshot;
    // Nothing loaded yet (or it could not be): the Insights card already says so, so no raw error line here.
    if (!snap.hasData) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10, right: 10),
            child: Icon(Icons.info_outline, size: 20, color: p.muted),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InsightStatusLine(
                  snapshot: snap,
                  onRefresh:
                      () =>
                          ref
                              .read(
                                insightProvider(
                                  dailyBriefingSpec(today),
                                ).notifier,
                              )
                              .refresh(),
                ),
                const SizedBox(height: 2),
                Text(
                  'Decision support only, not medical advice.',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Header: notifications and refresh
// ---------------------------------------------------------------------------------------------------------------

/// What needs attention today. The bell on Home shows how many there are.
List<RowItem> _alertItems(
  WidgetRef ref, {
  VoidCallback? beforeNavigate,
  required BuildContext context,
}) {
  final active = ref.watch(activeSessionProvider).valueOrNull;
  final b = ref.watch(dailyBriefingProvider(_today())).briefing;
  return [
    if (active != null)
      RowItem(
        title: 'Unfinished session',
        subtitle: active.name ?? 'Workout in progress',
        trailing: 'Resume ›',
        onTap: () {
          beforeNavigate?.call();
          context.push(AppRoutes.session);
        },
      ),
    if (b != null && b.reassessmentDue)
      RowItem(
        title: 'Reassessment due',
        subtitle:
            b.nextReassessmentDate == null
                ? 'Muscle self-assessment'
                : 'Muscle self-assessment, ${_short(b.nextReassessmentDate!)}',
      ),
    if (b != null && b.restrictionWarnings.isNotEmpty)
      RowItem(
        title: 'Exercise restrictions',
        subtitle:
            '${b.restrictionWarnings.length} planned exercise(s) are affected by an injury or restriction',
      ),
    if (b != null && b.supplements.any((s) => s.takenToday < s.expectedDoses))
      const RowItem(
        title: 'Supplements',
        subtitle: 'Some doses are not logged yet today',
      ),
  ];
}

class _HeaderButtons extends ConsumerWidget {
  const _HeaderButtons();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final count = _alertItems(ref, context: context).length;
    Widget button(Key key, IconData icon, String tip, VoidCallback onTap) =>
        Tooltip(
          message: tip,
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.divider),
              ),
              child: Icon(icon, color: p.text, size: 24),
            ),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            button(
              const Key('home-bell'),
              Icons.notifications_none,
              'Notifications',
              () => showDialog<void>(
                context: context,
                builder: (_) => const _AlertsDialog(),
              ),
            ),
            if (count > 0)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  key: const Key('home-bell-badge'),
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.red,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: 10),
        button(const Key('home-refresh'), Icons.sync, 'Sync and refresh', () {
          ref.read(syncStatusProvider.notifier).syncNow(force: true);
          ref
              .read(insightProvider(dailyBriefingSpec(_today())).notifier)
              .refresh();
        }),
      ],
    );
  }
}

class _AlertsDialog extends ConsumerWidget {
  const _AlertsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = _alertItems(
      ref,
      context: context,
      beforeNavigate: () => Navigator.of(context).pop(),
    );
    return ModalCard(
      title: 'Notifications',
      child:
          items.isEmpty
              ? const MutedText('Nothing needs attention.')
              : RowList(items),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Today card and its status
// ---------------------------------------------------------------------------------------------------------------

enum _DayState { none, rest, skipped, inProgress, completed }

class _TodayCard extends ConsumerWidget {
  const _TodayCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = _today();
    final active = ref.watch(activeSessionProvider).valueOrNull;
    final plan =
        ref.watch(todayPlanProvider(today)).valueOrNull ?? const TodayPlan();
    final finishedToday = [
      for (final f
          in ref.watch(finishedSessionsProvider).valueOrNull ??
              const <({WorkoutSession session, bool counted})>[])
        if (f.session.localDate == today) f,
    ];
    final entry = plan.entry;
    final _DayState state;
    if (active != null) {
      state = _DayState.inProgress;
    } else if (entry?.status == 'completed' || finishedToday.isNotEmpty) {
      state = _DayState.completed;
    } else if (entry?.status == 'skipped') {
      state = _DayState.skipped;
    } else if (plan.isRest) {
      state = _DayState.rest;
    } else {
      state = _DayState.none;
    }

    Future<void> start({bool linkEntry = true}) => startOrContinueWorkout(
      context,
      ref,
      templateVersionId: active == null ? plan.template?.id : null,
      scheduleEntryId:
          linkEntry && entry != null && !plan.isRest ? entry.id : null,
      splitVersionId: plan.entry?.splitVersionId,
      splitDayId: plan.entry?.splitDayId,
      name: plan.title,
    );

    final (String label, IconData? icon, Color fg, Color bg) = switch (state) {
      _DayState.none => ('Set status', null, p.text, Colors.transparent),
      _DayState.rest => (
        'Rest',
        Icons.nightlight_outlined,
        p.link,
        p.link.withValues(alpha: 0.16),
      ),
      _DayState.skipped => (
        'Skipped',
        Icons.skip_next_outlined,
        p.amber,
        p.amber.withValues(alpha: 0.16),
      ),
      _DayState.inProgress => (
        'In progress',
        Icons.play_arrow_outlined,
        p.link,
        p.link.withValues(alpha: 0.16),
      ),
      _DayState.completed => ('Completed', Icons.check, p.green, p.greenFill),
    };

    final String title;
    final List<Widget> body;
    switch (state) {
      case _DayState.none:
        title =
            entry?.status == 'rescheduled'
                ? 'Moved to tomorrow'
                : (plan.hasPlan
                    ? (plan.title ?? 'Workout')
                    : 'No workout planned');
        body = [
          if (plan.template != null && !plan.isRest)
            _PlanMeta(templateVersionId: plan.template!.id),
          const SizedBox(height: 4),
          AppButton.primary('Start workout', height: 58, onPressed: start),
          const SizedBox(height: 12),
          Center(
            child: LinkText(
              'Open Training ›',
              onTap: () => context.go(AppRoutes.training),
            ),
          ),
        ];
      case _DayState.rest:
        title = 'Rest day';
        body = [
          _muted(p, 'Planned rest days don’t count as missed.'),
          const SizedBox(height: 14),
          AppButton(
            'Start a workout anyway',
            onPressed: () => start(linkEntry: false),
          ),
          const SizedBox(height: 14),
          Center(
            child: LinkText(
              'Change status',
              onTap: () => showTodayStatus(context, ref),
            ),
          ),
        ];
      case _DayState.skipped:
        title = 'Workout skipped';
        body = [
          _muted(p, 'Want to move it to tomorrow?'),
          const SizedBox(height: 14),
          AppButton.primary(
            'Plan for tomorrow',
            height: 58,
            onPressed: () => _moveToTomorrow(context, ref),
          ),
          const SizedBox(height: 10),
          AppButton('Start workout now', onPressed: start),
        ];
      case _DayState.inProgress:
        title = 'Workout in progress';
        body = [_InProgressBody(active: active!), ..._resume(start)];
      case _DayState.completed:
        title = 'Workout completed';
        final done = finishedToday.isEmpty ? null : finishedToday.first;
        body = [
          _muted(
            p,
            done == null
                ? 'Marked as done.'
                : (done.counted
                    ? '${done.session.name ?? 'Workout'} · saved on this phone'
                    : 'No sets were logged, so it doesn’t count in totals or streaks.'),
          ),
          if (done != null) ...[
            const SizedBox(height: 14),
            AppButton(
              'View workout',
              onPressed: () => showSessionDetail(context, done.session.id),
            ),
          ],
        ];
    }

    return AppCard(
      color: p.card,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Today · ${_dayName(today)}',
                  style: TextStyle(
                    color: p.muted,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              InkWell(
                key: const Key('home-status-pill'),
                onTap: () => showTodayStatus(context, ref),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color:
                          state == _DayState.none
                              ? p.divider
                              : fg.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: fg),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          color: fg,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.expand_more, size: 20, color: fg),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            title,
            key: const Key('home-today-title'),
            style: TextStyle(
              color: p.text,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          ...body,
        ],
      ),
    );
  }

  static Widget _muted(AppPalette p, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(text, style: TextStyle(color: p.muted, fontSize: 16)),
  );

  static List<Widget> _resume(Future<void> Function({bool linkEntry}) start) =>
      [
        const SizedBox(height: 14),
        AppButton.primary('Resume workout', height: 58, onPressed: start),
      ];
}

String _dayName(String localDate) {
  final d = DateTime.tryParse(localDate);
  if (d == null) return localDate;
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${names[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}';
}

Future<void> _moveToTomorrow(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref
        .read(trainingManagementServiceProvider)
        .moveDayToTomorrow(_today());
    messenger.showSnackBar(const SnackBar(content: Text('Moved to tomorrow.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(saveErrorText(e))));
  }
}

/// "Push · 00:27:12 · exercise 1 of 2" with a progress bar, ticking every second.
class _InProgressBody extends ConsumerStatefulWidget {
  const _InProgressBody({required this.active});

  final WorkoutSession active;

  @override
  ConsumerState<_InProgressBody> createState() => _InProgressBodyState();
}

class _InProgressBodyState extends ConsumerState<_InProgressBody> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = widget.active;
    final secs =
        DateTime.now().difference(s.startedAt).inSeconds - s.pausedSeconds;
    String two(int n) => n.toString().padLeft(2, '0');
    final t = secs < 0 ? 0 : secs;
    final clock = '${two(t ~/ 3600)}:${two((t % 3600) ~/ 60)}:${two(t % 60)}';
    final detail = ref.watch(sessionDetailProvider(s.id)).valueOrNull;
    final exercises = [
      for (final e in detail?.exercises ?? const <SessionExerciseDetail>[])
        if (!e.exercise.isSkipped) e,
    ];
    final done = exercises.where((e) => e.sets.any((x) => x.isWorking)).length;
    final total = exercises.length;
    final position = total == 0 ? null : math.min(done + 1, total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${s.name ?? 'Workout'} · $clock${position == null ? '' : ' · exercise $position of $total'}',
          key: const Key('home-progress-line'),
          style: TextStyle(color: p.muted, fontSize: 16),
        ),
        const SizedBox(height: 14),
        MeterBar(value: total == 0 ? 0 : done / total, trackColor: p.tile),
      ],
    );
  }
}

/// The "Today's status" dialog: Rest, Skipped, In progress or Completed.
Future<void> showTodayStatus(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    builder: (_) => _StatusDialog(outer: context, ref: ref),
  );
}

class _StatusDialog extends StatelessWidget {
  const _StatusDialog({required this.outer, required this.ref});

  final BuildContext outer;
  final WidgetRef ref;

  Future<void> _choose(BuildContext dialog, String id) async {
    final messenger = ScaffoldMessenger.of(outer);
    final today = _today();
    final active = await ref.read(trainingRepositoryProvider).activeSession();
    final plan = await ref.read(todayPlanProvider(today).future);
    if (dialog.mounted) Navigator.of(dialog).pop();
    if (!outer.mounted) return;
    final management = ref.read(trainingManagementServiceProvider);
    try {
      switch (id) {
        case 'rest':
        case 'skipped':
          if (active != null) {
            messenger.showSnackBar(
              const SnackBar(
                content: Text('Finish or discard the running workout first.'),
              ),
            );
            return;
          }
          if (id == 'rest') {
            await management.setScheduleDay(today, rest: true);
          } else {
            await management.markDaySkipped(today);
          }
        case 'in_progress':
          await startOrContinueWorkout(
            outer,
            ref,
            templateVersionId: active == null ? plan.template?.id : null,
            scheduleEntryId:
                plan.entry != null && !plan.isRest ? plan.entry!.id : null,
            splitVersionId: plan.entry?.splitVersionId,
            splitDayId: plan.entry?.splitDayId,
            name: plan.title,
          );
        case 'completed':
          final service = ref.read(workoutSessionServiceProvider);
          if (active != null) {
            final sure = await askChoice(
              outer,
              title: 'Finish this workout?',
              body: 'Exercises with no sets will be marked not done.',
              choices: const [
                ('keep', 'Keep going', ButtonKind.tonal),
                ('finish', 'Finish', ButtonKind.primary),
              ],
            );
            if (sure == 'finish') await service.completeSession(active.id);
          } else {
            await service.completeWithoutSets(
              name: plan.title,
              templateVersionId: plan.template?.id,
              splitVersionId: plan.entry?.splitVersionId,
              splitDayId: plan.entry?.splitDayId,
            );
          }
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(saveErrorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final current = _currentState();
    Widget option(
      String id,
      String title,
      String sub,
      IconData icon,
      Color fg,
      Color bg,
    ) {
      final selected = current == id;
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: InkWell(
          key: Key('status-$id'),
          onTap: () => _choose(context, id),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: selected ? p.link.withValues(alpha: 0.14) : null,
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: selected ? p.link : Colors.transparent),
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: fg.withValues(alpha: 0.4)),
                  ),
                  child: Icon(icon, color: fg),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: p.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(sub, style: TextStyle(color: p.muted, fontSize: 15)),
                    ],
                  ),
                ),
                if (selected) Icon(Icons.check, color: p.text),
              ],
            ),
          ),
        ),
      );
    }

    return ModalCard(
      title: 'Today’s status',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          option(
            'rest',
            'Rest',
            'Planned day off',
            Icons.nightlight_outlined,
            p.link,
            p.tile,
          ),
          option(
            'skipped',
            'Skipped',
            'Missed it, not rescheduled',
            Icons.skip_next_outlined,
            p.amber,
            p.amber.withValues(alpha: 0.16),
          ),
          option(
            'in_progress',
            'In progress',
            'Training right now',
            Icons.play_arrow_outlined,
            p.link,
            p.link.withValues(alpha: 0.2),
          ),
          option(
            'completed',
            'Completed',
            'Finished today’s workout',
            Icons.check,
            p.green,
            p.greenFill,
          ),
          const SizedBox(height: 8),
          const MutedText(
            'Completed without logged sets won’t count in totals or streaks.',
            size: 15,
          ),
        ],
      ),
    );
  }

  String? _currentState() {
    final today = _today();
    final active = ref.read(activeSessionProvider).valueOrNull;
    if (active != null) return 'in_progress';
    final plan = ref.read(todayPlanProvider(today)).valueOrNull;
    final done = (ref.read(finishedSessionsProvider).valueOrNull ??
            const <({WorkoutSession session, bool counted})>[])
        .any((f) => f.session.localDate == today);
    if (plan?.entry?.status == 'completed' || done) return 'completed';
    if (plan?.entry?.status == 'skipped') return 'skipped';
    if (plan?.isRest == true) return 'rest';
    return null;
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Quick tiles and their dialogs
// ---------------------------------------------------------------------------------------------------------------

class _AddWaterDialog extends ConsumerWidget {
  const _AddWaterDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ModalCard(
      title: 'Add water',
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final ml in const [250, 500, 750, 1000])
            SizedBox(
              width: 120,
              child: AppButton(
                '+$ml ml',
                key: Key('water-$ml'),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  Navigator.of(context).pop();
                  await ref.read(lifestyleServiceProvider).addWater(ml);
                  messenger.showSnackBar(
                    SnackBar(content: Text('Added $ml ml of water.')),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.fraction, required this.on, required this.off});

  final double fraction;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    const ticks = 36;
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final lit = (fraction * ticks).round();
    for (var i = 0; i < ticks; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / ticks;
      final paint =
          Paint()
            ..color = i < lit ? on : off
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * (r - 13),
        c + Offset(math.cos(a), math.sin(a)) * (r - 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.fraction != fraction || old.on != on || old.off != off;
}

// ---------------------------------------------------------------------------------------------------------------
// Insights and muscle priority
// ---------------------------------------------------------------------------------------------------------------

List<RowItem> _insightRows(DailyBriefing? b) => [
  for (final t in (b?.trends ?? const <BriefingTrend>[])
      .where((t) => t.signal != 'insufficient_data')
      .take(3))
    RowItem(
      title: '${t.exercise}: ${_words(t.signal)}',
      subtitle:
          t.changePct == null
              ? 'Estimated 1RM, recent sessions'
              : 'Estimated 1RM ${t.changePct! >= 0 ? '+' : ''}${t.changePct!.toStringAsFixed(1)}% over recent sessions',
    ),
  for (final w in (b?.weakPoints ?? const <BriefingWeakPoint>[]).take(2))
    RowItem(
      title: '${_words(w.muscleKey)} gets little direct work',
      subtitle:
          '${w.directSets28d} direct sets in 4 weeks. Consider it if it fits your split.',
    ),
];

class _InsightsCard extends ConsumerWidget {
  const _InsightsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final result = ref.watch(dailyBriefingProvider(_today()));
    final b = result.briefing;
    final rows = _insightRows(b);
    Widget row({
      required Key key,
      required String title,
      required String subtitle,
      String? trailing,
      VoidCallback? onTap,
    }) => InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: p.tile,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.info_outline, color: p.link, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(color: p.muted, fontSize: 15),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: TextStyle(
                  color: p.link,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    );
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          row(
            key: const Key('home-insights'),
            title: 'Insights',
            subtitle:
                rows.isNotEmpty
                    ? rows.first.title
                    : (result.snapshot.hasData
                        ? 'Nothing to point out right now'
                        : 'Appears once the daily briefing has loaded'),
            onTap:
                rows.isEmpty
                    ? null
                    : () => showDialog<void>(
                      context: context,
                      builder:
                          (_) => ModalCard(
                            title: 'Insights',
                            child: RowList(rows),
                          ),
                    ),
          ),
          Divider(height: 1, color: p.divider),
          row(
            key: const Key('home-muscle-priority'),
            title: 'Muscle priority',
            subtitle:
                b?.reassessmentDue == true
                    ? 'Reassessment due. Rate your muscles'
                    : 'Rate your muscles to get priorities',
            trailing: 'Rate ›',
            onTap: () => context.go(AppRoutes.progress),
          ),
        ],
      ),
    );
  }
}

/// A weight entry as a `body_measurements` payload (append-only table). Dates follow the phone's local time.
Map<String, dynamic> weightPayload(double kg, DateTime now) {
  final local = now.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return {
    'occurred_at': now.toUtc().toIso8601String(),
    'local_date': '${local.year}-${two(local.month)}-${two(local.day)}',
    'tz_offset_minutes': local.timeZoneOffset.inMinutes,
    'measurement_type': 'weight',
    'value': kg,
    'source': 'manual',
  };
}
