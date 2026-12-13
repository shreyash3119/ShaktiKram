part of 'home_screen.dart';

// Home redesign: the four-button dock, the two quick-log sheets, local readiness and consistency, Lifestyle today.
// Everything on these cards comes from what the phone holds, so it is right offline and the moment something is saved
// elsewhere. Only Insights still comes from the server briefing.

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(DateTime t) {
  final l = t.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '$h:${_two(l.minute)} ${l.hour < 12 ? 'AM' : 'PM'}';
}

String _stamp(DateTime t) {
  final l = t.toLocal();
  return '${_months[l.month - 1]} ${l.day}, ${_clock(l)}';
}

String _dayMonth(DateTime d) => '${_weekdays[d.weekday - 1].substring(0, 3)}, ${_months[d.month - 1]} ${d.day}';

/// 7h 50m from seconds.
String _hm(int seconds) {
  final m = (seconds / 60).round();
  return '${m ~/ 60}h ${_two(m % 60)}m';
}

/// 1500 ml reads 1.5 L; under a litre stays in ml.
String _water(int ml) {
  if (ml < 1000) return '$ml ml';
  final l = ml / 1000;
  return '${l == l.roundToDouble() ? l.toStringAsFixed(0) : l.toStringAsFixed(1)} L';
}

String _thousands(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

// Botanical Slate: deep, natural status colors for the Readiness and Consistency cards (no neon).
const Color _kEmerald = Color(0xFF229A5B); // optimal, completed
const Color _kOchre = Color(0xFFC28122); // moderate, fair
const Color _kCrimson = Color(0xFFC94A4A); // low, missed
const Color _kSlate = Color(0xFF243242); // empty or unfilled

/// Optimal 75 to 100, moderate 50 to 74, low under 50.
(String, Color) _readinessLook(AppPalette p, int percent) =>
    percent >= 75 ? ('Optimal', _kEmerald) : (percent >= 50 ? ('Moderate', _kOchre) : ('Low', _kCrimson));

// ---------------------------------------------------------------------------------------------------------------
// Today card: target muscles and planned sets
// ---------------------------------------------------------------------------------------------------------------

class _PlanMeta extends ConsumerWidget {
  const _PlanMeta({required this.templateVersionId});
  final String templateVersionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final names = ref.watch(templateTargetMusclesProvider(templateVersionId)).valueOrNull ?? const <String>[];
    final stats = ref.watch(templateStatsProvider(templateVersionId)).valueOrNull;
    if (names.isEmpty && stats == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        key: const Key('home-plan-meta'),
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final n in names)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(20)),
              child: Text(n, style: TextStyle(color: p.text, fontSize: 13)),
            ),
          if (stats != null)
            Text(
              '· ${stats.workingSets} working sets',
              key: const Key('home-plan-sets'),
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Quick-action dock
// ---------------------------------------------------------------------------------------------------------------

class _QuickTiles extends ConsumerWidget {
  const _QuickTiles();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    Widget tile(Key key, IconData icon, String label, VoidCallback onTap) => Expanded(
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.divider),
              ),
              child: Icon(icon, color: p.link, size: 26),
            ),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(color: p.text, fontSize: 13), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
    return Row(
      children: [
        tile(const Key('quick-log-weight'), Icons.monitor_weight_outlined, 'Log weight', () => showLogWeight(context)),
        tile(const Key('quick-log-meal'), Icons.restaurant, 'Log meal', () {
          ref.read(lifestyleFocusProvider.notifier).state = LifestyleFocus.mealLogger;
          context.go(AppRoutes.lifestyle);
        }),
        tile(const Key('quick-note'), Icons.edit_note, 'Quick note', () => showQuickNote(context)),
        tile(const Key('quick-history'), Icons.history, 'History', () {
          ref.read(trainingTabRequestProvider.notifier).state = 3;
          context.go(AppRoutes.training);
        }),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Log weight sheet
// ---------------------------------------------------------------------------------------------------------------

/// Weight only, stamped with the current date and time. Body fat is worked out from neck and waist in Progress > Body.
/// The sheet writes the same `body_measurements` rows as Progress > Body, so each screen shows what the other saved.
Future<void> showLogWeight(BuildContext context) =>
    showEditorSheet<void>(context, title: 'Log weight', builder: (_) => const _LogWeightSheet());

class _LogWeightSheet extends ConsumerStatefulWidget {
  const _LogWeightSheet();

  @override
  ConsumerState<_LogWeightSheet> createState() => _LogWeightSheetState();
}

class _LogWeightSheetState extends ConsumerState<_LogWeightSheet> {
  String? _text;
  String? _error;
  final DateTime _now = DateTime.now();

  double? get _kgValue => double.tryParse((_text ?? '').trim().replaceAll(',', '.'));

  Future<void> _save() async {
    final kg = _kgValue;
    if (kg == null || kg < 20 || kg > 400) {
      setState(() => _error = 'Enter a weight between 20 and 400 kg.');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(changeWriterProvider).upsert('body_measurements', weightPayload(kg, DateTime.now()));
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.showSnackBar(const SnackBar(content: Text('Weight saved on this phone. It will sync when online.')));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final weights = ref.watch(measurementsProvider('weight')).valueOrNull ?? const <BodyMeasurement>[];
    final last = weights.isEmpty ? null : weights.first;
    _text ??= last == null ? '' : _kg(last.value);
    final typed = _kgValue;
    String? lastLine;
    if (last != null) {
      final when = last.occurredAt == null ? _short(last.localDate) : _stamp(last.occurredAt!);
      final diff = typed == null ? null : typed - last.value;
      final d = diff == null || diff.abs() < 0.05 ? '' : ' (${diff > 0 ? '+' : '−'}${diff.abs().toStringAsFixed(1)} kg)';
      lastLine = 'Last: ${_kg(last.value)} kg · $when$d';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${_dayMonth(_now)} · ${_clock(_now)}', key: const Key('quick-weight-stamp'), style: TextStyle(color: p.muted, fontSize: 14)),
        const SizedBox(height: 14),
        const FieldLabel('Weight (kg)'),
        FieldBox(
          fieldKey: const Key('quick-weight-field'),
          initial: _text!,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (v) => setState(() {
            _text = v;
            _error = null;
          }),
        ),
        if (lastLine != null) ...[
          const SizedBox(height: 8),
          Text(lastLine, key: const Key('quick-weight-last'), style: TextStyle(color: p.muted, fontSize: 14)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, key: const Key('quick-weight-note'), style: TextStyle(color: p.red, fontSize: 15)),
        ],
        const SizedBox(height: 16),
        AppButton.primary('Save weight', key: const Key('quick-weight-save'), height: 56, onPressed: _save),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Quick note sheet
// ---------------------------------------------------------------------------------------------------------------

/// A short note for a day (today by default), with optional tags. It is kept on that day's workout, so the Workout
/// Calendar shows it; a day with no workout but a plan keeps it on the plan, and today or a later day with neither
/// gets an empty plan entry to hold it. A past day with no workout has nowhere to keep one.
Future<void> showQuickNote(BuildContext context) =>
    showEditorSheet<void>(context, title: 'Quick note', builder: (_) => const _QuickNoteSheet());

class _QuickNoteSheet extends ConsumerStatefulWidget {
  const _QuickNoteSheet();

  @override
  ConsumerState<_QuickNoteSheet> createState() => _QuickNoteSheetState();
}

class _QuickNoteSheetState extends ConsumerState<_QuickNoteSheet> {
  final _controller = TextEditingController();
  final Set<String> _tags = {};
  late String _date = _today();
  NoteTarget? _target;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Finds the day's workout and loads the note already kept there, to be edited.
  Future<void> _load() async {
    final date = _date;
    final target = await ref.read(quickNoteServiceProvider).resolve(date, today: _today());
    if (!mounted || date != _date) return;
    final parsed = parseQuickNote(target.stored);
    setState(() {
      _target = target;
      _tags
        ..clear()
        ..addAll(parsed.tags.where(kQuickTags.contains));
      _controller.text = parsed.body.length > kQuickNoteLimit ? parsed.body.substring(0, kQuickNoteLimit) : parsed.body;
    });
  }

  Future<void> _pickDate() async {
    final today = DateTime.parse(_today());
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime(today.year, today.month, today.day - 90),
      lastDate: DateTime(today.year, today.month, today.day + 14),
    );
    if (d == null || !mounted) return;
    setState(() {
      _date = '${d.year}-${_two(d.month)}-${_two(d.day)}';
      _target = null;
    });
    await _load();
  }

  Future<void> _save() async {
    final target = _target;
    if (target == null || !target.canSave || _busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final text = composeQuickNote([for (final t in kQuickTags) if (_tags.contains(t)) t], _controller.text);
    final saved = await ref.read(quickNoteServiceProvider).save(_date, target, text, today: _today());
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(saved ? 'Note saved on this phone.' : 'No workout on that day to keep a note on.')));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final target = _target;
    final isToday = _date == _today();
    final dayText = _dayMonth(DateTime.parse(_date));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            InkWell(
              key: const Key('quick-note-date'),
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: p.tile,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.divider),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calendar_today_outlined, size: 16, color: p.link),
                    const SizedBox(width: 6),
                    Text(isToday ? 'Today · $dayText' : dayText, style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w600)),
                    Icon(Icons.expand_more, size: 18, color: p.muted),
                  ],
                ),
              ),
            ),
            if (target?.label != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Text('· ${target!.label}', key: const Key('quick-note-workout'), overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 14)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        Text('QUICK TAGS (OPTIONAL)', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in kQuickTags)
              ChoiceChip(
                key: Key('tag-$t'),
                label: Text(t),
                selected: _tags.contains(t),
                onSelected: (on) => setState(() => on ? _tags.add(t) : _tags.remove(t)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('NOTE', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
        const SizedBox(height: 8),
        TextField(
          key: const Key('quick-note-field'),
          controller: _controller,
          maxLength: kQuickNoteLimit,
          minLines: 3,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'How did it feel?'),
        ),
        if (target != null && !target.canSave) ...[
          const SizedBox(height: 4),
          Text('No workout on this day to keep a note on.', key: const Key('quick-note-none'), style: TextStyle(color: p.amber, fontSize: 14)),
        ],
        const SizedBox(height: 14),
        AppButton.primary('Save note', key: const Key('quick-note-save'), height: 56, onPressed: target != null && target.canSave ? _save : null),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Readiness and consistency
// ---------------------------------------------------------------------------------------------------------------

class _ReadinessAndConsistency extends StatelessWidget {
  const _ReadinessAndConsistency();

  @override
  Widget build(BuildContext context) {
    return const IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _ReadinessTile()),
          SizedBox(width: 12),
          Expanded(child: _ConsistencyTile()),
        ],
      ),
    );
  }
}

