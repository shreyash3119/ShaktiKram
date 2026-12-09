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
import '../../progress/data/progress_insights.dart';
import '../../progress/data/progress_providers.dart';
import '../../training/presentation/training_dialogs.dart' show ModalCard;
import '../data/lifestyle_models.dart';
import '../data/lifestyle_providers.dart';
import '../data/lifestyle_service.dart';
import 'body_fat_card.dart';
import '../data/health_sync_providers.dart';
import 'checkin_history.dart';
import 'health_sync_tile.dart';
import 'step_import_card.dart';
import 'steps_widgets.dart';

/// Lifestyle section: Overview, Recovery, Nutrition, Supplements and Activity. Everything is read from the phone and
/// saved through [LifestyleService] (local first, synced later). Wording stays observational, never medical advice.
/// Recovery readiness and other backend-calculated values are not worked out here: they come from the daily briefing.
class LifestyleScreen extends StatefulWidget {
  const LifestyleScreen({super.key});

  @override
  State<LifestyleScreen> createState() => _LifestyleScreenState();
}

class _LifestyleScreenState extends State<LifestyleScreen> {
  static const _tabs = [
    'Overview',
    'Recovery',
    'Nutrition',
    'Supplements',
    'Activity',
  ];
  int _tab = 0;

  void _go(int i) => setState(() => _tab = i);

  List<Widget> _content(int tab) {
    switch (tab) {
      case 1:
        return const [
          _SleepCard(),
          _CheckinCard(),
          CheckinHistoryCard(),
          _PainCard(),
          _InjuryRestrictionRows(),
          InfoLine('A log of how you feel. This is not medical advice.'),
        ];
      case 2:
        return const [
          _NutritionToday(),
          _TodaysMeals(),
          _LogMeal(),
          _SavedMeals(),
          _Targets(),
        ];
      case 3:
        return const [_SupplementsToday(), _AddSupplement()];
      case 4:
        return const [
          StepsSummaryCard(),
          _StepsActions(),
          _LogCardio(),
          _Hydration(),
        ];
      default:
        return [
          _StatTiles(onGo: _go),
          _RecoveryReadiness(onGo: _go),
          const _Hydration(),
          const BodyFatCard(),
          _QuickLog(onGo: _go),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'Lifestyle',
      subtitle: 'Recovery, nutrition and daily activity',
      trailing: SizedBox(
        width: 96,
        height: 48,
        child: FilledButton(
          key: const Key('lifestyle-log'),
          onPressed:
              () => showDialog<void>(
                context: context,
                builder: (_) => _LogMenu(onGo: _go),
              ),
          child: const Text('+ Log'),
        ),
      ),
      children: [
        UnderlineTabs(labels: _tabs, index: _tab, onChanged: _go),
        TabSlider(
          index: _tab,
          count: _tabs.length,
          onChanged: _go,
          builder: (i) => TabSlider.page(_content(i)),
        ),
      ],
    );
  }
}

/// What do you want to log? Each choice opens the place where that is logged.
class _LogMenu extends StatelessWidget {
  const _LogMenu({required this.onGo});

  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    Widget item(String label, VoidCallback go) => SizedBox(
      width: 150,
      child: AppButton(
        label,
        key: Key('log-$label'),
        height: 52,
        onPressed: () {
          Navigator.of(context).pop();
          go();
        },
      ),
    );
    return ModalCard(
      title: 'Log something',
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          item('Sleep', () => onGo(1)),
          item('Pain', () => onGo(1)),
          item('Meal', () => onGo(2)),
          item('Supplement', () => onGo(3)),
          item('Cardio', () => onGo(4)),
          item('Steps', () => onGo(4)),
          item(
            'Water',
            () => showDialog<void>(
              context: context,
              builder: (_) => const _OtherWaterDialog(),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- helpers ----

const _savedText = 'Saved on this phone. It will sync when online.';

String _today() => localStampOf(DateTime.now()).localDate;

double? _num(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

String _kg(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _cap(String s) =>
    s.isEmpty
        ? s
        : '${s[0].toUpperCase()}${s.substring(1).replaceAll('_', ' ')}';

/// Runs a save, shows the result as a message and tells the caller whether it worked.
Future<bool> _save(
  BuildContext context,
  Future<Object?> Function() action, {
  String ok = _savedText,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    messenger.showSnackBar(SnackBar(content: Text(ok)));
    return true;
  } on ArgumentError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
  return false;
}

Widget _gap([double h = 12]) => SizedBox(height: h);

/// A text box that clears itself when [resetKey] changes (after a save). Left-aligned, with an optional unit.
Widget _field(
  String hint,
  ValueChanged<String> onChanged, {
  Object? resetKey,
  TextInputType? keyboard,
  String initial = '',
  Key? fieldKey,
  String? suffix,
}) => FieldBox(
  key: ValueKey('$hint-$resetKey'),
  fieldKey: fieldKey,
  hint: hint,
  initial: initial,
  keyboard: keyboard,
  textAlign: TextAlign.start,
  suffix: suffix,
  onChanged: onChanged,
);

const _decimal = TextInputType.numberWithOptions(decimal: true);

/// A card with a title, an optional line under it, and its content.
class _Card extends StatelessWidget {
  const _Card({required this.title, this.sub, required this.children});

  final String title;
  final String? sub;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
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
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Square number buttons (1-5, 0-10), the selected one filled.
class _Squares extends StatelessWidget {
  const _Squares({
    required this.labels,
    required this.index,
    required this.onChanged,
    this.perRow,
    this.height = 54,
    this.gap = 10,
    this.keyPrefix,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final int? perRow;
  final double height;
  final double gap;
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return LayoutBuilder(
      builder: (_, c) {
        final n = perRow ?? labels.length;
        final w = (c.maxWidth - (n - 1) * gap) / n;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < labels.length; i++)
              SizedBox(
                width: w,
                height: height,
                child: InkWell(
                  key: keyPrefix == null ? null : Key('$keyPrefix-$i'),
                  onTap: () => onChanged(i),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == index ? p.primary : p.tile,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: i == index ? p.primary : p.divider,
                      ),
                    ),
                    child: Text(
                      labels[i],
                      style: TextStyle(
                        color: i == index ? p.onPrimary : p.text,
                        fontSize: 17,
                        fontWeight:
                            i == index ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A server answer's freshness line, shown only when the answer is old, offline or missing.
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
    return InsightStatusLine(
      snapshot: snapshot,
      onRefresh: () => ref.read(insightProvider(spec).notifier).refresh(),
    );
  }
}

String _timeText(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.hour)}:${two(l.minute)}';
}

// ---- Overview ----

class _StatTiles extends ConsumerWidget {
  const _StatTiles({required this.onGo});

  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final day = ref.watch(daySummaryProvider(_today())).valueOrNull;
    final targets = ref.watch(targetsProvider).valueOrNull;
    final stepTarget = day?.steps?.targetSteps ?? targets?.stepTarget;
    final steps = day?.steps?.steps;
    final water = day?.waterMl ?? 0;

    Widget tile(
      Key key,
      String label,
      String value,
      double? fill,
      String link,
      String note,
      int tab,
    ) => Expanded(
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          key: key,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(color: p.muted, fontSize: 15)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  color: p.text,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            MeterBar(
              value: (fill ?? 0).clamp(0, 1).toDouble(),
              trackColor: p.tile,
            ),
            const SizedBox(height: 10),
            LinkText(link, onTap: () => onGo(tab)),
            const SizedBox(height: 2),
            Text(note, style: TextStyle(color: p.muted, fontSize: 15)),
          ],
        ),
      ),
    );

    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(
                const Key('tile-sleep'),
                'Sleep',
                day == null || day.sleepSeconds == 0
                    ? '–'
                    : '${(day.sleepSeconds / 3600).toStringAsFixed(1)} h',
                null,
                'Log sleep',
                'Last night',
                1,
              ),
              const SizedBox(width: 12),
              tile(
                const Key('tile-meals'),
                'Meals',
                day == null
                    ? '0 / 0'
                    : '${day.mealsEaten} / ${day.mealsPlanned}',
                day == null || day.mealsPlanned == 0
                    ? null
                    : day.mealsEaten / day.mealsPlanned,
                targets?.caloriesKcal == null ? 'Set target' : 'Edit target',
                'Eaten',
                2,
              ),
            ],
          ),
        ),
        _gap(),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(
                const Key('tile-water'),
                'Water',
                '${(water / 1000).toStringAsFixed(1)} L',
                targets?.waterMl == null ? null : water / targets!.waterMl!,
                targets?.waterMl == null ? 'Set target' : 'Edit target',
                targets?.waterMl == null
                    ? 'Today'
                    : 'of ${(targets!.waterMl! / 1000).toStringAsFixed(1)} L',
                2,
              ),
              const SizedBox(width: 12),
              tile(
                const Key('tile-steps'),
                'Steps',
                steps == null ? '–' : '$steps',
                stepTarget == null || steps == null ? null : steps / stepTarget,
                stepTarget == null ? 'Set target' : 'Edit target',
                stepTarget == null ? 'Today' : 'of $stepTarget',
                2,
              ),
            ],
          ),
        ),
        _gap(),
      ],
    );
  }
}

