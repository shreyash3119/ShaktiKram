part of 'lifestyle_screen.dart';

// Redesigned Lifestyle pieces: header pill, Health Connect strip, KPI tiles, Quick Log, the check-in matrix, the
// pain watchlist, the read-only Sleep / Hydration / Cardio cards and the supplement checklist.

/// "7h 24m" style text for seconds.
String _hm(int seconds) => '${seconds ~/ 3600}h ${((seconds % 3600) ~/ 60).toString().padLeft(2, '0')}m';

/// Compact text size used across the redesigned cards.
TextStyle _small(BuildContext c, {bool bold = false, Color? color}) => TextStyle(
  color: color ?? c.pal.muted,
  fontSize: 13,
  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
);

class _TargetsPill extends StatelessWidget {
  const _TargetsPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InkWell(
      key: const Key('lifestyle-targets'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: p.divider),
          color: p.tile,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune, size: 16, color: p.link),
            const SizedBox(width: 6),
            Text('Targets', style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

/// Health Connect strip: a status dot, what was last read and a Sync All pill.
class _SyncStrip extends ConsumerStatefulWidget {
  const _SyncStrip();

  @override
  ConsumerState<_SyncStrip> createState() => _SyncStripState();
}

class _SyncStripState extends ConsumerState<_SyncStrip> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(healthSyncProvider.notifier).check();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = ref.watch(healthSyncProvider);
    final last = ref.watch(healthLastSyncProvider('sleep'));
    final ready = s.phase == HealthSyncPhase.ready;
    final busy = s.phase == HealthSyncPhase.syncing || s.phase == HealthSyncPhase.checking;
    final text = switch (s.phase) {
      HealthSyncPhase.ready => 'Updated ${ageText(last)} · Sleep, Hydration, Steps, Cardio',
      HealthSyncPhase.syncing => 'Reading Health Connect…',
      HealthSyncPhase.checking => 'Checking Health Connect…',
      HealthSyncPhase.unsupported => 'Health Connect is not available on this phone',
      HealthSyncPhase.notInstalled => 'Install Health Connect to import',
      HealthSyncPhase.needsAccess => 'Not connected · tap Connect to allow reading',
      HealthSyncPhase.error => s.message ?? 'Could not sync',
    };
    final canAct = !busy && s.phase != HealthSyncPhase.unsupported;
    Future<void> act() async {
      final c = ref.read(healthSyncProvider.notifier);
      if (ready || s.phase == HealthSyncPhase.error && last != null) {
        await Future.wait([c.sync(), ref.read(stepSyncProvider.notifier).sync()]);
      } else {
        await c.connect();
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        key: const Key('sync-strip'),
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: p.tile,
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: ready ? p.green : p.faint),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: _small(context))),
            const SizedBox(width: 8),
            busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : InkWell(
                  key: const Key('sync-all'),
                  onTap: canAct ? () => unawaited(act()) : null,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: canAct ? p.primary : p.faint.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      ready ? 'Sync All' : 'Connect',
                      style: TextStyle(color: p.onPrimary, fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Read-only 2x2 tiles: Sleep, Hydration, Steps, Readiness.
class _KpiTiles extends ConsumerWidget {
  const _KpiTiles({required this.onGo, required this.onReadiness});

  final ValueChanged<int> onGo;
  final VoidCallback onReadiness;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = _today();
    final day = ref.watch(daySummaryProvider(today)).valueOrNull;
    final targets = ref.watch(targetsProvider).valueOrNull;
    final r = ref.watch(readinessProvider);
    final sleepS = ref.watch(lastNightProvider).seconds;
    final water = day?.waterMl ?? 0;
    final steps = day?.steps?.steps;
    final stepTarget = day?.steps?.targetSteps ?? targets?.stepTarget;
    final waterT = targets?.waterMl;

    Widget tile(Key key, String label, String value, double? fill, String note, VoidCallback tap) => Expanded(
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: InkWell(
          key: key,
          onTap: tap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _small(context)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 8),
              MeterBar(value: (fill ?? 0).clamp(0, 1).toDouble(), trackColor: p.tile),
              const SizedBox(height: 6),
              Text(note, style: _small(context)),
            ],
          ),
        ),
      ),
    );

    String pct(num part, num whole) => '${(part / whole * 100).round()}% of ';
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(
                const Key('tile-sleep'),
                'Sleep',
                sleepS == 0 ? '–' : _hm(sleepS),
                sleepS == 0 ? null : sleepS / 3600 / kSleepGoalHours,
                sleepS == 0 ? 'No sleep synced' : '${pct(sleepS / 3600, kSleepGoalHours)}${_kg(kSleepGoalHours)}h',
                () => onGo(1),
              ),
              const SizedBox(width: 12),
              tile(
                const Key('tile-water'),
                'Hydration',
                '${(water / 1000).toStringAsFixed(2)} L',
                waterT == null || waterT == 0 ? null : water / waterT,
                waterT == null || waterT == 0
                    ? 'Set a goal in Targets'
                    : '${pct(water, waterT)}${(waterT / 1000).toStringAsFixed(1)} L',
                () => onGo(4),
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
                const Key('tile-steps'),
                'Steps',
                steps == null ? '–' : '$steps',
                stepTarget == null || steps == null || stepTarget == 0 ? null : steps / stepTarget,
                stepTarget == null || stepTarget == 0 || steps == null
                    ? 'Set a goal in Targets'
                    : '${pct(steps, stepTarget)}$stepTarget',
                () => onGo(4),
              ),
              const SizedBox(width: 12),
              tile(
                const Key('tile-readiness'),
                'Readiness',
                '${r.percent}%',
                r.percent / 100,
                '${r.label} · ${r.adjusted ? 'Adjusted' : 'Auto · HC + presets'}',
                onReadiness,
              ),
            ],
          ),
        ),
        _gap(),
      ],
    );
  }
}