/// The same number as Lifestyle > Recovery: last night's sleep from Health Connect plus the five factors, which start
/// from preset values each day so a score shows before any check-in.
class _ReadinessTile extends ConsumerWidget {
  const _ReadinessTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final r = ref.watch(readinessProvider);
    final night = ref.watch(lastNightProvider);
    final (word, color) = _readinessLook(p, r.percent);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Readiness', style: TextStyle(color: p.muted, fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Center(
            child: InkWell(
              key: const Key('readiness-dial'),
              borderRadius: BorderRadius.circular(80),
              onTap: () => showDialog<void>(context: context, builder: (_) => const _ReadinessDialog()),
              child: SizedBox(
                width: 104,
                height: 104,
                child: CustomPaint(
                  painter: _DialPainter(fraction: (r.percent / 100).clamp(0, 1), on: color, off: _kSlate),
                  child: Center(
                    child: Text(
                      '${r.percent}%',
                      key: const Key('home-readiness-percent'),
                      style: TextStyle(color: p.text, fontSize: 26, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(child: Text(word, key: const Key('readiness-level'), style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w700))),
          const SizedBox(height: 2),
          Center(
            child: Text(
              night.seconds > 0 ? 'Sleep ${_hm(night.seconds)}' : 'Sleep not recorded',
              key: const Key('readiness-sleep'),
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ),
          Center(
            child: Text(
              r.adjusted ? 'Checked in today' : 'Preset values',
              key: const Key('checkin-status'),
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          ),
          const Spacer(),
          Center(
            child: LinkText(
              r.adjusted ? 'Update check-in ›' : 'Check in ›',
              onTap: () {
                ref.read(lifestyleFocusProvider.notifier).state = LifestyleFocus.readinessCheckin;
                context.go(AppRoutes.lifestyle);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadinessDialog extends ConsumerWidget {
  const _ReadinessDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final r = ref.watch(readinessProvider);
    final (word, _) = _readinessLook(p, r.percent);
    final deload = ref.watch(dailyBriefingProvider(_today())).briefing?.deload;
    Widget line(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(k, style: TextStyle(color: p.text, fontSize: 15))),
          Text(v, style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
    return ModalCard(
      title: 'Readiness ${r.percent}%',
      subtitle: word,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line('Sleep quality', r.sleepQuality == null ? 'Not recorded' : '${r.sleepQuality!.toStringAsFixed(1)} / 5'),
          for (var i = 0; i < kFactorNames.length; i++) line(kFactorNames[i], '${r.factors[i]} / 5'),
          const SizedBox(height: 10),
          MutedText(
            r.adjusted
                ? 'Sleep comes from Health Connect; the rest are your check-in for today.'
                : 'Sleep comes from Health Connect. The rest are preset values until you check in.',
            size: 14,
          ),
          if (deload != null && deload.level != 'none' && deload.level != 'unknown') ...[
            const SizedBox(height: 12),
            Text('Deload: ${_words(deload.level)}', style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700)),
            for (final l in deload.reasoning) Text(l, style: TextStyle(color: p.muted, fontSize: 14)),
          ],
          const SizedBox(height: 8),
          const MutedText('Guidance from your own data, not medical advice.', size: 13),
        ],
      ),
    );
  }
}

class _ConsistencyTile extends ConsumerWidget {
  const _ConsistencyTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = _today();
    final monday = mondayOf(today);
    final week = ref.watch(scheduleWeekProvider(monday)).valueOrNull ?? const <ScheduleEntry?>[];
    final finished = ref.watch(finishedSessionsProvider).valueOrNull ?? const <({WorkoutSession session, bool counted})>[];
    final states = weekDayOutcomes(week, finished, today);
    final plannedDays = week.whereType<ScheduleEntry>().where((e) => !e.isRestDay).toList();
    final doneCount = plannedDays.where((e) => states[e.localDate] == 'done').length;
    final log = ref.watch(completedLogProvider).valueOrNull ?? const <ExerciseLog>[];
    final sets = [for (final l in log) if (l.localDate.compareTo(monday) >= 0) l].fold<int>(0, (a, l) => a + l.sets.length);
    // Same dates as Training > History, so the streak is the same number there and here.
    final summaries = ref.watch(sessionSummariesProvider);
    final counted = {
      for (final r in summaries.rows) if (r.counts) r.localDate,
      for (final f in finished) if (f.counted) f.session.localDate,
    };
    final streak = weekStreak(counted, today);
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    Widget stat(String label, String value, Key key) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(color: p.text, fontSize: 14))),
          Text(value, key: key, style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Consistency', style: TextStyle(color: p.muted, fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: Builder(
                      builder: (_) {
                        final date = datePlus(monday, i);
                        final isToday = date == today;
                        final state = states[date];
                        final (Color fill, Color fg) = switch (state) {
                          'done' => (_kEmerald, Colors.white),
                          'missed' => (_kCrimson, Colors.white),
                          _ => (_kSlate, isToday ? p.text : p.muted),
                        };
                        return Container(
                          key: Key('week-day-$i'),
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(9),
                            border: isToday ? Border.all(color: p.link, width: 2) : null,
                          ),
                          child: Text(letters[i], style: TextStyle(color: fg, fontSize: 12, fontWeight: isToday ? FontWeight.w800 : FontWeight.w600)),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          stat('This week', '$doneCount / ${plannedDays.length}', const Key('stat-week')),
          stat('Streak', '$streak wk', const Key('stat-streak')),
          stat('Working sets', '$sets', const Key('stat-sets')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Lifestyle today (with the latest weight, read-only)
// ---------------------------------------------------------------------------------------------------------------

class _LifestyleCard extends ConsumerWidget {
  const _LifestyleCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = _today();
    final s = ref.watch(daySummaryProvider(today)).valueOrNull;
    final targets = ref.watch(targetsProvider).valueOrNull;
    final stack = ref.watch(supplementsProvider).valueOrNull ?? const <Supplement>[];
    final weights = ref.watch(measurementsProvider('weight')).valueOrNull ?? const <BodyMeasurement>[];
    final fats = ref.watch(measurementsProvider('body_fat')).valueOrNull ?? const <BodyMeasurement>[];
    final w = weights.isEmpty ? null : weights.first;
    final f = fats.isEmpty ? null : fats.first;
    final taken = s?.supplementsTaken ?? 0;
    final eaten = s?.mealsEaten ?? 0;
    final planned = s?.mealsPlanned ?? 0;
    final water = s?.waterMl ?? 0;
    final steps = s?.steps?.steps ?? 0;
    double frac(num v, num? goal) => goal == null || goal <= 0 ? 0 : (v / goal).clamp(0, 1).toDouble();

    Widget tile(String label, String value, double progress, Key key, {VoidCallback? onTap, Color? color}) => Expanded(
      child: InnerTile(
        key: key,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(label, style: TextStyle(color: p.muted, fontSize: 12))),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            const SizedBox(height: 8),
            MeterBar(value: progress, color: color, height: 5),
          ],
        ),
      ),
    );

    final stamp = w == null ? null : (w.occurredAt == null ? _short(w.localDate) : _stamp(w.occurredAt!));
    return TitledCard(
      title: 'Lifestyle today',
      link: 'Lifestyle',
      onLink: () => context.go(AppRoutes.lifestyle),
      children: [
        Row(
          children: [
            tile('Supps', '$taken', frac(taken, stack.length), const Key('home-tile-supplements')),
            const SizedBox(width: 8),
            tile('Meals', planned > 0 ? '$eaten/$planned' : '$eaten', frac(eaten, planned), const Key('home-tile-meals')),
            const SizedBox(width: 8),
            tile(
              'Water',
              _water(water),
              frac(water, targets?.waterMl),
              const Key('home-tile-water'),
              color: p.link,
              onTap: () => showDialog<void>(context: context, builder: (_) => const _AddWaterDialog()),
            ),
            const SizedBox(width: 8),
            tile('Steps', _thousands(steps), frac(steps, targets?.stepTarget), const Key('home-tile-steps'), color: p.green),
          ],
        ),
        const SizedBox(height: 12),
        Divider(height: 1, color: p.divider),
        const SizedBox(height: 10),
        // Read-only: weight is logged from Log weight or Progress > Body; body fat is worked out in Progress > Body.
        InkWell(
          key: const Key('home-weight'),
          onTap: () {
            ref.read(progressTabRequestProvider.notifier).state = 2;
            context.go(AppRoutes.progress);
          },
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(w == null ? 'Weight' : 'Weight · $stamp', style: TextStyle(color: p.muted, fontSize: 13)),
                    const SizedBox(height: 2),
                    Text(
                      w == null ? 'Not logged' : '${_kg(w.value)} kg',
                      key: const Key('home-weight-value'),
                      style: TextStyle(color: p.text, fontSize: w == null ? 16 : 22, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Body fat', style: TextStyle(color: p.muted, fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(
                    f == null ? '–' : '${_kg(f.value)}%',
                    key: const Key('home-bodyfat-value'),
                    style: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
