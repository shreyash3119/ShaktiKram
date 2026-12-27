import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/time/local_stamp.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../../core/widgets/insight_status.dart' show ageText;
import '../../../core/widgets/meters.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../../core/widgets/tab_slider.dart';
import '../../training/presentation/training_dialogs.dart' show ModalCard;
import '../data/lifestyle_models.dart';
import '../../intelligence/data/intelligence_composer_providers.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../data/lifestyle_readiness.dart';
import '../data/lifestyle_providers.dart';
import '../data/lifestyle_service.dart';
import '../data/health_sync_providers.dart';
import '../data/step_providers.dart';
import 'step_import_card.dart';
import 'steps_widgets.dart';

part 'lifestyle_redesign_part.dart';

/// Lifestyle section: Overview, Recovery, Nutrition, Supplements and Activity. Everything is read from the phone and
/// saved through [LifestyleService] (local first, synced later). Wording stays observational, never medical advice.
/// Sleep, steps and cardio are read-only: they come from Health Connect. Readiness is worked out on the phone from the
/// check-in (see lifestyle_readiness.dart); the server briefing keeps its own calculation for the Training screen.
class LifestyleScreen extends ConsumerStatefulWidget {
  const LifestyleScreen({super.key});

  @override
  ConsumerState<LifestyleScreen> createState() => _LifestyleScreenState();
}