/// Readiness as the server calculated it in the daily briefing, with how old that answer is. Nothing is worked out here.
class _RecoveryReadiness extends ConsumerWidget {
  const _RecoveryReadiness({required this.onGo});

  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = localStampOf(DateTime.now()).localDate;
    final result = ref.watch(dailyBriefingProvider(today));
    final readiness = result.briefing?.readiness;
    final deload = result.briefing?.deload;
    final checkin = ref.watch(checkinProvider(today)).valueOrNull;
    return _Card(
      title: 'Recovery and readiness',
      children: [
        if (readiness == null)
          Text(
            checkin == null
                ? 'No check-in today. A quick one gives a better summary.'
                : 'Checked in today. Readiness appears when the daily briefing updates.',
            style: TextStyle(color: p.muted, fontSize: 17, height: 1.3),
          )
        else ...[
          Text(
            _cap(readiness.level),
            key: const Key('lifestyle-readiness'),
            style: TextStyle(
              color: p.text,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          for (final line in readiness.reasoning) ...[
            const SizedBox(height: 6),
            Text(
              line,
              style: TextStyle(color: p.muted, fontSize: 15, height: 1.35),
            ),
          ],
        ],
        if (deload != null &&
            deload.level != 'none' &&
            deload.level != 'unknown') ...[
          const SizedBox(height: 10),
          Text(
            'Deload: ${deload.level.replaceAll('_', ' ')}',
            style: TextStyle(
              color: p.text,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        _gap(16),
        AppButton.primary(
          checkin == null ? 'Start check-in' : 'Update check-in',
          key: const Key('start-checkin'),
          height: 58,
          onPressed: () => onGo(1),
        ),
        _Problem(dailyBriefingSpec(today), result.snapshot),
      ],
    );
  }
}

class _QuickLog extends StatelessWidget {
  const _QuickLog({required this.onGo});

  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget chip(String label, int tab) => InkWell(
      key: Key('quick-$label'),
      onTap: () => onGo(tab),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: p.divider),
        ),
        child: Text(label, style: TextStyle(color: p.text, fontSize: 16)),
      ),
    );
    return _Card(
      title: 'Quick log',
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            chip('Sleep', 1),
            chip('Meal', 2),
            chip('Pain', 1),
            chip('Cardio', 4),
            chip('Steps', 4),
          ],
        ),
      ],
    );
  }
}

/// Water: +250, +500 or another amount, with the last few entries so a mistake can be removed.
class _Hydration extends ConsumerWidget {
  const _Hydration();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = _today();
    final logs =
        ref.watch(waterForProvider(today)).valueOrNull ?? const <WaterLog>[];
    final targets = ref.watch(targetsProvider).valueOrNull;
    final total = logs.fold<int>(0, (a, w) => a + w.amountMl);
    Future<void> add(int ml) =>
        _save(context, () => ref.read(lifestyleServiceProvider).addWater(ml));
    return _Card(
      title:
          targets?.waterMl == null
              ? 'Hydration · $total ml'
              : 'Hydration · $total / ${targets!.waterMl} ml',
      children: [
        Row(
          children: [
            Expanded(
              child: AppButton(
                '+250 ml',
                height: 58,
                onPressed: () => add(250),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton(
                '+500 ml',
                height: 58,
                onPressed: () => add(500),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton(
                'Other',
                key: const Key('water-other'),
                height: 58,
                onPressed:
                    () => showDialog<void>(
                      context: context,
                      builder: (_) => const _OtherWaterDialog(),
                    ),
              ),
            ),
          ],
        ),
        if (logs.isNotEmpty) ...[
          _gap(),
          RowList([
            for (final w in logs.reversed.take(3))
              RowItem(
                title: '${w.amountMl} ml',
                subtitle:
                    w.occurredAt == null ? null : _timeText(w.occurredAt!),
                trailing: 'Remove',
                onTap:
                    () => ref.read(lifestyleServiceProvider).deleteWater(w.id),
              ),
          ]),
        ],
      ],
    );
  }
}

class _OtherWaterDialog extends ConsumerStatefulWidget {
  const _OtherWaterDialog();

  @override
  ConsumerState<_OtherWaterDialog> createState() => _OtherWaterDialogState();
}

class _OtherWaterDialogState extends ConsumerState<_OtherWaterDialog> {
  String _ml = '';

