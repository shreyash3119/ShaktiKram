import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/editor_sheet.dart' show saveErrorText;
import '../../progress/data/progress_providers.dart';
import '../data/missed_days.dart';
import '../data/training_management_service.dart';
import '../data/training_models.dart';
import '../data/training_providers.dart';
import 'training_format.dart';
import 'workout_calendar_screen.dart' show openWorkoutForDate;

String _rangeText(String from, String to) {
  String md(String d) => dateText(d).split(', ').last;
  return '${md(from)} – ${md(to)}';
}

/// "Following X [Clear]", where the schedule runs and how far along it is, and the controls to plan more of it:
/// duration (1 week, 4 weeks or custom), start date (today or next Monday) and Apply Schedule.
class ScheduleHeaderCard extends ConsumerStatefulWidget {
  const ScheduleHeaderCard({super.key, required this.onOpenSplits});
  final VoidCallback onOpenSplits;

  @override
  ConsumerState<ScheduleHeaderCard> createState() => _ScheduleHeaderCardState();
}

class _ScheduleHeaderCardState extends ConsumerState<ScheduleHeaderCard> {
  int _weeks = 4;
  bool _custom = false;
  bool _nextMonday = false;
  bool _busy = false;

  String get _start {
    final today = todayDate();
    return _nextMonday ? datePlus(mondayOf(today), 7) : today;
  }

  String get _end => datePlus(_start, _weeks * 7 - 1);

