import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../lifestyle/data/lifestyle_models.dart';
import '../../lifestyle/data/lifestyle_providers.dart';
import '../data/training_management_service.dart';
import '../data/training_metrics.dart';
import '../data/training_providers.dart';
import '../data/workout_calendar.dart';
import 'training_format.dart';
import 'workout_session_screen.dart';

const _fullMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String _two(int n) => n.toString().padLeft(2, '0');
String _key(int y, int m, int d) => '$y-${_two(m)}-${_two(d)}';

/// Opens the existing workout logger for [date]: edit when a workout is recorded there, today's normal workout for
/// today, otherwise a new workout for that day with the day's planned exercises loaded when there are any.
Future<void> openWorkoutForDate(BuildContext context, WidgetRef ref, String date) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final today = todayDate();
  if (date.compareTo(today) > 0) {
    messenger.showSnackBar(
      const SnackBar(content: Text('You can only log today or an earlier day.')),
    );
    return;
  }
  try {
    final repo = ref.read(trainingRepositoryProvider);
    final day = (await repo.calendarDays(date, date, today))[date]!;
    if (day.status == WorkoutDayStatus.completed && day.sessionId != null) {
      await router.push(
        AppRoutes.session,
        extra: WorkoutLogArgs(
          selectedDate: date,
          mode: WorkoutLogMode.edit,
          sessionId: day.sessionId!,
        ),
      );
      return;
    }
    final plan = await ref.read(todayPlanProvider(date).future);
    final found = day.entry;
    final entry =
        found != null && !found.isRestDay && (found.status == 'planned' || found.status == 'skipped')
            ? found
            : null;
    if (date == today) {
      // Today keeps the normal live workout.
      if (!context.mounted) return;
      await startOrContinueWorkout(
        context,
        ref,
        templateVersionId: entry == null ? null : plan.template?.id,
        scheduleEntryId: entry?.id,
        splitVersionId: entry?.splitVersionId,
        splitDayId: entry?.splitDayId,
        name: entry == null ? null : plan.title,
      );
      return;
    }
    final id = await ref.read(workoutSessionServiceProvider).startHistoricalSession(
      date,
      name: entry == null ? null : plan.title,
      scheduleEntryId: entry?.id,
      splitVersionId: entry?.splitVersionId,
      splitDayId: entry?.splitDayId,
      templateVersionId: entry == null ? null : (plan.template?.id ?? entry.templateVersionId),
    );
    await router.push(
      AppRoutes.session,
      extra: WorkoutLogArgs(selectedDate: date, mode: WorkoutLogMode.create, sessionId: id),
    );
  } on ArgumentError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

const _emerald = Color(0xFF10B981);
const _coral = Color(0xFFEF4444);
const _blue = Color(0xFF3B82F6);
const _sleepGoalSeconds = 7 * 3600;

/// The goals met on each past day of a month (`YYYY-MM-DD` to the icons to show), from the data on the phone.
/// Water and steps use the saved targets; sleep uses 7 hours. A heart-rate icon is not shown: the phone holds no
/// heart-rate zone data to compare against.
final calendarGoalsProvider = FutureProvider.family<Map<String, Set<String>>, String>((ref, month) async {
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  final today = todayDate();
  final targets = await ref.watch(targetsProvider.future);
  final out = <String, Set<String>>{};
  final last = DateTime(y, m + 1, 0).day;
  for (var d = 1; d <= last; d++) {
    final date = _key(y, m, d);
    if (date.compareTo(today) > 0) break;
    final s = await ref.watch(daySummaryProvider(date).future);
    final goals = <String>{
      if (targets?.waterMl != null && targets!.waterMl! > 0 && s.waterMl >= targets.waterMl!) 'water',
      if (targets?.stepTarget != null && targets!.stepTarget! > 0 && (s.steps?.steps ?? 0) >= targets.stepTarget!) 'steps',
      if (s.sleepSeconds >= _sleepGoalSeconds) 'sleep',
    };
    if (goals.isNotEmpty) out[date] = goals;
  }
  return out;
});