/// 2x2 launcher: Daily Check-in, Log Meal, Supplements, Pain Watchlist.
class _QuickLogGrid extends ConsumerWidget {
  const _QuickLogGrid({required this.onCheckin, required this.onMeal, required this.onGo});

  final VoidCallback onCheckin;
  final VoidCallback onMeal;
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = _today();
    final r = ref.watch(readinessProvider);
    final plan = ref.watch(mealPlanForProvider(today)).valueOrNull ?? const <MealPlanEntry>[];
    final meals = ref.watch(mealLookupProvider).valueOrNull ?? const <String, Meal>{};
    final kcal = _nutritionTotals(plan, meals).kcal;
    final supps = ref.watch(supplementsProvider).valueOrNull ?? const <Supplement>[];
    final logs = ref.watch(supplementLogsForProvider(today)).valueOrNull ?? const <SupplementLog>[];
    final takenIds = {for (final l in logs) if (l.outcome == 'taken') l.supplementId};
    final taken = supps.where((s) => takenIds.contains(s.id)).length;
    final flares = ref.watch(_flareUpsProvider).length;

    Widget tile(Key key, IconData icon, String title, String value, VoidCallback tap) => Expanded(
      child: InkWell(
        key: key,
        onTap: tap,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(AppTheme.radius)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: p.link),
              const SizedBox(height: 8),
              Text(title, style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700)),
              Text(value, style: _small(context)),
            ],
          ),
        ),
      ),
    );

    return _Card(
      title: 'Quick log',
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(
                const Key('quick-checkin'),
                Icons.favorite_outline,
                'Daily check-in',
                r.adjusted ? 'Saved · ${r.percent}%' : 'Preset · ${r.percent}%',
                onCheckin,
              ),
              const SizedBox(width: 12),
              tile(
                const Key('quick-meal'),
                Icons.restaurant_outlined,
                'Log meal',
                '${_kg(kcal)} kcal today',
                onMeal,
              ),
            ],
          ),
        ),
        _gap(12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(
                const Key('quick-supplements'),
                Icons.medication_outlined,
                'Supplements',
                supps.isEmpty ? 'None added' : '$taken/${supps.length} taken',
                () => onGo(3),
              ),
              const SizedBox(width: 12),
              tile(
                const Key('quick-pain'),
                Icons.healing_outlined,
                'Pain watchlist',
                flares == 0 ? 'No flare-ups' : '$flares active',
                () => onGo(1),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---- Recovery: check-in ----

class _ReadinessCard extends ConsumerStatefulWidget {
  const _ReadinessCard({
    super.key,
    this.expand = false,
    this.descriptiveOnly = false,
  });

  /// Set by the Home deep link: open with the matrix already expanded.
  final bool expand;

  /// When M2 descriptive wellness replaces the legacy readiness percentage,
  /// keep the check-in entry matrix functional while hiding the legacy score.
  final bool descriptiveOnly;

  @override
  ConsumerState<_ReadinessCard> createState() => _ReadinessCardState();
}

class _ReadinessCardState extends ConsumerState<_ReadinessCard> {
  List<int>? _vals;
  bool _expanded = false;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _expanded = widget.expand;
  }

  @override
  void didUpdateWidget(_ReadinessCard old) {
    super.didUpdateWidget(old);
    if (widget.expand && !old.expand) setState(() => _expanded = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final today = _today();
    final info = ref.watch(readinessProvider);
    final saved = ref.watch(checkinProvider(today)).valueOrNull;
    final recent = ref.watch(recentCheckinsProvider).valueOrNull ?? const <DailyCheckin>[];
    // Reload from the saved check-in whenever it (or the day) changes; otherwise keep the person's edits.
    final key = '$today|${saved?.id ?? 'none'}';
    if (_loadedFor != key) {
      _loadedFor = key;
      _vals = List.of(info.factors);
    }
    final vals = _vals!;
    final percent = readinessPercent(sleepQuality: info.sleepQuality, factors: vals);
    final dirty = !_same(vals, info.factors);

    Widget matrixRow(int i) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(width: 86, child: Text(kFactorNames[i], style: TextStyle(color: p.text, fontSize: 14))),
          Expanded(
            child: _Squares(
              labels: const ['1', '2', '3', '4', '5'],
              index: vals[i] - 1,
              height: 38,
              gap: 6,
              keyPrefix: 'checkin-$i',
              onChanged: (n) => setState(() => vals[i] = n + 1),
            ),
          ),
        ],
      ),
    );

    final last3 = [
      for (final c in recent)
        if (c.localDate != today) c,
    ].take(3);

    return _Card(
      title: 'Daily check-in',
      sub: info.adjusted ? 'Today · saved' : 'Today · preset ($kDefaultFactor/5). Adjust if it is off.',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!widget.descriptiveOnly) ...[
              Text(
                '$percent%',
                key: const Key('readiness-percent'),
                style: TextStyle(color: p.text, fontSize: 28, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(readinessLabel(percent), style: _small(context, bold: true, color: p.link)),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  info.adjusted ? 'Logged today' : 'Log today\'s check-in',
                  key: const Key('checkin-descriptive-entry'),
                  style: _small(context, bold: true, color: p.text),
                ),
              ),
            const Spacer(),
            if (!_expanded)
              InkWell(
                key: const Key('checkin-adjust'),
                onTap: () => setState(() => _expanded = true),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(border: Border.all(color: p.divider), borderRadius: BorderRadius.circular(999)),
                  child: Text('Adjust', style: TextStyle(color: p.text, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ),
        if (!widget.descriptiveOnly) ...[
          _gap(8),
          MeterBar(value: percent / 100, trackColor: p.tile),
        ],
        _gap(10),
        Text(
          info.sleepQuality == null
              ? 'Sleep quality · no sleep synced yet'
              : 'Sleep quality ${info.sleepQuality!.toStringAsFixed(1)}/5 · automatic from Health Connect sleep',
          style: _small(context),
        ),
        if (_expanded) ...[
          _gap(14),
          Text('Tap 5 for best (fresh, calm, energised).', style: _small(context)),
          _gap(8),
          for (var i = 0; i < kFactorNames.length; i++) matrixRow(i),
          _gap(4),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  'Reset to default',
                  key: const Key('checkin-reset'),
                  height: 46,
                  onPressed: () => setState(() => _vals = List.filled(5, kDefaultFactor)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton.primary(
                  'Save check-in',
                  key: const Key('checkin-save'),
                  height: 46,
                  onPressed: () async {
                    final ok = await _save(
                      context,
                      () => ref
                          .read(lifestyleServiceProvider)
                          .saveCheckin(
                            energy: storedFactor(0, vals[0]),
                            soreness: storedFactor(1, vals[1]),
                            fatigue: storedFactor(2, vals[2]),
                            motivation: storedFactor(3, vals[3]),
                            stress: storedFactor(4, vals[4]),
                            sleepQuality: info.sleepQuality?.round().clamp(1, 5),
                            painFlag: saved?.painFlag ?? false,
                            notes: saved?.notes,
                            occurredAt: DateTime.now(),
                          ),
                    );
                    if (ok && mounted) setState(() => _expanded = false);
                  },
                ),
              ),
            ],
          ),
          if (dirty) ...[_gap(6), Text('Not saved yet.', style: _small(context))],
        ],
        if (last3.isNotEmpty) ...[
          _gap(14),
          Text('Last 3 days', style: _small(context, bold: true)),
          _gap(6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in last3)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(10)),
                  child: Text('${c.localDate.substring(5)} · ${_checkinPercent(c)}%', style: _small(context, color: p.text)),
                ),
            ],
          ),
        ],
      ],
    );
  }

  static bool _same(List<int> a, List<int> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Readiness percentage of a saved check-in (stored values are flipped back to the 5 = best scale).
int _checkinPercent(DailyCheckin c) {
  final stored = [c.energy, c.soreness, c.fatigue, c.motivation, c.stress];
  return readinessPercent(
    sleepQuality: c.sleepQuality?.toDouble(),
    factors: [for (var i = 0; i < 5; i++) stored[i] == null ? kDefaultFactor : uiFactor(i, stored[i]!)],
  );
}

// ---- Recovery: pain & injury watchlist ----

/// One injury with its latest pain entry.
class _Flare {
  const _Flare(this.injury, this.latest);

  final Injury injury;
  final PainEntry? latest;

  int get level => latest?.level ?? 0;
  bool get active => level > 0;

  /// Monitor / Modify / Avoid from the latest entry's effect on training.
  String get impact => switch (latest?.effectOnTraining) {
    'stopped_training' => 'Avoid',
    'limited_movement' => 'Modify',
    _ => 'Monitor',
  };
}

final _flaresProvider = Provider<List<_Flare>>((ref) {
  final injuries = ref.watch(injuriesProvider).valueOrNull ?? const <Injury>[];
  final pain = ref.watch(recentPainProvider).valueOrNull ?? const <PainEntry>[];
  return [
    for (final i in injuries)
      if (!i.isResolved)
        _Flare(i, () {
          for (final e in pain) {
            // recentPain is newest first.
            if (e.injuryId == i.id) return e;
          }
          return null;
        }()),
  ];
});

final _flareUpsProvider = Provider<List<_Flare>>((ref) => [
  for (final f in ref.watch(_flaresProvider))
    if (f.active) f,
]);

class _WatchlistCard extends ConsumerWidget {
  const _WatchlistCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final all = ref.watch(_flaresProvider);
    final regions = {for (final r in ref.watch(bodyRegionsProvider).valueOrNull ?? const <BodyRegion>[]) r.id: r.name};
    final active = all.where((f) => f.active).toList();
    final watch = all.where((f) => !f.active).toList();

    Widget row(_Flare f) {
      final color = switch (f.impact) {
        'Avoid' => p.red,
        'Modify' => p.amber,
        _ => p.faint,
      };
      final side = f.injury.side == 'not_applicable' ? '' : '${_cap(f.injury.side)} ';
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          key: Key('flare-${f.injury.id}'),
          children: [
            Container(width: 4, height: 38, decoration: BoxDecoration(color: f.active ? color : p.divider, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.injury.name, style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700)),
                  Text(
                    '$side${regions[f.injury.bodyRegionId] ?? 'Body area'} · ${f.level}/10${f.active ? ' · ${f.impact}' : ''}',
                    style: _small(context),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: () => _showFlareSheet(context, ref, existing: f),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(border: Border.all(color: p.divider), borderRadius: BorderRadius.circular(999)),
                child: Text('Update', style: TextStyle(color: p.text, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      );
    }

    return _Card(
      title: 'Pain & injury watchlist',
      sub: 'A log of how you feel. This is not medical advice.',
      children: [
        if (active.isEmpty) const MutedText('No active flare-ups.') else ...active.map(row),
        if (watch.isNotEmpty) ...[
          _gap(8),
          Text('Watchlist', style: _small(context, bold: true)),
          _gap(8),
          ...watch.map(row),
        ],
        _gap(6),
        AppButton(
          '+ Flare-up',
          key: const Key('add-flare'),
          height: 46,
          onPressed: () => _showFlareSheet(context, ref),
        ),
      ],
    );
  }
}

Future<void> _showFlareSheet(BuildContext context, WidgetRef ref, {_Flare? existing}) => showEditorSheet<void>(
  context,
  title: existing == null ? 'New flare-up' : 'Update ${existing.injury.name}',
  builder: (_) => _FlareForm(existing: existing),
);

/// Three steps: area and side, severity 1-10, impact. Updating an injury opens at severity with extra outcomes.
class _FlareForm extends ConsumerStatefulWidget {
  const _FlareForm({this.existing});

  final _Flare? existing;

  @override
  ConsumerState<_FlareForm> createState() => _FlareFormState();
}

class _FlareFormState extends ConsumerState<_FlareForm> {
  static const _impacts = ['minor', 'limited_movement', 'stopped_training'];
  static const _impactHelp = [
    'Monitor: keep training, watch it.',
    'Modify: change movements or loads.',
    'Avoid: do not train it.',
  ];
  late int _step = widget.existing == null ? 0 : 1;
  int _region = -1;
  int _side = 3;
  int _level = -1;
  int _impact = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final f = widget.existing;
    if (f != null) {
      _level = (f.level.clamp(1, 10)) - 1;
      _impact = f.impact == 'Avoid' ? 2 : (f.impact == 'Modify' ? 1 : 0);
    }
  }

  Future<void> _submit(List<BodyRegion> regions) async {
    final svc = ref.read(lifestyleServiceProvider);
    setState(() => _busy = true);
    final ok = await _save(context, () async {
      final f = widget.existing;
      if (f != null) {
        await svc.logPain(
          bodyRegionId: f.injury.bodyRegionId,
          level: _level + 1,
          side: f.injury.side,
          effectOnTraining: _impacts[_impact],
          injuryId: f.injury.id,
        );
        return null;
      }
      final region = regions[_region];
      final side = bodySides[_side];
      final injuries = ref.read(injuriesProvider).valueOrNull ?? const <Injury>[];
      Injury? match;
      for (final i in injuries) {
        if (!i.isResolved && i.bodyRegionId == region.id && i.side == side) match = i;
      }
      final id = match?.id ??
          await svc.addInjury(
            name: '${side == 'not_applicable' ? '' : '${_cap(side)} '}${region.name}',
            bodyRegionId: region.id,
            side: side,
          );
      await svc.logPain(
        bodyRegionId: region.id,
        level: _level + 1,
        side: side,
        effectOnTraining: _impacts[_impact],
        injuryId: id,
      );
      return null;
    });
    if (mounted) {
      setState(() => _busy = false);
      if (ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final regions = ref.watch(bodyRegionsProvider).valueOrNull ?? const <BodyRegion>[];
    final existing = widget.existing;
    final last = _step == 2;
    final canNext = switch (_step) {
      0 => _region >= 0 && _region < regions.length,
      1 => _level >= 0,
      _ => true,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Step ${_step + 1} of 3', style: _small(context)),
        _gap(10),
        if (_step == 0) ...[
          const FieldLabel('Where?'),
          if (regions.isEmpty)
            const MutedText('Body areas appear after the first sync.')
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < regions.length; i++)
                  InkWell(
                    key: Key('flare-region-$i'),
                    onTap: () => setState(() => _region = i),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: i == _region ? p.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: i == _region ? p.primary : p.divider),
                      ),
                      child: Text(
                        regions[i].name,
                        style: TextStyle(color: i == _region ? p.onPrimary : p.text, fontSize: 14),
                      ),
                    ),
                  ),
              ],
            ),
          _gap(14),
          const FieldLabel('Which side?'),
          PillTabs(
            labels: const ['Left', 'Right', 'Both', 'N/A'],
            index: _side,
            container: true,
            onChanged: (i) => setState(() => _side = i),
          ),
        ] else if (_step == 1) ...[
          const FieldLabel('Severity · 1 mild, 10 worst'),
          _Squares(
            labels: [for (var i = 1; i <= 10; i++) '$i'],
            index: _level,
            perRow: 5,
            height: 44,
            gap: 8,
            keyPrefix: 'flare-level',
            onChanged: (i) => setState(() => _level = i),
          ),
        ] else ...[
          const FieldLabel('Impact on training'),
          PillTabs(
            labels: const ['Monitor', 'Modify', 'Avoid'],
            index: _impact,
            container: true,
            onChanged: (i) => setState(() => _impact = i),
          ),
          const SizedBox(height: 6),
          Text(_impactHelp[_impact], style: _small(context)),
        ],
        _gap(16),
        Row(
          children: [
            if (_step > (existing == null ? 0 : 1)) ...[
              Expanded(
                child: AppButton('Back', height: 46, onPressed: () => setState(() => _step--)),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: AppButton.primary(
                last ? 'Save' : 'Next',
                key: const Key('flare-next'),
                height: 46,
                onPressed:
                    !canNext || _busy
                        ? null
                        : (last ? () => _submit(regions) : () => setState(() => _step++)),
              ),
            ),
          ],
        ),
        if (existing != null) ...[
          _gap(10),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  'Move to watchlist',
                  key: const Key('flare-watchlist'),
                  height: 46,
                  onPressed:
                      _busy
                          ? null
                          : () async {
                            final ok = await _save(
                              context,
                              () => ref
                                  .read(lifestyleServiceProvider)
                                  .logPain(
                                    bodyRegionId: existing.injury.bodyRegionId,
                                    level: 0,
                                    side: existing.injury.side,
                                    injuryId: existing.injury.id,
                                  ),
                            );
                            if (ok && context.mounted) Navigator.of(context).pop();
                          },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  'Fully healed',
                  key: const Key('flare-healed'),
                  height: 46,
                  onPressed:
                      _busy
                          ? null
                          : () async {
                            final ok = await _save(
                              context,
                              () => ref
                                  .read(lifestyleServiceProvider)
                                  .updateInjury(existing.injury.id, status: 'resolved', resolvedOn: _today()),
                            );
                            if (ok && context.mounted) Navigator.of(context).pop();
                          },
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ---- Read-only synced cards ----

/// Sleep as Health Connect reported it: last night, % of goal, the window and the last 3 days. Nothing to enter.
class _SleepReadOnly extends ConsumerWidget {
  const _SleepReadOnly();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final recent = ref.watch(recentSleepProvider).valueOrNull ?? const <SleepLog>[];
    final dates = lastThreeDates();
    int secondsOn(String d) => recent.where((s) => s.localDate == d && !s.isNap).fold<int>(0, (a, s) => a + s.durationSeconds);
    final night = ref.watch(lastNightProvider);
    final todaySecs = night.seconds;
    final window =
        night.bed == null || night.wake == null
            ? null
            : '${_clockText(TimeOfDay.fromDateTime(night.bed!))} to ${_clockText(TimeOfDay.fromDateTime(night.wake!))}';
    return _Card(
      title: 'Sleep',
      sub: 'Read from Health Connect',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              todaySecs == 0 ? '–' : _hm(todaySecs),
              key: const Key('sleep-total'),
              style: TextStyle(color: p.text, fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 10),
            if (todaySecs > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '${(todaySecs / 3600 / kSleepGoalHours * 100).round()}% of ${_kg(kSleepGoalHours)}h',
                  style: _small(context, bold: true, color: p.link),
                ),
              ),
          ],
        ),
        if (window != null) Text(window, style: _small(context)),
        _gap(8),
        Text('Sleep stages are not imported yet.', style: _small(context)),
        _gap(10),
        RowList([
          for (var i = 0; i < dates.length; i++)
            RowItem(
              title: dayWord(i),
              trailing: secondsOn(dates[i]) == 0 ? '–' : _hm(secondsOn(dates[i])),
            ),
        ]),
        LinkText(
          'View full sleep history ›',
          onTap:
              () => showDialog<void>(
                context: context,
                builder:
                    (_) => ModalCard(
                      title: 'Sleep history',
                      child: recent.isEmpty
                          ? const MutedText('No sleep recorded yet.')
                          : RowList([
                            for (final s in recent)
                              RowItem(
                                title: '${s.localDate}${s.isNap ? ' · nap' : ''}',
                                trailing: _hm(s.durationSeconds),
                              ),
                          ]),
                    ),
              ),
        ),
      ],
    );
  }
}