  @override
  Widget build(BuildContext context) {
    return ModalCard(
      title: 'Add water',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FieldLabel('Amount'),
          _field(
            '250',
            (v) => _ml = v,
            keyboard: TextInputType.number,
            suffix: 'ml',
            fieldKey: const Key('water-amount'),
          ),
          _gap(16),
          AppButton.primary(
            'Add',
            key: const Key('water-add'),
            height: 56,
            onPressed: () async {
              final ml = int.tryParse(_ml.trim());
              if (ml == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter the amount in ml.')),
                );
                return;
              }
              if (await _save(
                    context,
                    () => ref.read(lifestyleServiceProvider).addWater(ml),
                  ) &&
                  context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
    );
  }
}

// ---- Recovery ----

class _SleepCard extends ConsumerStatefulWidget {
  const _SleepCard();

  @override
  ConsumerState<_SleepCard> createState() => _SleepCardState();
}

String _clockText(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _durationText(Duration d) =>
    '${d.inHours} h ${(d.inMinutes % 60).toString().padLeft(2, '0')} min';

/// Bed and wake times for a night that ends on [wakeDate]: bed time is the evening before when it is later than the wake time.
({DateTime bed, DateTime wake}) sleepTimes(
  String wakeDate,
  TimeOfDay bed,
  TimeOfDay wake,
) {
  final d = DateTime.parse(wakeDate);
  final w = DateTime(d.year, d.month, d.day, wake.hour, wake.minute);
  var b = DateTime(d.year, d.month, d.day, bed.hour, bed.minute);
  if (!b.isBefore(w)) b = b.subtract(const Duration(days: 1));
  return (bed: b, wake: w);
}

class _SleepCardState extends ConsumerState<_SleepCard> {
  String _date = _today();
  TimeOfDay _bed = const TimeOfDay(hour: 23, minute: 0);
  TimeOfDay _wake = const TimeOfDay(hour: 7, minute: 0);
  String _notes = '';
  int _quality = -1;
  bool _nap = false;
  int _reset = 0;

  Future<void> _pickTime(bool bed) async {
    final t = await showTimePicker(
      context: context,
      initialTime: bed ? _bed : _wake,
    );
    if (t != null && mounted) setState(() => bed ? _bed = t : _wake = t);
  }

  @override
  Widget build(BuildContext context) {
    final recent =
        ref.watch(recentSleepProvider).valueOrNull ?? const <SleepLog>[];
    final fromHealth = ref.watch(healthSleepIdsProvider);
    final times = sleepTimes(_date, _bed, _wake);
    final length = times.wake.difference(times.bed);
    return _Card(
      title: 'Sleep',
      sub: 'Add it by hand, or sync from Health Connect',
      children: [
        const HealthSyncTile(kind: 'sleep', what: 'sleep'),
        _gap(14),
        PlainDateRow(
          key: const Key('sleep-date'),
          label: 'Woke up on',
          value: _date,
          onTap: () async {
            final d = await _pickDate(context, _date);
            if (d != null && mounted) setState(() => _date = d);
          },
        ),
        _gap(8),
        PlainDateRow(
          key: const Key('sleep-bed'),
          label: 'Bedtime',
          value: _clockText(_bed),
          onTap: () => _pickTime(true),
        ),
        _gap(8),
        PlainDateRow(
          key: const Key('sleep-wake'),
          label: 'Wake time',
          value: _clockText(_wake),
          onTap: () => _pickTime(false),
        ),
        _gap(8),
        Text(
          'Duration ${_durationText(length)}',
          key: const Key('sleep-duration'),
          style: TextStyle(
            color: context.pal.text,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        _gap(14),
        const FieldLabel('Quality · 1 poor, 5 great'),
        _Squares(
          labels: const ['1', '2', '3', '4', '5'],
          index: _quality,
          keyPrefix: 'sleep-quality',
          onChanged: (i) => setState(() => _quality = i),
        ),
        _gap(14),
        PillTabs(
          labels: const ['Night', 'Nap'],
          index: _nap ? 1 : 0,
          container: true,
          onChanged: (i) => setState(() => _nap = i == 1),
        ),
        _gap(12),
        _field('Notes (optional)', (v) => _notes = v, resetKey: _reset),
        _gap(14),
        AppButton(
          'Save sleep',
          height: 56,
          onPressed: () async {
            if (times.wake.isAfter(DateTime.now())) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Wake time is in the future.')),
              );
              return;
            }
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .logSleep(
                    sleepAt: times.bed,
                    wakeAt: times.wake,
                    quality: _quality < 0 ? null : _quality + 1,
                    isNap: _nap,
                    notes: _notes,
                  ),
            );
            if (ok && mounted) {
              setState(() {
                _quality = -1;
                _notes = '';
                _reset++;
              });
            }
          },
        ),
        if (recent.isEmpty) ...[
          _gap(),
          const MutedText('No sleep recorded yet.'),
        ] else ...[
          _gap(),
          RowList([
            for (final s in recent.take(5))
              RowItem(
                key: Key('sleep-${s.id}'),
                title:
                    '${s.hours.toStringAsFixed(1)} h${s.isNap ? ' · nap' : ''} · ${fromHealth.contains(s.id) ? 'Health Connect' : 'Manual'}',
                subtitle: [
                  s.localDate,
                  if (s.sleepAt != null && s.wakeAt != null)
                    '${_clockText(TimeOfDay.fromDateTime(s.sleepAt!.toLocal()))} to ${_clockText(TimeOfDay.fromDateTime(s.wakeAt!.toLocal()))}',
                  if (s.quality != null) 'quality ${s.quality}',
                ].join(' · '),
                trailing: 'Remove',
                onTap:
                    () => ref.read(lifestyleServiceProvider).deleteSleep(s.id),
              ),
          ]),
        ],
      ],
    );
  }
}

class _CheckinCard extends ConsumerStatefulWidget {
  const _CheckinCard();

  @override
  ConsumerState<_CheckinCard> createState() => _CheckinCardState();
}

class _CheckinCardState extends ConsumerState<_CheckinCard> {
  static const _names = [
    'Energy',
    'Sleep quality',
    'Soreness',
    'Fatigue',
    'Motivation',
    'Stress',
  ];
  final List<int?> _values = List.filled(6, null);
  // Kept from today's saved check-in so saving again does not drop them; pain is logged in its own card.
  bool _pain = false;
  String _notes = '';
  String? _loadedFor;

  void _load(DailyCheckin? c, String day) {
    // Keyed by day too, so a form left open past midnight does not carry yesterday's ratings into the new day.
    final key = '$day|${c?.id ?? 'none'}';
    if (_loadedFor == key) return;
    final sameDay = _loadedFor?.startsWith('$day|') ?? false;
    _loadedFor = key;
    if (c == null) {
      if (!sameDay) {
        _values.fillRange(0, _values.length, null);
        _pain = false;
        _notes = '';
      }
      return;
    }
    _values
      ..[0] = c.energy
      ..[1] = c.sleepQuality
      ..[2] = c.soreness
      ..[3] = c.fatigue
      ..[4] = c.motivation
      ..[5] = c.stress;
    _pain = c.painFlag;
    _notes = c.notes ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final today = _today();
    final existing = ref.watch(checkinProvider(today)).valueOrNull;
    _load(existing, today);
    return _Card(
      title: 'Daily check-in',
      sub:
          existing == null
              ? 'Today · not saved yet. 1 is low, 5 is high.'
              : 'Today · saved. Saving again updates it. 1 is low, 5 is high.',
      children: [
        for (var i = 0; i < _names.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 128,
                  child: Text(
                    _names[i],
                    style: TextStyle(color: p.text, fontSize: 17),
                  ),
                ),
                Expanded(
                  child: _Squares(
                    labels: const ['1', '2', '3', '4', '5'],
                    index: (_values[i] ?? 0) - 1,
                    height: 46,
                    gap: 8,
                    keyPrefix: 'checkin-$i',
                    onChanged: (n) => setState(() => _values[i] = n + 1),
                  ),
                ),
              ],
            ),
          ),
        _gap(6),
        AppButton.primary(
          'Save check-in',
          height: 58,
          onPressed:
              () => _save(
                context,
                () => ref
                    .read(lifestyleServiceProvider)
                    .saveCheckin(
                      energy: _values[0],
                      sleepQuality: _values[1],
                      soreness: _values[2],
                      fatigue: _values[3],
                      motivation: _values[4],
                      stress: _values[5],
                      painFlag: _pain,
                      notes: _notes,
                    ),
              ),
        ),
      ],
    );
  }
}

class _PainCard extends ConsumerStatefulWidget {
  const _PainCard();

  @override
  ConsumerState<_PainCard> createState() => _PainCardState();
}