String _hm(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m';
}

/// Monthly view of workout history. Tap a day for its details (and to log or edit its workout); long-press a red day
/// to mark it as skipped.
class WorkoutCalendarScreen extends ConsumerStatefulWidget {
  const WorkoutCalendarScreen({super.key});

  @override
  ConsumerState<WorkoutCalendarScreen> createState() => _WorkoutCalendarScreenState();
}

class _WorkoutCalendarScreenState extends ConsumerState<WorkoutCalendarScreen> {
  late int _year;
  late int _month;

  @override
  void initState() {
    super.initState();
    final t = DateTime.parse(todayDate());
    _year = t.year;
    _month = t.month;
  }

  void _shift(int by) {
    final d = DateTime(_year, _month + by, 1);
    setState(() {
      _year = d.year;
      _month = d.month;
    });
  }

  Future<void> _markSkipped(String date) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(trainingManagementServiceProvider).markDaySkipped(date);
      messenger.showSnackBar(SnackBar(content: Text('${dateText(date)} marked as skipped.')));
    } on ManagementError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _longPress(String date, WorkoutDayStatus? status) async {
    if (status != WorkoutDayStatus.missing) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('skip-dialog'),
        title: Text('Skip ${dateText(date)}?'),
        content: const Text('Mark this planned workout as skipped instead of missing. You can still log it later.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(
            key: const Key('skip-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Mark skipped'),
          ),
        ],
      ),
    );
    if (yes == true) await _markSkipped(date);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final today = todayDate();
    final monthKey = '$_year-${_two(_month)}';
    final days = ref.watch(workoutCalendarProvider(monthKey)).valueOrNull ?? const <String, WorkoutCalendarDay>{};
    final goals = ref.watch(calendarGoalsProvider(monthKey)).valueOrNull ?? const <String, Set<String>>{};
    final labels = ref.watch(splitDayLabelsProvider).valueOrNull ?? const <String, String>{};
    final first = DateTime(_year, _month, 1);
    final count = DateTime(_year, _month + 1, 0).day;
    final lead = first.weekday - 1; // Monday first
    final cells = <Widget>[];
    for (var i = 0; i < lead; i++) {
      cells.add(const SizedBox());
    }
    for (var d = 1; d <= count; d++) {
      final date = _key(_year, _month, d);
      final day = days[date];
      cells.add(_DayCell(
        date: date,
        day: d,
        status: day?.status,
        label: labels[day?.entry?.splitDayId],
        goals: goals[date] ?? const {},
        isToday: date == today,
        onTap: () => showDayTelemetry(context, ref, date),
        onLongPress: () => _longPress(date, day?.status),
      ));
    }
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox());
    }
    final line = BorderSide(color: p.divider, width: 1);
    final rows = <Widget>[];
    for (var r = 0; r < cells.length; r += 7) {
      rows.add(IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var c = 0; c < 7; c++)
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 64),
                  decoration: BoxDecoration(
                    border: Border(
                      top: r == 0 ? line : BorderSide.none,
                      left: c == 0 ? line : BorderSide.none,
                      right: line,
                      bottom: line,
                    ),
                  ),
                  child: cells[r + c],
                ),
              ),
          ],
        ),
      ));
    }

    return ScreenFrame(
      title: 'Workout calendar',
      subtitle: 'Tap a day for its details',
      leading: HeaderIconButton(
        key: const Key('calendar-back'),
        icon: Icons.chevron_left,
        tooltip: 'Back',
        onTap: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(AppRoutes.training);
          }
        },
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    key: const Key('calendar-prev'),
                    tooltip: 'Previous month',
                    onPressed: () => _shift(-1),
                    icon: Icon(Icons.chevron_left, color: p.text),
                  ),
                  Expanded(
                    child: Text(
                      '${_fullMonths[_month - 1]} $_year',
                      key: const Key('calendar-month'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    key: const Key('calendar-next'),
                    tooltip: 'Next month',
                    onPressed: () => _shift(1),
                    icon: Icon(Icons.chevron_right, color: p.text),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final w in weekdayNames)
                    Expanded(
                      child: Text(
                        w,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: p.muted, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              ...rows,
              const SizedBox(height: 12),
              const Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _Legend(color: _emerald, label: 'Completed'),
                  _Legend(color: _coral, label: 'Missed'),
                  _Legend(color: _blue, label: 'Upcoming', hollow: true),
                  _Legend(color: Color(0xFF64748B), label: 'Skipped / rest'),
                ],
              ),
            ],
          ),
        ),
        const MutedText('Long-press a red day to mark it as skipped.', size: 13),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.day,
    required this.status,
    required this.label,
    required this.goals,
    required this.isToday,
    required this.onTap,
    required this.onLongPress,
  });

  final String date;
  final int day;
  final WorkoutDayStatus? status;
  final String? label;
  final Set<String> goals;
  final bool isToday;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    String? text;
    Color? fill;
    Color fg = Colors.white;
    Border? border;
    switch (status) {
      case WorkoutDayStatus.completed:
        text = label ?? 'Done';
        fill = _emerald;
      case WorkoutDayStatus.missing:
        text = 'Missed';
        fill = _coral;
      case WorkoutDayStatus.scheduled:
        text = label ?? 'Workout';
        border = Border.all(color: _blue);
        fg = _blue;
      case WorkoutDayStatus.skipped:
        text = 'Skipped';
        fill = const Color(0xFF334155);
      case WorkoutDayStatus.rest:
        text = 'Rest';
        fill = const Color(0xFF334155);
      default:
        break;
    }
    return Semantics(
      label: '$date ${status?.name ?? 'none'}',
      child: InkWell(
        key: Key('cal-$date'),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Column(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: isToday ? const BoxDecoration(color: _blue, shape: BoxShape.circle) : null,
                child: Text(
                  '$day',
                  style: TextStyle(
                    color: isToday ? Colors.white : p.text,
                    fontSize: 12,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              if (text != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  decoration: BoxDecoration(color: fill, border: border, borderRadius: BorderRadius.circular(4)),
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: fg, fontSize: 9, fontWeight: FontWeight.w700),
                  ),
                ),
              if (goals.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      if (goals.contains('water')) const Text('💧', style: TextStyle(fontSize: 8)),
                      if (goals.contains('steps')) const Text('👣', style: TextStyle(fontSize: 8)),
                      if (goals.contains('sleep')) const Text('🌙', style: TextStyle(fontSize: 8)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label, this.hollow = false});

  final Color color;
  final String label;
  final bool hollow;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: hollow ? null : color,
            border: Border.all(color: color),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
      ],
    );
  }
}