class _LifestyleScreenState extends ConsumerState<LifestyleScreen> {
  static const _tabs = [
    'Overview',
    'Recovery',
    'Nutrition',
    'Supplements',
    'Activity',
  ];
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    // Opened from another screen (Home) before this screen existed: take the request once.
    final tab = ref.read(lifestyleTabRequestProvider);
    final focus = ref.read(lifestyleFocusProvider);
    if (tab != null) _tab = tab.clamp(0, _tabs.length - 1);
    if (focus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus(focus);
      });
    }
    if (tab != null || focus != null) {
      Future.microtask(() {
        ref.read(lifestyleTabRequestProvider.notifier).state = null;
        ref.read(lifestyleFocusProvider.notifier).state = null;
      });
    }
  }

  bool _expandCheckin = false;
  final _checkinKey = GlobalKey();
  final _mealsKey = GlobalKey();

  void _go(int i) => setState(() => _tab = i);

  void _focus(LifestyleFocus f) {
    setState(() {
      _tab = f == LifestyleFocus.readinessCheckin ? 1 : 2;
      _expandCheckin = f == LifestyleFocus.readinessCheckin;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final target =
          (f == LifestyleFocus.readinessCheckin ? _checkinKey : _mealsKey)
              .currentContext;
      if (target != null) {
        await Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 250),
        );
      }
      if (!mounted) return;
      if (f == LifestyleFocus.mealLogger) unawaited(_showAddMeal(context));
      setState(() => _expandCheckin = false);
    });
  }

  List<Widget> _content(int tab) {
    switch (tab) {
      case 1:
        final allowM2Wellness = ref.watch(
          intelligenceDirectOutputAllowedProvider((
            modelId: 'm2',
            outputId: 'checkin_descriptive_summary',
          )),
        );
        final latestCheckin =
            ref.watch(recentCheckinsProvider).valueOrNull?.firstOrNull;
        return [
          if (allowM2Wellness) ...[
            DescriptiveWellnessCard(
              localDate: latestCheckin?.localDate,
              energy: latestCheckin?.energy,
              sleepQuality: latestCheckin?.sleepQuality,
              motivation: latestCheckin?.motivation,
              soreness: latestCheckin?.soreness,
              fatigue: latestCheckin?.fatigue,
              stress: latestCheckin?.stress,
            ),
            const SizedBox(height: AppTheme.gap),
            _ReadinessCard(
              key: _checkinKey,
              expand: _expandCheckin,
              descriptiveOnly: true,
            ),
          ] else
            _ReadinessCard(key: _checkinKey, expand: _expandCheckin),
          const IntelligenceObservationsCard(
            screen: IntelligenceScreen.lifestyle,
            title: 'M2 wellness context',
          ),
          const _WatchlistCard(),
          const _InjuryRestrictionRows(),
          const _SleepReadOnly(),
        ];
      case 2:
        return [
          const _NutritionToday(),
          const _SavedMeals(),
          _TodaysMeals(key: _mealsKey),
        ];
      case 3:
        return const [_SupplementsCard(), _AdherenceCard()];
      case 4:
        return const [
          StepsSummaryCard(),
          _StepsImportRow(),
          _CardioReadOnly(),
          _HydrationReadOnly(),
        ];
      default:
        return [
          const _SyncStrip(),

          _KpiTiles(
            onGo: _go,
            onReadiness: () => _focus(LifestyleFocus.readinessCheckin),
          ),

          _QuickLogGrid(
            onCheckin: () => _focus(LifestyleFocus.readinessCheckin),
            onMeal: () => _focus(LifestyleFocus.mealLogger),
            onGo: _go,
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    // Deep links from other screens: open a tab, or a tab and a spot in it.
    ref.listen<int?>(lifestyleTabRequestProvider, (_, v) {
      if (v == null) return;
      ref.read(lifestyleTabRequestProvider.notifier).state = null;
      _go(v.clamp(0, _tabs.length - 1));
    });
    ref.listen<LifestyleFocus?>(lifestyleFocusProvider, (_, v) {
      if (v == null) return;
      ref.read(lifestyleFocusProvider.notifier).state = null;
      _focus(v);
    });
    return ScreenFrame(
      title: 'Lifestyle',
      subtitle: 'Recovery, nutrition & daily habits',
      trailing: _TargetsPill(
        onTap:
            () => showEditorSheet<void>(
              context,
              title: 'Targets',
              builder: (_) => const _Targets(),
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

/// Read-only Health Connect step import status. Manual step entry was removed: steps come from the phone.
class _StepsImportRow extends StatelessWidget {
  const _StepsImportRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 12, bottom: 12),
      child: SizedBox(height: 62, child: StepImportCard()),
    );
  }
}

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
  String ok = 'Saved',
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

// ---- Overview ----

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

String _clockText(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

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
    final meals = ref.watch(mealLookupProvider).valueOrNull ?? const <String, Meal>{};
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
        if (kcalTarget != null) ...[
          _gap(4),
          Text(
            t.kcal <= kcalTarget
                ? '${_kg(kcalTarget - t.kcal)} kcal left'
                : '${_kg(t.kcal - kcalTarget)} kcal over',
            key: const Key('nutrition-kcal-left'),
            style: _small(context),
          ),
        ],
        if (targets?.proteinG != null) ...[
          _gap(12),
          MeterBar(
            value: (t.protein / targets!.proteinG!).clamp(0, 1).toDouble(),
            trackColor: p.tile,
          ),
          _gap(4),
          Text(
            t.protein <= targets.proteinG!
                ? '${_kg(targets.proteinG! - t.protein)} g protein left'
                : 'Protein target reached',
            style: _small(context),
          ),
        ],
        if (t.estimated) ...[
          _gap(8),
          const MutedText('Includes estimates.', size: 14),
        ],
      ],
    );
  }
}

class _TodaysMeals extends ConsumerWidget {
  const _TodaysMeals({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan =
        ref.watch(mealPlanForProvider(_today())).valueOrNull ??
        const <MealPlanEntry>[];
    final meals = ref.watch(mealLookupProvider).valueOrNull ?? const <String, Meal>{};
    return _Card(
      title: 'Today’s meals',
      children: [
        if (plan.isEmpty)
          const NoteRow('No meals yet today.')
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
        _gap(10),
        AppButton.primary(
          '+ Add meal',
          key: const Key('add-meal'),
          height: 46,
          onPressed: () => _showAddMeal(context),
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
        LinkText(
          'Manage (${meals.length}) ›',
          onTap:
              () => showDialog<void>(
                context: context,
                builder:
                    (_) => const ModalCard(title: 'Saved meals', child: _SavedMealsManager()),
              ),
        ),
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
              trailing: '+ Log',
              onTap:
                  () => _save(
                    context,
                    () => ref
                        .read(lifestyleServiceProvider)
                        .logMealEaten(slot: m.category, mealId: m.id),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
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
          'Only filled boxes change. Earlier targets stay in history. Sleep goal is fixed at 8 h for now.',
          size: 15,
        ),
      ],
    );
  }
}

// ---- Supplements ----

class _SupplementRow extends ConsumerWidget {
  const _SupplementRow({required this.supplement, required this.logs});

  final Supplement supplement;
  final List<SupplementLog> logs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final phase = ref.watch(supplementPhaseProvider(supplement.id)).valueOrNull;
    final snoozedUntil = ref.watch(snoozedSupplementsProvider)[supplement.id];
    final snoozed =
        snoozedUntil != null && snoozedUntil.isAfter(DateTime.now());
    final svc = ref.read(lifestyleServiceProvider);
    final taken = logs.any((l) => l.outcome == 'taken');
    final skipped = !taken && logs.any((l) => l.outcome == 'skipped');
    final status = phase?.status ?? 'active';
    final dose =
        phase?.doseAmount == null
            ? null
            : '${_kg(phase!.doseAmount!)} ${phase.doseUnit ?? ''}'.trim();
    final timing = supplementTiming(supplement.notes);
    final bar = taken ? p.green : (skipped ? p.amber : p.faint);
    Widget pill(String label, VoidCallback? onTap, {Key? key}) => Expanded(
      child: AppButton(label, key: key, height: 38, onPressed: onTap),
    );
    void snooze() {
      final m = Map.of(ref.read(snoozedSupplementsProvider));
      m[supplement.id] = DateTime.now().add(const Duration(hours: 1));
      ref.read(snoozedSupplementsProvider.notifier).state = m;
    }

    final enabled = status == 'active';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 4,
            height: 78,
            decoration: BoxDecoration(
              color: bar,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  supplement.name,
                  style: TextStyle(
                    color: p.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  [
                    if (dose != null) dose,
                    '${phase?.timesPerDay ?? 1}× a day',
                    if (timing != null) timing,
                    if (!enabled)
                      _cap(status)
                    else if (taken)
                      'Taken'
                    else if (skipped)
                      'Skipped'
                    else if (snoozed)
                      'Snoozed 1 h'
                    else
                      'Pending',
                  ].join(' · '),
                  style: _small(context),
                ),
                _gap(8),
                Row(
                  children: [
                    pill(
                      'Taken',
                      enabled
                          ? () => _save(
                            context,
                            () => svc.logSupplement(supplement.id),
                          )
                          : null,
                      key: Key('taken-${supplement.id}'),
                    ),
                    const SizedBox(width: 8),
                    pill(
                      'Skip',
                      enabled
                          ? () => _save(
                            context,
                            () => svc.logSupplement(
                              supplement.id,
                              outcome: 'skipped',
                            ),
                          )
                          : null,
                    ),
                    const SizedBox(width: 8),
                    pill(
                      'Snooze',
                      enabled && !taken ? snooze : null,
                      key: Key('snooze-${supplement.id}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Manage dialog: the saved meals with a Delete on each. Deleting only removes it from this list.
class _SavedMealsManager extends ConsumerWidget {
  const _SavedMealsManager();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meals = ref.watch(mealsProvider).valueOrNull ?? const <Meal>[];
    if (meals.isEmpty) return const MutedText('No saved meals.');
    return RowList([
      for (final m in meals)
        RowItem(
          key: Key('manage-meal-${m.id}'),
          title: m.title,
          subtitle: [
            _cap(m.category),
            if (m.caloriesKcal != null) '${_kg(m.caloriesKcal!)} kcal',
            if (m.proteinG != null) '${_kg(m.proteinG!)} g protein',
          ].join(' · '),
          trailing: 'Delete',
          trailingColor: context.pal.red,
          onTap: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder:
                  (d) => AlertDialog(
                    title: Text('Delete ${m.title}?'),
                    content: const Text(
                      'It is removed from your saved meals. Meals you already logged keep their calories and protein.',
                    ),
                    actions: [
                      TextButton(
                        key: const Key('delete-meal-cancel'),
                        onPressed: () => Navigator.of(d).pop(false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        key: const Key('delete-meal-confirm'),
                        onPressed: () => Navigator.of(d).pop(true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
            );
            if (ok == true && context.mounted) {
              await _save(context, () => ref.read(lifestyleServiceProvider).deleteMeal(m.id), ok: 'Deleted');
            }
          },
        ),
    ]);
  }
}