class _PainCardState extends ConsumerState<_PainCard> {
  int _region = -1;
  int _level = -1;
  int _effect = 0;
  int _side = 3; // not applicable
  static const _effects = [
    'none',
    'minor',
    'limited_movement',
    'stopped_training',
  ];
  static const _effectHelp = [
    'No effect: you trained as planned.',
    'Minor: slightly uncomfortable, but you trained.',
    'Limited: it limited a movement or the weight you used.',
    'Stopped: it made you stop training.',
  ];
  static const _sideNames = ['Left', 'Right', 'Both', 'Not applicable'];

  String _painLine(PainEntry e, Map<String, String> names) {
    final side = e.side == 'not_applicable' ? '' : '${_cap(e.side)} ';
    return '$side${names[e.bodyRegionId] ?? 'Body area'} · ${e.level}/10';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final regions =
        ref.watch(bodyRegionsProvider).valueOrNull ?? const <BodyRegion>[];
    final recent =
        ref.watch(recentPainProvider).valueOrNull ?? const <PainEntry>[];
    final names = {for (final r in regions) r.id: r.name};
    return _Card(
      title: 'Pain check-in',
      sub: 'Pain level · 0 none, 10 worst',
      children: [
        _Squares(
          labels: [for (var i = 0; i <= 10; i++) '$i'],
          index: _level,
          perRow: 6,
          keyPrefix: 'pain-level',
          onChanged: (i) => setState(() => _level = i),
        ),
        _gap(16),
        const FieldLabel('Where does it hurt?'),
        const MutedText(
          'Choose the body area. These are the same areas used for injuries.',
        ),
        _gap(8),
        if (regions.isEmpty)
          const MutedText('Body areas appear after the first sync.')
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < regions.length; i++)
                InkWell(
                  key: Key('pain-region-$i'),
                  onTap: () => setState(() => _region = i),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: i == _region ? p.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: i == _region ? p.primary : p.divider,
                      ),
                    ),
                    child: Text(
                      regions[i].name,
                      style: TextStyle(
                        color: i == _region ? p.onPrimary : p.text,
                        fontSize: 15,
                        fontWeight:
                            i == _region ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        _gap(16),
        const FieldLabel('Which side?'),
        PillTabs(
          labels: _sideNames,
          index: _side,
          container: true,
          layout: PillLayout.scroll,
          onChanged: (i) => setState(() => _side = i),
        ),
        _gap(16),
        const FieldLabel('Effect on training'),
        PillTabs(
          labels: const ['None', 'Minor', 'Limited', 'Stopped'],
          index: _effect,
          container: true,
          onChanged: (i) => setState(() => _effect = i),
        ),
        const SizedBox(height: 6),
        Text(
          _effectHelp[_effect],
          key: const Key('pain-effect-help'),
          style: TextStyle(color: p.muted, fontSize: 14),
        ),
        _gap(14),
        AppButton(
          'Save pain entry',
          height: 56,
          onPressed: () async {
            if (_region < 0 || _region >= regions.length || _level < 0) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Pick the body area and the level.'),
                ),
              );
              return;
            }
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .logPain(
                    bodyRegionId: regions[_region].id,
                    level: _level,
                    side: bodySides[_side],
                    effectOnTraining: _effects[_effect],
                  ),
            );
            if (ok && mounted) {
              setState(() {
                _region = -1;
                _level = -1;
                _effect = 0;
                _side = 3;
              });
            }
          },
        ),
        if (recent.isNotEmpty) ...[
          _gap(),
          RowList([
            for (final e in recent.take(3))
              RowItem(
                title: _painLine(e, names),
                subtitle:
                    '${e.localDate} · effect: ${_cap(e.effectOnTraining)}',
              ),
          ]),
          if (recent.length > 3)
            LinkText(
              'All entries ›',
              onTap:
                  () => showDialog<void>(
                    context: context,
                    builder:
                        (_) => ModalCard(
                          title: 'Pain entries',
                          child: RowList([
                            for (final e in recent)
                              RowItem(
                                title: _painLine(e, names),
                                subtitle:
                                    '${e.localDate} · effect: ${_cap(e.effectOnTraining)}',
                              ),
                          ]),
                        ),
                  ),
            ),
        ],
      ],
    );
  }
}

/// Two rows, Injuries and Restrictions, each opening a dialog where they are listed and added.
class _InjuryRestrictionRows extends ConsumerWidget {
  const _InjuryRestrictionRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final injuries =
        ref.watch(allInjuriesProvider).valueOrNull ?? const <Injury>[];
    final active = injuries.where((i) => !i.isResolved).length;
    final resolved = injuries.length - active;
    final list =
        ref.watch(allRestrictionsProvider).valueOrNull ??
        const <ExerciseRestriction>[];
    final today = _today();
    final inForce = list.where((r) => r.isActiveOn(today)).length;
    final ended = list.length - inForce;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        child: RowList([
          RowItem(
            key: const Key('injuries-row'),
            title: 'Injuries',
            subtitle:
                injuries.isEmpty
                    ? 'No injuries recorded'
                    : '$active active${resolved == 0 ? '' : ' · $resolved resolved'}',
            trailing: 'Open ›',
            onTap:
                () => showDialog<void>(
                  context: context,
                  builder:
                      (_) => const ModalCard(
                        title: 'Injuries',
                        child: _InjuriesBody(),
                      ),
                ),
          ),
          RowItem(
            key: const Key('restrictions-row'),
            title: 'Restrictions',
            subtitle:
                list.isEmpty
                    ? 'Movements you avoid or modify'
                    : '$inForce in force${ended == 0 ? '' : ' · $ended ended'}',
            trailing: 'Open ›',
            onTap:
                () => showDialog<void>(
                  context: context,
                  builder:
                      (_) => const ModalCard(
                        title: 'Restrictions',
                        child: _RestrictionsBody(),
                      ),
                ),
          ),
        ]),
      ),
    );
  }
}

Future<String?> _pickDate(BuildContext context, String current) async {
  final initial = DateTime.tryParse(current) ?? DateTime.now();
  final d = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime.now(),
  );
  return d == null ? null : localStampOf(d).localDate;
}

String _injuryLine(Injury i, Map<String, String> names) => [
  names[i.bodyRegionId] ?? 'Body area',
  if (i.side != 'not_applicable') _cap(i.side),
  'since ${i.startDate}',
  if (i.severity != null) _cap(i.severity!),
].join(' · ');

class _InjuriesBody extends ConsumerStatefulWidget {
  const _InjuriesBody();

  @override
  ConsumerState<_InjuriesBody> createState() => _InjuriesBodyState();
}

class _InjuriesBodyState extends ConsumerState<_InjuriesBody> {
  String _name = '';
  String _type = '';
  String _notes = '';
  String _start = _today();
  int _region = -1;
  int _severity = -1;
  int _side = 3;
  int _reset = 0;
  static const _severities = ['mild', 'moderate', 'severe'];
  static const _sideNames = ['Left', 'Right', 'Both', 'Not applicable'];

  void _open(Injury i) => showDialog<void>(
    context: context,
    builder: (_) => _InjuryDetail(injuryId: i.id),
  );