  Future<void> _apply(ActiveSplit split) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final n = await ref
          .read(trainingManagementServiceProvider)
          .planFromSplit(split, _start, _weeks * 7);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            n == 0
                ? 'Those days are already planned.'
                : 'Planned $n days. Days that already had a plan were left alone.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(saveErrorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear(ActiveSplit split) async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: const Text('Clear the schedule?'),
            content: Text(
              'Every planned day from today onward is removed. ${split.name} stays active, finished workouts are kept, and you can plan again at any time.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                key: const Key('schedule-clear-confirm'),
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Clear'),
              ),
            ],
          ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = await ref
          .read(trainingManagementServiceProvider)
          .clearScheduleFrom(todayDate());
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            n == 0 ? 'Nothing was planned from today on.' : 'Cleared $n planned days.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(saveErrorText(e))));
    }
  }

  Future<void> _editEnd() async {
    final start = DateTime.parse(_start);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_end),
      firstDate: start,
      lastDate: DateTime(start.year + 1, start.month, start.day),
    );
    if (picked == null) return;
    final days = picked.difference(start).inDays + 1;
    setState(() {
      _weeks = ((days + 6) ~/ 7).clamp(1, 52);
      _custom = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final split = ref.watch(activeSplitProvider).valueOrNull;
    final today = todayDate();

    // Where this split's plan runs: its entries within 12 weeks either side of today.
    String progress = 'Nothing planned from it yet';
    if (split != null) {
      final entries =
          ref
              .watch(
                scheduleRangeProvider((
                  from: datePlus(today, -84),
                  to: datePlus(today, 84),
                )),
              )
              .valueOrNull ??
          const <ScheduleEntry>[];
      final mine =
          entries.where((e) => e.splitVersionId == split.versionId).toList()
            ..sort((a, b) => a.localDate.compareTo(b.localDate));
      if (mine.isNotEmpty) {
        final first = mine.first.localDate;
        final last = mine.last.localDate;
        final total = (DateTime.parse(last).difference(DateTime.parse(first)).inDays ~/ 7) + 1;
        final week = today.compareTo(first) < 0
            ? 0
            : (DateTime.parse(today).difference(DateTime.parse(first)).inDays ~/ 7) + 1;
        progress =
            '${_rangeText(first, last)} · ${week == 0 || week > total ? '$total weeks' : 'Week $week of $total'}';
      }
      final summaries = ref.watch(sessionSummariesProvider);
      final finished =
          ref.watch(finishedSessionsProvider).valueOrNull ??
          const <({WorkoutSession session, bool counted})>[];
      final counted = {
        for (final r in summaries.rows)
          if (r.counts) r.localDate,
        for (final f in finished)
          if (f.counted) f.session.localDate,
      };
      final streak = weekStreak(counted, today);
      if (streak > 0) progress = '$progress · $streak wk streak';
    }

    Widget chip(String label, bool on, VoidCallback tap, {Key? key}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: key,
        label: Text(label),
        selected: on,
        onSelected: (_) => tap(),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: p.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  split == null ? 'No split active' : 'Following ${split.name}',
                  style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              if (split != null)
                TextButton(
                  key: const Key('schedule-clear'),
                  onPressed: () => _clear(split),
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            split == null ? 'Activate one to plan your weeks.' : progress,
            key: const Key('schedule-progress'),
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          if (split == null)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                key: const Key('schedule-split-action'),
                onPressed: widget.onOpenSplits,
                child: const Text('Activate'),
              ),
            )
          else ...[
            Text('DURATION', style: TextStyle(color: p.faint, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
            const SizedBox(height: 6),
            Row(
              children: [
                chip('1 Week', !_custom && _weeks == 1, () => setState(() { _weeks = 1; _custom = false; })),
                chip('4 Weeks', !_custom && _weeks == 4, () => setState(() { _weeks = 4; _custom = false; })),
                chip('Custom', _custom, () => setState(() => _custom = true), key: const Key('schedule-custom')),
                if (_custom) ...[
                  IconButton(
                    key: const Key('schedule-weeks-minus'),
                    visualDensity: VisualDensity.compact,
                    onPressed: _weeks > 1 ? () => setState(() => _weeks--) : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('$_weeks', key: const Key('schedule-weeks'), style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
                  IconButton(
                    key: const Key('schedule-weeks-plus'),
                    visualDensity: VisualDensity.compact,
                    onPressed: _weeks < 52 ? () => setState(() => _weeks++) : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text('START DATE', style: TextStyle(color: p.faint, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
            const SizedBox(height: 6),
            Row(
              children: [
                chip('Today', !_nextMonday, () => setState(() => _nextMonday = false)),
                chip('Next Mon', _nextMonday, () => setState(() => _nextMonday = true), key: const Key('schedule-next-mon')),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ends ${dateText(_end)}',
                    key: const Key('schedule-ends'),
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                ),
                TextButton(
                  key: const Key('schedule-edit-end'),
                  onPressed: _editEnd,
                  child: const Text('Edit end date'),
                ),
              ],
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('schedule-apply'),
                onPressed: _busy ? null : () => _apply(split),
                child: const Text('Apply Schedule'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Planned workouts that passed unlogged. What shows depends on the split's rule: ask (this prompt), auto shift
/// (done quietly, once per workout) or keep missed (nothing, the day stays red on the calendar).
class MissedDaysPrompt extends ConsumerStatefulWidget {
  const MissedDaysPrompt({super.key});

  @override
  ConsumerState<MissedDaysPrompt> createState() => _MissedDaysPromptState();
}

class _MissedDaysPromptState extends ConsumerState<MissedDaysPrompt> {
  static final _autoTried = <String>{};
  bool _busy = false;

  Future<void> _shift(ScheduleEntry m, {required bool today}) async {
    final messenger = ScaffoldMessenger.of(context);
    final split = ref.read(activeSplitProvider).valueOrNull;
    setState(() => _busy = true);
    try {
      final from = today ? todayDate() : datePlus(todayDate(), 1);
      final landed = await ref
          .read(trainingManagementServiceProvider)
          .shiftMissed(m.id, to: from, rules: split, pushPlanned: today);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            landed == null
                ? 'No free day left this week, so nothing was moved.'
                : 'Moved to ${dateText(landed)}.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(saveErrorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final split = ref.watch(activeSplitProvider).valueOrNull;
    final missed = ref.watch(missedDaysProvider).valueOrNull ?? const <ScheduleEntry>[];
    final dismissed = ref.watch(missedDismissalsProvider);
    if (split == null || missed.isEmpty) return const SizedBox.shrink();
    final open = [for (final m in missed) if (!dismissed.contains(m.id)) m];
    if (open.isEmpty) return const SizedBox.shrink();

    if (split.missedPolicy == MissedPolicy.keepMissed) return const SizedBox.shrink();
    if (split.missedPolicy == MissedPolicy.autoShift) {
      final next = open.where((m) => !_autoTried.contains(m.id)).toList();
      if (next.isNotEmpty && !_busy) {
        final m = next.first;
        _autoTried.add(m.id);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _shift(m, today: true);
        });
      }
      return const SizedBox.shrink();
    }

    final m = open.first;
    final more = open.length - 1;
    return Container(
      key: const Key('missed-prompt'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: p.red.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Missed ${dateText(m.localDate)}',
            style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w800),
          ),
          Text(
            more > 0 ? 'A planned workout was not logged. $more more after this.' : 'A planned workout was not logged.',
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const Key('missed-log'),
                onPressed: _busy ? null : () => openWorkoutForDate(context, ref, m.localDate),
                child: const Text('Log on that day'),
              ),
              OutlinedButton(
                key: const Key('missed-next-open'),
                onPressed: _busy ? null : () => _shift(m, today: false),
                child: const Text('Next open day'),
              ),
              OutlinedButton(
                key: const Key('missed-today'),
                onPressed: _busy ? null : () => _shift(m, today: true),
                child: const Text('Shift to today'),
              ),
              TextButton(
                key: const Key('missed-keep'),
                onPressed: _busy ? null : () => ref.read(missedDismissalsProvider.notifier).dismiss(m.id),
                child: const Text('Keep missed'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