/// Hydration for the last 3 days. Health Connect hydration import is not built yet, so the only entry route is a small
/// manual link (no delete buttons); it goes away once the import exists.
class _HydrationReadOnly extends ConsumerWidget {
  const _HydrationReadOnly();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targets = ref.watch(targetsProvider).valueOrNull;
    final dates = lastThreeDates();
    int total(String d) =>
        (ref.watch(waterForProvider(d)).valueOrNull ?? const <WaterLog>[]).fold<int>(0, (a, w) => a + w.amountMl);
    String line(int ml) => '${(ml / 1000).toStringAsFixed(2)} L';
    final goal = targets?.waterMl;
    return _Card(
      title: 'Hydration',
      sub: goal == null ? 'Set a goal in Targets' : 'Goal ${(goal / 1000).toStringAsFixed(1)} L a day',
      children: [
        RowList([
          for (var i = 0; i < dates.length; i++)
            RowItem(
              title: dayWord(i),
              trailing: goal == null || goal == 0 ? line(total(dates[i])) : '${line(total(dates[i]))} · ${(total(dates[i]) / goal * 100).round()}%',
            ),
        ]),
        Row(
          children: [
            LinkText(
              'View full history ›',
              onTap:
                  () => showDialog<void>(
                    context: context,
                    builder: (_) => const ModalCard(title: 'Hydration history', child: _HydrationHistory()),
                  ),
            ),
            const Spacer(),
            LinkText(
              '+ Add manually',
              onTap:
                  () => showDialog<void>(
                    context: context,
                    builder: (_) => const _OtherWaterDialog(),
                  ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HydrationHistory extends ConsumerWidget {
  const _HydrationHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final days = [for (var i = 0; i < 14; i++) localStampOf(DateTime(now.year, now.month, now.day - i, 12)).localDate];
    return RowList([
      for (final d in days)
        RowItem(
          title: d,
          trailing:
              '${((ref.watch(waterForProvider(d)).valueOrNull ?? const <WaterLog>[]).fold<int>(0, (a, w) => a + w.amountMl) / 1000).toStringAsFixed(2)} L',
        ),
    ]);
  }
}

/// Cardio from Health Connect, the last 3 days, no delete.
class _CardioReadOnly extends ConsumerWidget {
  const _CardioReadOnly();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(recentCardioProvider).valueOrNull ?? const <CardioSession>[];
    final dates = lastThreeDates();
    final recent = [
      for (final c in all)
        if (dates.contains(c.localDate)) c,
    ];
    RowItem item(CardioSession c) => RowItem(
      key: Key('cardio-${c.id}'),
      title: '${c.label} · ${(c.durationSeconds / 60).round()} min',
      subtitle: [
        c.localDate,
        if (c.distanceM != null) '${(c.distanceM! / 1000).toStringAsFixed(1)} km',
        if (c.caloriesKcal != null) '${c.caloriesKcal!.round()} kcal',
        if (c.avgHeartRate != null) 'avg ${c.avgHeartRate} bpm',
      ].join(' · '),
    );
    return _Card(
      title: 'Recent cardio',
      sub: 'Read from Health Connect',
      children: [
        if (recent.isEmpty) const MutedText('No cardio in the last 3 days.') else RowList([for (final c in recent) item(c)]),
        LinkText(
          'View full history ›',
          onTap:
              () => showDialog<void>(
                context: context,
                builder:
                    (_) => ModalCard(
                      title: 'Cardio history',
                      child: all.isEmpty ? const MutedText('No cardio recorded yet.') : RowList([for (final c in all) item(c)]),
                    ),
              ),
        ),
      ],
    );
  }
}

// ---- Nutrition ----

/// Add Meal sheet body. "Save to presets" only saves; "Log meal" saves and logs it as eaten now.
class _AddMealForm extends ConsumerStatefulWidget {
  const _AddMealForm();

  @override
  ConsumerState<_AddMealForm> createState() => _AddMealFormState();
}

class _AddMealFormState extends ConsumerState<_AddMealForm> {
  String _title = '';
  String _kcal = '';
  String _protein = '';
  int _category = 0;

  Future<void> _run({required bool eaten}) async {
    final svc = ref.read(lifestyleServiceProvider);
    final category = mealCategories[_category];
    final ok = await _save(context, () async {
      final id = await svc.saveMeal(
        title: _title,
        category: category,
        caloriesKcal: _num(_kcal),
        proteinG: _num(_protein),
      );
      if (eaten) await svc.logMealEaten(slot: category, mealId: id);
      return null;
    });
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('Meal name'),
        _field('e.g. Chicken and rice', (v) => _title = v, fieldKey: const Key('meal-title')),
        _gap(12),
        PillTabs(
          labels: [for (final c in mealCategories) _cap(c)],
          index: _category,
          container: true,
          layout: PillLayout.scroll,
          onChanged: (i) => setState(() => _category = i),
        ),
        _gap(12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Calories'),
                  _field('0', (v) => _kcal = v, keyboard: _decimal, suffix: 'kcal', fieldKey: const Key('meal-kcal')),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Protein'),
                  _field('0', (v) => _protein = v, keyboard: _decimal, suffix: 'g'),
                ],
              ),
            ),
          ],
        ),
        _gap(16),
        Row(
          children: [
            Expanded(
              child: AppButton(
                'Save to presets',
                key: const Key('meal-save-preset'),
                height: 48,
                onPressed: () => _run(eaten: false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton.primary(
                'Log meal',
                key: const Key('meal-log'),
                height: 48,
                onPressed: () => _run(eaten: true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _showAddMeal(BuildContext context) =>
    showEditorSheet<void>(context, title: 'Add meal', builder: (_) => const _AddMealForm());

// ---- Supplements ----

class _SupplementsCard extends ConsumerWidget {
  const _SupplementsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supplements = ref.watch(supplementsProvider).valueOrNull ?? const <Supplement>[];
    final logs = ref.watch(supplementLogsForProvider(_today())).valueOrNull ?? const <SupplementLog>[];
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
        AppButton(
          '+ Add',
          key: const Key('add-supplement'),
          height: 46,
          onPressed: () => showEditorSheet<void>(context, title: 'Add supplement', builder: (_) => const _AddSupplementForm()),
        ),
      ],
    );
  }
}

class _AddSupplementForm extends ConsumerStatefulWidget {
  const _AddSupplementForm();

  @override
  ConsumerState<_AddSupplementForm> createState() => _AddSupplementFormState();
}

class _AddSupplementFormState extends ConsumerState<_AddSupplementForm> {
  static const _units = ['g', 'mg', 'scoop', 'capsule'];
  static const _timings = ['Morning', 'Afternoon', 'Evening', 'Night'];
  String _name = '';
  String _dose = '';
  int _unit = 0;
  int _times = 0;
  int _timing = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('Name'),
        _field('e.g. Creatine', (v) => _name = v, fieldKey: const Key('supplement-name')),
        _gap(12),
        const FieldLabel('Dose'),
        _field('5', (v) => _dose = v, keyboard: _decimal),
        _gap(8),
        PillTabs(labels: _units, index: _unit, container: true, onChanged: (i) => setState(() => _unit = i)),
        _gap(12),
        const FieldLabel('Times per day'),
        PillTabs(
          labels: const ['1x', '2x', '3x', '4x'],
          index: _times,
          container: true,
          onChanged: (i) => setState(() => _times = i),
        ),
        _gap(12),
        const FieldLabel('Timing'),
        PillTabs(
          labels: _timings,
          index: _timing,
          container: true,
          layout: PillLayout.scroll,
          onChanged: (i) => setState(() => _timing = i),
        ),
        _gap(16),
        AppButton.primary(
          'Save supplement',
          key: const Key('supplement-save'),
          height: 48,
          onPressed: () async {
            final ok = await _save(
              context,
              () => ref
                  .read(lifestyleServiceProvider)
                  .addSupplement(
                    name: _name,
                    doseAmount: _num(_dose),
                    doseUnit: _units[_unit],
                    timesPerDay: _times + 1,
                    notes: 'Timing: ${_timings[_timing]}',
                  ),
            );
            if (ok && context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}

/// Last 3 days of adherence plus the stack manager.
class _AdherenceCard extends ConsumerWidget {
  const _AdherenceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supplements = ref.watch(supplementsProvider).valueOrNull ?? const <Supplement>[];
    final dates = lastThreeDates();
    String adherence(String d) {
      final logs = ref.watch(supplementLogsForProvider(d)).valueOrNull ?? const <SupplementLog>[];
      final taken = {for (final l in logs) if (l.outcome == 'taken') l.supplementId};
      final n = supplements.where((s) => taken.contains(s.id)).length;
      return supplements.isEmpty ? '–' : '$n/${supplements.length} taken';
    }

    return _Card(
      title: 'Adherence',
      children: [
        RowList([
          for (var i = 0; i < dates.length; i++) RowItem(title: dayWord(i), trailing: adherence(dates[i])),
        ]),
        LinkText(
          'Manage stack ›',
          onTap:
              () => showDialog<void>(
                context: context,
                builder: (_) => const ModalCard(title: 'Supplement stack', child: _StackManager()),
              ),
        ),
      ],
    );
  }
}

class _StackManager extends ConsumerWidget {
  const _StackManager();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supplements = ref.watch(supplementsProvider).valueOrNull ?? const <Supplement>[];
    if (supplements.isEmpty) return const MutedText('Nothing in the stack yet.');
    return RowList([
      for (final s in supplements)
        Consumer(
          builder: (context, ref, _) {
            final phase = ref.watch(supplementPhaseProvider(s.id)).valueOrNull;
            final status = phase?.status ?? 'active';
            return RowItem(
              title: s.name,
              subtitle: [_cap(status), if (supplementTiming(s.notes) != null) supplementTiming(s.notes)!].join(' · '),
              trailing: status == 'active' ? 'Pause' : 'Resume',
              onTap:
                  () => _save(
                    context,
                    () => ref
                        .read(lifestyleServiceProvider)
                        .changeSupplementPhase(s.id, status: status == 'active' ? 'paused' : 'active'),
                  ),
            );
          },
        ),
    ]);
  }
}