  Widget _list(List<Injury> items, Map<String, String> names, String empty) {
    if (items.isEmpty) return MutedText(empty);
    return RowList([
      for (final i in items)
        RowItem(
          key: Key('injury-${i.id}'),
          title: i.name,
          subtitle:
              i.isResolved && i.resolvedOn != null
                  ? '${_injuryLine(i, names)} · resolved ${i.resolvedOn}'
                  : _injuryLine(i, names),
          trailing: _cap(i.status),
          onTap: () => _open(i),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allInjuriesProvider).valueOrNull ?? const <Injury>[];
    final regions =
        ref.watch(bodyRegionsProvider).valueOrNull ?? const <BodyRegion>[];
    final names = {for (final r in regions) r.id: r.name};
    final active = [
      for (final i in all)
        if (!i.isResolved) i,
    ];
    final resolved = [
      for (final i in all)
        if (i.isResolved) i,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('Active'),
        _list(active, names, 'No active injuries.'),
        _gap(),
        const FieldLabel('Resolved'),
        _list(
          resolved,
          names,
          'Nothing resolved yet. Resolved injuries stay here.',
        ),
        _gap(),
        const FieldLabel('Add an injury'),
        _field(
          'What is it? (e.g. Sore left knee)',
          (v) => _name = v,
          resetKey: _reset,
        ),
        _gap(10),
        _field(
          'Type (optional, e.g. strain)',
          (v) => _type = v,
          resetKey: _reset,
        ),
        _gap(10),
        const FieldLabel('Body area'),
        if (regions.isEmpty)
          const MutedText('Body areas appear after the first sync.')
        else
          PillTabs(
            labels: [for (final r in regions) r.name],
            index: _region,
            layout: PillLayout.scroll,
            onChanged: (i) => setState(() => _region = i),
          ),
        _gap(10),
        const FieldLabel('Side'),
        PillTabs(
          labels: _sideNames,
          index: _side,
          layout: PillLayout.scroll,
          onChanged: (i) => setState(() => _side = i),
        ),
        _gap(10),
        const FieldLabel('Severity'),
        PillTabs(
          labels: const ['Mild', 'Moderate', 'Severe'],
          index: _severity,
          onChanged: (i) => setState(() => _severity = i),
        ),
        _gap(10),
        _field('Notes (optional)', (v) => _notes = v, resetKey: _reset),
        _gap(10),
        PlainDateRow(
          key: const Key('injury-start'),
          label: 'Started',
          value: _start,
          onTap: () async {
            final d = await _pickDate(context, _start);
            if (d != null && mounted) setState(() => _start = d);
          },
        ),
        _gap(),
        AppButton(
          'Save injury',
          onPressed: () async {
            if (_region < 0 || _region >= regions.length) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Pick the body area.')),
              );
              return;
            }
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .addInjury(
                    name: _name,
                    bodyRegionId: regions[_region].id,
                    side: bodySides[_side],
                    injuryType: _type,
                    severity: _severity < 0 ? null : _severities[_severity],
                    startDate: _start,
                    notes: _notes,
                  ),
            );
            if (ok && mounted) {
              setState(() {
                _name = _type = _notes = '';
                _start = _today();
                _region = -1;
                _severity = -1;
                _side = 3;
                _reset++;
              });
            }
          },
        ),
      ],
    );
  }
}

/// A tappable "Label  value" row for a date.
class PlainDateRow extends StatelessWidget {
  const PlainDateRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: p.tile,
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Row(
          children: [
            Text(label, style: TextStyle(color: p.muted, fontSize: 16)),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                color: p.text,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.calendar_today_outlined, size: 18, color: p.muted),
          ],
        ),
      ),
    );
  }
}

/// One injury: its details, status buttons, a note box, and the dated history of updates.
class _InjuryDetail extends ConsumerStatefulWidget {
  const _InjuryDetail({required this.injuryId});

  final String injuryId;

  @override
  ConsumerState<_InjuryDetail> createState() => _InjuryDetailState();
}

class _InjuryDetailState extends ConsumerState<_InjuryDetail> {
  String _note = '';
  int _reset = 0;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final injury =
        (ref.watch(allInjuriesProvider).valueOrNull ?? const <Injury>[])
            .where((i) => i.id == widget.injuryId)
            .firstOrNull;
    final regions =
        ref.watch(bodyRegionsProvider).valueOrNull ?? const <BodyRegion>[];
    final names = {for (final r in regions) r.id: r.name};
    final updates =
        ref.watch(injuryUpdatesProvider(widget.injuryId)).valueOrNull ??
        const <InjuryUpdate>[];
    if (injury == null) {
      return const ModalCard(title: 'Injury', child: MutedText('Not found.'));
    }
    Future<void> change(String status) => _save(
      context,
      () => ref
          .read(lifestyleServiceProvider)
          .updateInjury(injury.id, status: status),
    ).then((_) {});
    return ModalCard(
      title: injury.name,
      subtitle: _injuryLine(injury, names),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (injury.injuryType != null)
            Text(
              'Type: ${injury.injuryType}',
              style: TextStyle(color: p.muted, fontSize: 15),
            ),
          if (injury.notes != null) ...[
            const SizedBox(height: 4),
            Text(injury.notes!, style: TextStyle(color: p.muted, fontSize: 15)),
          ],
          if (injury.isResolved && injury.resolvedOn != null) ...[
            const SizedBox(height: 4),
            Text(
              'Resolved on ${injury.resolvedOn}',
              style: TextStyle(color: p.green, fontSize: 15),
            ),
          ],
          _gap(),
          const FieldLabel('Status'),
          PillTabs(
            labels: const ['Active', 'Recovering', 'Resolved'],
            index: const [
              'active',
              'recovering',
              'resolved',
            ].indexOf(injury.status),
            container: true,
            layout: PillLayout.scroll,
            onChanged:
                (i) => change(const ['active', 'recovering', 'resolved'][i]),
          ),
          _gap(),
          const FieldLabel('Add a note'),
          _field('How is it now?', (v) => _note = v, resetKey: _reset),
          _gap(10),
          AppButton(
            'Save note',
            onPressed: () async {
              final ok = await _save(
                context,
                () => ref
                    .read(lifestyleServiceProvider)
                    .updateInjury(injury.id, note: _note),
              );
              if (ok && mounted) {
                setState(() {
                  _note = '';
                  _reset++;
                });
              }
            },
          ),
          _gap(),
          const FieldLabel('History'),
          if (updates.isEmpty)
            const MutedText(
              'No updates yet. Changes of status, severity and notes are kept here.',
            )
          else
            RowList([
              for (final u in updates)
                RowItem(
                  title: [
                    if (u.status != null) _cap(u.status!),
                    if (u.severity != null) _cap(u.severity!),
                    if (u.status == null && u.severity == null) 'Note',
                  ].join(' · '),
                  subtitle: [
                    u.localDate,
                    if (u.note != null) u.note!,
                  ].join(' · '),
                ),
            ]),
        ],
      ),
    );
  }
}

class _RestrictionsBody extends ConsumerStatefulWidget {
  const _RestrictionsBody();

  @override
  ConsumerState<_RestrictionsBody> createState() => _RestrictionsBodyState();
}

class _RestrictionsBodyState extends ConsumerState<_RestrictionsBody> {
  String _movement = '';
  String _reason = '';
  String _start = _today();
  int _kind = 0;
  int _injury = 0; // 0 = none
  int _reset = 0;
  static const _kinds = ['uncomfortable', 'avoid', 'modify'];
  static const _kindHelp = [
    'Uncomfortable: it feels wrong or hurts, but you can still do it.',
    'Avoid: do not do this movement for now.',
    'Modify: do it with changes (lighter, shorter range, other grip).',
  ];