/// The details of one calendar day: the workout (or why there is none), what the phone holds for that day's water,
/// sleep, steps and cardio heart rate, and the button to log or open the workout.
Future<void> showDayTelemetry(BuildContext context, WidgetRef ref, String date) async {
  final today = todayDate();
  final day = (await ref.read(trainingRepositoryProvider).calendarDays(date, date, today))[date];
  if (!context.mounted || day == null) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _TelemetryDialog(date: date, day: day, outerContext: context),
  );
}

class _TelemetryDialog extends ConsumerWidget {
  const _TelemetryDialog({required this.date, required this.day, required this.outerContext});

  final String date;
  final WorkoutCalendarDay day;
  final BuildContext outerContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = todayDate();
    final future = date.compareTo(today) > 0;
    final summary = ref.watch(daySummaryProvider(date)).valueOrNull;
    final targets = ref.watch(targetsProvider).valueOrNull;
    final cardio = [
      for (final c in ref.watch(recentCardioProvider).valueOrNull ?? const <CardioSession>[])
        if (c.localDate == date) c,
    ];
    final avgs = [for (final c in cardio) if (c.avgHeartRate != null) c.avgHeartRate!];
    final maxes = [for (final c in cardio) if (c.maxHeartRate != null) c.maxHeartRate!];
    final log = ref.watch(completedLogProvider).valueOrNull ?? const <ExerciseLog>[];
    final prs = ref.watch(personalRecordsProvider).valueOrNull ?? const <String, Set<String>>{};
    final finished = ref.watch(finishedSessionsProvider).valueOrNull ?? const [];
    final sid = day.sessionId;
    final session = sid == null ? null : finished.where((f) => f.session.id == sid).map((f) => f.session).firstOrNull;
    final sets = [
      for (final l in log)
        if (l.sessionId == sid) ...l.sets,
    ];
    final working = sets.where((s) => s.isWorking && s.completed).length;
    final notes = session?.notes?.trim();

    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(k, style: TextStyle(color: p.muted, fontSize: 14))),
          Text(v, style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w700)),
        ],
      ),
    );

    String message;
    switch (day.status) {
      case WorkoutDayStatus.rest:
        message = 'Rest day. Recovery was planned.';
      case WorkoutDayStatus.skipped:
        message = 'This workout was skipped.';
      case WorkoutDayStatus.missing:
        message = 'A workout was planned and not logged.';
      case WorkoutDayStatus.scheduled:
        message = 'Planned. Not done yet.';
      case WorkoutDayStatus.unscheduled:
        message = 'Nothing planned.';
      case WorkoutDayStatus.completed:
        message = '';
    }

    String? actionLabel;
    if (day.status == WorkoutDayStatus.completed) {
      actionLabel = 'Open workout';
    } else if (!future) {
      actionLabel = date == today ? 'Log workout' : 'Log Missed Workout';
    }

    return Dialog(
      key: const Key('telemetry-dialog'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(dateText(date), style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (day.status == WorkoutDayStatus.completed) ...[
                if (session?.name != null && session!.name!.isNotEmpty)
                  Text(session.name!, style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700)),
                if (session?.endedAt != null)
                  row('Duration', _hm(session!.endedAt!.difference(session.startedAt).inSeconds - session.pausedSeconds)),
                row('Working sets', '$working'),
                row('Records', '${prs[sid]?.length ?? 0}'),
                if (notes != null && notes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(notes, key: const Key('telemetry-notes'), style: TextStyle(color: p.muted, fontSize: 14)),
                ],
              ] else ...[
                Text(message, key: const Key('telemetry-message'), style: TextStyle(color: p.muted, fontSize: 14)),
                if ((day.entry?.notes ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(day.entry!.notes!.trim(), key: const Key('telemetry-notes'), style: TextStyle(color: p.muted, fontSize: 14)),
                ],
              ],
              const Divider(height: 24),
              if (avgs.isNotEmpty) row('Avg heart rate', '${avgs.reduce((a, b) => a + b) ~/ avgs.length} bpm'),
              if (maxes.isNotEmpty) row('Max heart rate', '${maxes.reduce((a, b) => a > b ? a : b)} bpm'),
              row(
                'Water',
                '${summary?.waterMl ?? 0} ml${targets?.waterMl != null ? ' / ${targets!.waterMl} ml' : ''}',
              ),
              row('Sleep', _hm(summary?.sleepSeconds ?? 0)),
              row(
                'Steps',
                '${summary?.steps?.steps ?? 0}${targets?.stepTarget != null ? ' / ${targets!.stepTarget}' : ''}',
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  TextButton(
                    key: const Key('telemetry-close'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                  if (actionLabel != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                      key: const Key('telemetry-action'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        openWorkoutForDate(outerContext, ref, date);
                      },
                        child: Text(actionLabel),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