  Future<void> _end(ExerciseRestriction r) async {
    final yes = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text('End “${r.movement ?? 'restriction'}”?'),
            content: const Text(
              'It stays in the history with today as its end date.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('End it'),
              ),
            ],
          ),
    );
    if (yes != true || !mounted) return;
    await _save(
      context,
      () => ref.read(lifestyleServiceProvider).endRestriction(r.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all =
        ref.watch(allRestrictionsProvider).valueOrNull ??
        const <ExerciseRestriction>[];
    final injuries =
        (ref.watch(allInjuriesProvider).valueOrNull ?? const <Injury>[])
            .where((i) => !i.isResolved)
            .toList();
    final regions =
        ref.watch(bodyRegionsProvider).valueOrNull ?? const <BodyRegion>[];
    final regionNames = {for (final r in regions) r.id: r.name};
    final injuryById = {
      for (final i
          in ref.watch(allInjuriesProvider).valueOrNull ?? const <Injury>[])
        i.id: i,
    };
    final today = _today();
    final inForce = [
      for (final r in all)
        if (r.isActiveOn(today)) r,
    ];
    final ended = [
      for (final r in all)
        if (!r.isActiveOn(today)) r,
    ];
    String line(ExerciseRestriction r) {
      final inj = r.injuryId == null ? null : injuryById[r.injuryId];
      return [
        _cap(r.kind),
        if (inj != null) regionNames[inj.bodyRegionId] ?? inj.name,
        r.activeTo == null || r.activeTo!.compareTo(today) > 0
            ? 'since ${r.activeFrom}'
            : '${r.activeFrom} to ${r.activeTo}',
        if (r.note != null) r.note!,
      ].join(' · ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const MutedText(
          'Movements you avoid or modify. They are recorded here; matching them to exercises comes later.',
        ),
        _gap(10),
        const FieldLabel('In force'),
        if (inForce.isEmpty)
          const MutedText('None in force.')
        else
          RowList([
            for (final r in inForce)
              RowItem(
                key: Key('restriction-${r.id}'),
                title: r.movement ?? 'Exercise restriction',
                subtitle: line(r),
                trailing: 'End',
                onTap: () => _end(r),
              ),
          ]),
        _gap(),
        const FieldLabel('Ended'),
        if (ended.isEmpty)
          const MutedText('Nothing ended yet. Ended restrictions stay here.')
        else
          RowList([
            for (final r in ended)
              RowItem(
                key: Key('restriction-${r.id}'),
                title: r.movement ?? 'Exercise restriction',
                subtitle: line(r),
              ),
          ]),
        _gap(),
        const FieldLabel('Add a restriction'),
        _field(
          'Movement (e.g. deep squat)',
          (v) => _movement = v,
          resetKey: _reset,
        ),
        _gap(10),
        PillTabs(
          labels: const ['Uncomfortable', 'Avoid', 'Modify'],
          index: _kind,
          layout: PillLayout.scroll,
          onChanged: (i) => setState(() => _kind = i),
        ),
        const SizedBox(height: 6),
        Text(
          _kindHelp[_kind],
          key: const Key('restriction-kind-help'),
          style: TextStyle(color: context.pal.muted, fontSize: 14),
        ),
        _gap(10),
        _field('Reason (optional)', (v) => _reason = v, resetKey: _reset),
        if (injuries.isNotEmpty) ...[
          _gap(10),
          const FieldLabel('Because of an injury? (sets the body area)'),
          PillTabs(
            labels: ['None', for (final i in injuries) i.name],
            index: _injury,
            layout: PillLayout.scroll,
            onChanged: (i) => setState(() => _injury = i),
          ),
        ],
        _gap(10),
        PlainDateRow(
          key: const Key('restriction-start'),
          label: 'From',
          value: _start,
          onTap: () async {
            final d = await _pickDate(context, _start);
            if (d != null && mounted) setState(() => _start = d);
          },
        ),
        _gap(),
        AppButton(
          'Add restriction',
          onPressed: () async {
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .addRestriction(
                    kind: _kinds[_kind],
                    movement: _movement,
                    note: _reason,
                    injuryId:
                        _injury == 0 || _injury > injuries.length
                            ? null
                            : injuries[_injury - 1].id,
                    activeFrom: _start,
                  ),
            );
            if (ok && mounted) {
              setState(() {
                _movement = _reason = '';
                _start = _today();
                _injury = 0;
                _reset++;
              });
            }
          },
        ),
      ],
    );
  }
}

// ---- Nutrition ----

/// What today's eaten meals add up to, from the saved meals (never recalculated on the server).
({double kcal, double protein, bool estimated}) _nutritionTotals(
  List<MealPlanEntry> plan,
  Map<String, Meal> meals,
) {
  var kcal = 0.0;
  var protein = 0.0;
  var estimated = false;
  for (final e in plan.where((e) => e.status != 'planned')) {
    final m =
        meals[e.status == 'replaced'
            ? (e.replacedByMealId ?? e.mealId)
            : e.mealId];
    if (m == null) continue;
    kcal += (m.caloriesKcal ?? 0) * e.servings;
    protein += (m.proteinG ?? 0) * e.servings;
    estimated = estimated || m.isEstimate;
  }
  return (kcal: kcal, protein: protein, estimated: estimated);
}

class _NutritionToday extends ConsumerWidget {
  const _NutritionToday();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final plan =
        ref.watch(mealPlanForProvider(_today())).valueOrNull ??
        const <MealPlanEntry>[];
    final meals = {
      for (final m in ref.watch(mealsProvider).valueOrNull ?? const <Meal>[])
        m.id: m,
    };
    final targets = ref.watch(targetsProvider).valueOrNull;
    final t = _nutritionTotals(plan, meals);
    Widget stat(String value, String note, Key key) => Expanded(
      child: Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              color: p.text,
              fontSize: 28,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(note, style: TextStyle(color: p.muted, fontSize: 16)),
        ],
      ),
    );
    final kcalTarget = targets?.caloriesKcal;
    return _Card(
      title: 'Today',
      children: [
        Row(
          children: [
            stat(
              '${_kg(t.kcal)} kcal',
              kcalTarget == null
                  ? 'No target set'
                  : 'of ${_kg(kcalTarget)} kcal',
              const Key('nutrition-kcal'),
            ),
            stat(
              '${_kg(t.protein)} g',
              targets?.proteinG == null
                  ? 'Protein'
                  : 'Protein · of ${_kg(targets!.proteinG!)} g',
              const Key('nutrition-protein'),
            ),
          ],
        ),
        _gap(14),
        MeterBar(
          value:
              kcalTarget == null || kcalTarget == 0
                  ? 0
                  : (t.kcal / kcalTarget).clamp(0, 1).toDouble(),
          trackColor: p.tile,
        ),
        if (t.estimated) ...[
          _gap(8),
          const MutedText('Includes estimates.', size: 14),
        ],
      ],
    );
  }
}

class _TodaysMeals extends ConsumerWidget {
  const _TodaysMeals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan =
        ref.watch(mealPlanForProvider(_today())).valueOrNull ??
        const <MealPlanEntry>[];
    final meals = {
      for (final m in ref.watch(mealsProvider).valueOrNull ?? const <Meal>[])
        m.id: m,
    };
    return _Card(
      title: 'Today’s meals',
      children: [
        if (plan.isEmpty)
          const NoteRow('No meals yet. Add one below.')
        else ...[
          RowList([
            for (final e in plan)
              RowItem(
                title: '${_cap(e.slot)} · ${meals[e.mealId]?.title ?? 'Meal'}',
                subtitle:
                    e.servings == 1 ? null : '${_kg(e.servings)} servings',
                trailing: _cap(e.status),
                onTap:
                    () => _save(
                      context,
                      () => ref
                          .read(lifestyleServiceProvider)
                          .setMealStatus(
                            e.id,
                            status: e.status == 'eaten' ? 'planned' : 'eaten',
                          ),
                    ),
              ),
          ]),
          _gap(8),
          const MutedText('Tap a meal to mark it eaten.', size: 14),
        ],
      ],
    );
  }
}

class _LogMeal extends ConsumerStatefulWidget {
  const _LogMeal();

  @override
  ConsumerState<_LogMeal> createState() => _LogMealState();
}

class _LogMealState extends ConsumerState<_LogMeal> {
  String _title = '';
  String _kcal = '';
  String _protein = '';
  int _category = 0;
  bool _estimate = false;
  int _reset = 0;

  Future<void> _run({required bool eaten}) async {
    final svc = ref.read(lifestyleServiceProvider);
    final category = mealCategories[_category];
    final ok = await _save(context, () async {
      final id = await svc.saveMeal(
        title: _title,
        category: category,
        caloriesKcal: _num(_kcal),
        proteinG: _num(_protein),
        isEstimate: _estimate,
      );
      if (eaten) await svc.logMealEaten(slot: category, mealId: id);
      return null;
    });
    if (ok && mounted) {
      setState(() {
        _title = '';
        _kcal = '';
        _protein = '';
        _reset++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Add a meal',
      children: [
        const FieldLabel('Meal name'),
        _field(
          'e.g. Chicken and rice',
          (v) => _title = v,
          resetKey: _reset,
          fieldKey: const Key('meal-title'),
        ),
        _gap(14),
        PillTabs(
          labels: [for (final c in mealCategories) _cap(c)],
          index: _category,
          container: true,
          onChanged: (i) => setState(() => _category = i),
        ),
        _gap(14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Calories'),
                  _field(
                    '0',
                    (v) => _kcal = v,
                    keyboard: _decimal,
                    suffix: 'kcal',
                    resetKey: _reset,
                    fieldKey: const Key('meal-kcal'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Protein'),
                  _field(
                    '0',
                    (v) => _protein = v,
                    keyboard: _decimal,
                    suffix: 'g',
                    resetKey: _reset,
                  ),
                ],
              ),
            ),
          ],
        ),
        _gap(14),
        const FieldLabel('Nutrition values'),
        PillTabs(
          labels: const ['Exact', 'Estimated'],
          index: _estimate ? 1 : 0,
          container: true,
          onChanged: (i) => setState(() => _estimate = i == 1),
        ),
        _gap(16),
        AppButton.primary(
          'Save meal',
          height: 58,
          onPressed: () => _run(eaten: false),
        ),
        _gap(10),
        AppButton(
          'Save and log as eaten',
          height: 58,
          onPressed: () => _run(eaten: true),
        ),
      ],
    );
  }
}

/// Meals saved before, to plan again today. Not shown until there is one.
class _SavedMeals extends ConsumerWidget {
  const _SavedMeals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meals = ref.watch(mealsProvider).valueOrNull ?? const <Meal>[];
    if (meals.isEmpty) return const SizedBox.shrink();
    return _Card(
      title: 'Saved meals',
      children: [
        RowList([
          for (final m in meals)
            RowItem(
              title: m.title,
              subtitle: [
                _cap(m.category),
                if (m.caloriesKcal != null) '${_kg(m.caloriesKcal!)} kcal',
                if (m.proteinG != null) '${_kg(m.proteinG!)} g protein',
                if (m.isEstimate) 'estimate',
              ].join(' · '),
              trailing: 'Plan today ›',
              onTap:
                  () => _save(
                    context,
                    () => ref
                        .read(lifestyleServiceProvider)
                        .planMeal(slot: m.category, mealId: m.id),
                  ),
            ),
        ]),
      ],
    );
  }
}

class _Targets extends ConsumerStatefulWidget {
  const _Targets();

  @override
  ConsumerState<_Targets> createState() => _TargetsState();
}

class _TargetsState extends ConsumerState<_Targets> {
  String _protein = '';
  String _kcal = '';
  String _water = '';
  String _steps = '';
  int _reset = 0;

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(targetsProvider).valueOrNull;
    // The box shows today's target as its hint, or a dash.
    String hint(num? v) => v == null ? '–' : _kg(v.toDouble());
    Widget labeled(String label, Widget field) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [FieldLabel(label), field],
      ),
    );
    return _Card(
      title: 'Targets',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labeled(
              'Protein',
              _field(
                hint(t?.proteinG),
                (v) => _protein = v,
                keyboard: _decimal,
                suffix: 'g',
                resetKey: _reset,
                fieldKey: const Key('target-protein'),
              ),
            ),
            const SizedBox(width: 12),
            labeled(
              'Calories',
              _field(
                hint(t?.caloriesKcal),
                (v) => _kcal = v,
                keyboard: _decimal,
                suffix: 'kcal',
                resetKey: _reset,
              ),
            ),
          ],
        ),
        _gap(12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labeled(
              'Water',
              _field(
                hint(t?.waterMl),
                (v) => _water = v,
                keyboard: TextInputType.number,
                suffix: 'ml',
                resetKey: _reset,
              ),
            ),
            const SizedBox(width: 12),
            labeled(
              'Steps',
              _field(
                hint(t?.stepTarget),
                (v) => _steps = v,
                keyboard: TextInputType.number,
                resetKey: _reset,
              ),
            ),
          ],
        ),
        _gap(14),
        AppButton(
          'Save targets',
          height: 56,
          onPressed: () async {
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .setTargets(
                    proteinG: _num(_protein),
                    caloriesKcal: _num(_kcal),
                    waterMl: int.tryParse(_water.trim()),
                    stepTarget: int.tryParse(_steps.trim()),
                  ),
            );
            if (ok && mounted) {
              setState(() {
                _protein = _kcal = _water = _steps = '';
                _reset++;
              });
            }
          },
        ),
        _gap(10),
        const MutedText(
          'Only filled boxes change. Earlier targets stay in history.',
          size: 15,
        ),
      ],
    );
  }
}

// ---- Supplements ----

class _SupplementsToday extends ConsumerWidget {
  const _SupplementsToday();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supplements =
        ref.watch(supplementsProvider).valueOrNull ?? const <Supplement>[];
    final logs =
        ref.watch(supplementLogsForProvider(_today())).valueOrNull ??
        const <SupplementLog>[];
    return _Card(
      title: 'Supplements today',
      children: [
        if (supplements.isEmpty)
          const NoteRow('None added yet.')
        else
          for (final s in supplements)
            _SupplementRow(
              supplement: s,
              logs: [
                for (final l in logs)
                  if (l.supplementId == s.id) l,
              ],
            ),
      ],
    );
  }
}

class _SupplementRow extends ConsumerWidget {
  const _SupplementRow({required this.supplement, required this.logs});

  final Supplement supplement;
  final List<SupplementLog> logs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final phase = ref.watch(supplementPhaseProvider(supplement.id)).valueOrNull;
    final svc = ref.read(lifestyleServiceProvider);
    final taken = logs.where((l) => l.outcome == 'taken').length;
    final dose =
        phase?.doseAmount == null
            ? null
            : '${_kg(phase!.doseAmount!)} ${phase.doseUnit ?? ''}'.trim();
    final status = phase?.status ?? 'active';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            supplement.name,
            style: TextStyle(
              color: p.text,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            [
              if (dose != null) dose,
              '${phase?.timesPerDay ?? 1}× a day',
              _cap(status),
              '$taken taken today',
            ].join(' · '),
            style: TextStyle(color: p.muted, fontSize: 14),
          ),
          _gap(8),
          Row(
            children: [
              Expanded(
                child: AppButton.primary(
                  'Taken',
                  height: 44,
                  onPressed:
                      status != 'active'
                          ? null
                          : () => _save(
                            context,
                            () => svc.logSupplement(supplement.id),
                          ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  'Skipped',
                  height: 44,
                  onPressed:
                      status != 'active'
                          ? null
                          : () => _save(
                            context,
                            () => svc.logSupplement(
                              supplement.id,
                              outcome: 'skipped',
                            ),
                          ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  status == 'active' ? 'Pause' : 'Resume',
                  height: 44,
                  onPressed:
                      () => _save(
                        context,
                        () => svc.changeSupplementPhase(
                          supplement.id,
                          status: status == 'active' ? 'paused' : 'active',
                        ),
                      ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddSupplement extends ConsumerStatefulWidget {
  const _AddSupplement();

  @override
  ConsumerState<_AddSupplement> createState() => _AddSupplementState();
}

class _AddSupplementState extends ConsumerState<_AddSupplement> {
  String _name = '';
  String _dose = '';
  String _unit = '';
  int _times = 0;
  int _reset = 0;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Add a supplement',
      sub: 'Your own schedule. Nothing here is a recommendation.',
      children: [
        const FieldLabel('Name'),
        _field(
          'e.g. Creatine',
          (v) => _name = v,
          resetKey: _reset,
          fieldKey: const Key('supplement-name'),
        ),
        _gap(14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Dose'),
                  _field(
                    '5',
                    (v) => _dose = v,
                    keyboard: _decimal,
                    resetKey: _reset,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Unit'),
                  _field('g, mg…', (v) => _unit = v, resetKey: _reset),
                ],
              ),
            ),
          ],
        ),
        _gap(14),
        const FieldLabel('Times per day'),
        _Squares(
          labels: const ['1', '2', '3', '4'],
          index: _times,
          keyPrefix: 'times',
          onChanged: (i) => setState(() => _times = i),
        ),
        _gap(16),
        AppButton.primary(
          'Save supplement',
          height: 58,
          onPressed: () async {
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .addSupplement(
                    name: _name,
                    doseAmount: _num(_dose),
                    doseUnit: _unit,
                    timesPerDay: _times + 1,
                  ),
            );
            if (ok && mounted) {
              setState(() {
                _name = _dose = _unit = '';
                _reset++;
              });
            }
          },
        ),
      ],
    );
  }
}

// ---- Activity ----

/// One short row under the Steps card: the Health Connect tile and the Manual log button.
class _StepsActions extends StatelessWidget {
  const _StepsActions();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 62,
      child: Row(
        children: [
          Expanded(child: StepImportCard()),
          SizedBox(width: 10),
          SizedBox(width: 132, child: ManualLogButton()),
        ],
      ),
    );
  }
}

class _LogCardio extends ConsumerStatefulWidget {
  const _LogCardio();

  @override
  ConsumerState<_LogCardio> createState() => _LogCardioState();
}

class _LogCardioState extends ConsumerState<_LogCardio> {
  int _activity = 0;
  int _intensity = -1;
  String _custom = '';
  String _minutes = '';
  String _km = '';
  String _kcal = '';
  String _notes = '';
  String _date = _today();
  int _reset = 0;
  static const _intensities = ['low', 'moderate', 'high'];

  @override
  Widget build(BuildContext context) {
    final recent =
        ref.watch(recentCardioProvider).valueOrNull ?? const <CardioSession>[];
    final isCustom = cardioActivities[_activity] == 'custom';
    return _Card(
      title: 'Log cardio',
      sub: 'Add it by hand, or sync from Health Connect',
      children: [
        const HealthSyncTile(kind: 'cardio', what: 'workouts'),
        _gap(14),
        PillTabs(
          labels: [for (final a in cardioActivities) _cap(a)],
          index: _activity,
          container: true,
          layout: PillLayout.scroll,
          onChanged: (i) => setState(() => _activity = i),
        ),
        if (isCustom) ...[
          _gap(12),
          const FieldLabel('Activity name'),
          _field('e.g. Rowing', (v) => _custom = v, resetKey: _reset),
        ],
        _gap(12),
        PlainDateRow(
          key: const Key('cardio-date'),
          label: 'Date',
          value: _date,
          onTap: () async {
            final d = await _pickDate(context, _date);
            if (d != null && mounted) setState(() => _date = d);
          },
        ),
        _gap(14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Duration'),
                  _field(
                    '0',
                    (v) => _minutes = v,
                    keyboard: _decimal,
                    suffix: 'min',
                    resetKey: _reset,
                    fieldKey: const Key('cardio-minutes'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Distance'),
                  _field(
                    'optional',
                    (v) => _km = v,
                    keyboard: _decimal,
                    suffix: 'km',
                    resetKey: _reset,
                  ),
                ],
              ),
            ),
          ],
        ),
        _gap(12),
        const FieldLabel('Calories (only if you know them)'),
        _field(
          'optional',
          (v) => _kcal = v,
          keyboard: _decimal,
          suffix: 'kcal',
          resetKey: _reset,
          fieldKey: const Key('cardio-kcal'),
        ),
        _gap(12),
        const FieldLabel('Intensity (optional)'),
        PillTabs(
          labels: const ['Low', 'Moderate', 'High'],
          index: _intensity,
          container: true,
          onChanged: (i) => setState(() => _intensity = i),
        ),
        _gap(12),
        _field('Notes (optional)', (v) => _notes = v, resetKey: _reset),
        _gap(16),
        AppButton.primary(
          'Save cardio',
          height: 58,
          onPressed: () async {
            final minutes = _num(_minutes);
            if (minutes == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Enter the minutes.')),
              );
              return;
            }
            final km = _num(_km);
            final kcal = _num(_kcal);
            final day = DateTime.parse(_date);
            final at =
                _date == _today()
                    ? DateTime.now()
                    : DateTime(day.year, day.month, day.day, 12);
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .logCardio(
                    activity: cardioActivities[_activity],
                    customActivity: _custom,
                    durationSeconds: (minutes * 60).round(),
                    distanceM: km == null ? null : km * 1000,
                    caloriesKcal: kcal,
                    intensity: _intensity < 0 ? null : _intensities[_intensity],
                    notes: _notes,
                    at: at,
                  ),
            );
            if (ok && mounted) {
              setState(() {
                _minutes = _km = _custom = _kcal = _notes = '';
                _reset++;
              });
            }
          },
        ),
        if (recent.isNotEmpty) ...[
          _gap(),
          RowList([
            for (final c in recent.take(5))
              RowItem(
                key: Key('cardio-${c.id}'),
                title:
                    '${c.label} · ${(c.durationSeconds / 60).round()} min · ${c.fromDevice ? 'Health Connect' : 'Manual'}',
                subtitle: [
                  c.localDate,
                  if (c.distanceM != null)
                    '${(c.distanceM! / 1000).toStringAsFixed(1)} km',
                  if (c.caloriesKcal != null)
                    '${c.caloriesKcal!.round()} kcal${c.fromDevice ? ' (from device)' : ''}',
                  if (c.avgHeartRate != null) 'avg ${c.avgHeartRate} bpm',
                  if (c.maxHeartRate != null) 'max ${c.maxHeartRate} bpm',
                  if (c.intensity != null) c.intensity!,
                ].join(' · '),
              ),
          ]),
        ],
      ],
    );
  }
}
