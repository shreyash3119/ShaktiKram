import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../intelligence/data/intelligence_composer_providers.dart';
import '../../intelligence/data/intelligence_providers.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../../home/presentation/home_screen.dart' show showLogWeight;
import '../../lifestyle/data/lifestyle_providers.dart';
import '../../lifestyle/data/lifestyle_models.dart';
import '../../settings/data/profile.dart';
import '../../training/presentation/training_dialogs.dart' show ModalCard;
import '../../training/presentation/training_format.dart';
import '../data/progress_local.dart';
import '../data/progress_math.dart';
import '../data/progress_providers.dart' show measurementsProvider;
import 'progress_charts.dart';
import 'progress_overview.dart' show PillBadge, signed;

const _ranges = ['1M', '3M', '6M', '1Y'];
const _rangeDays = [30, 90, 182, 365];

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Body: weight against its 7-day trend and goal, and body composition.
class ProgressBody extends ConsumerStatefulWidget {
  const ProgressBody({super.key});

  @override
  ConsumerState<ProgressBody> createState() => _ProgressBodyState();
}

class _ProgressBodyState extends ConsumerState<ProgressBody> {
  int _range = 1;
  int? _pick;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final all = ref.watch(weightPointsProvider).valueOrNull ?? const <WeightPoint>[];
    final goal = ref.watch(weightGoalProvider).valueOrNull;
    final trendAll = trend7(all);
    final cutoff = DateTime.now().subtract(Duration(days: _rangeDays[_range]));
    final idx = [for (var i = 0; i < all.length; i++) if (all[i].at.isAfter(cutoff)) i];
    final shown = [for (final i in idx) all[i]];
    final trendShown = [for (final i in idx) trendAll[i]];
    final rate = weeklyRate(all);

    // Weekly rate against the corridor of the goal direction: cutting -0.25 to -0.75, gaining +0.25 to +0.5 kg/week.
    Color rateColor = p.muted;
    String? corridor;
    if (rate != null && goal != null) {
      final lo = goal.cutting ? -0.75 : 0.25;
      final hi = goal.cutting ? -0.25 : 0.5;
      corridor = '${signed(lo, digits: 2)} to ${signed(hi, digits: 2)} kg/wk';
      rateColor = rate >= lo && rate <= hi
          ? p.green
          : (rate >= lo - 0.25 && rate <= hi + 0.25 ? p.amber : p.red);
    }

    Map<int, String> labels() {
      if (shown.isEmpty) return const {};
      String d(DateTime t) => dateText(_ymd(t)).split(', ').last;
      return {0: d(shown.first.at), if (shown.length > 2) shown.length ~/ 2: d(shown[shown.length ~/ 2].at), shown.length - 1: d(shown.last.at)};
    }

    final d0 = shown.isEmpty ? DateTime.now() : shown.first.at;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          key: const Key('body-weight-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('WEIGHT', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    all.isEmpty ? '–' : '${all.last.kg.toStringAsFixed(1)} kg',
                    key: const Key('body-weight-value'),
                    style: TextStyle(color: p.text, fontSize: 32, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: 10),
                  if (rate != null)
                    PillBadge('${signed(rate, digits: 2)} kg/wk', rateColor),
                ],
              ),
              if (all.isNotEmpty)
                Text(
                  '7-day average ${trendAll.last.kg.toStringAsFixed(1)} kg${corridor == null ? '' : ' · target pace $corridor'}',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              const SizedBox(height: 10),
              PillTabs(labels: _ranges, index: _range, container: true, onChanged: (i) => setState(() {
                _range = i;
                _pick = null;
              })),
              const SizedBox(height: 12),
              if (shown.length < 2)
                const MutedText('Log your weight on at least two days to see a chart.')
              else ...[
                SeriesChart(
                  values: [for (final w in shown) w.kg],
                  xs: [for (final w in shown) w.at.difference(d0).inHours / 24],
                  xLabels: labels(),
                  secondary: [for (final t in trendShown) t.kg],
                  referenceY: goal == null ? null : (y: goal.target, label: 'Goal ${goal.target.toStringAsFixed(1)}'),
                  area: false,
                  dots: true,
                  unit: '',
                  selected: _pick,
                  onSelect: (i) => setState(() => _pick = i),
                ),
                if (_pick != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${dateText(_ymd(shown[_pick!].at))} · ${shown[_pick!].kg.toStringAsFixed(1)} kg (average ${trendShown[_pick!].kg.toStringAsFixed(1)})',
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              AppButton('Log weight', key: const Key('progress-log-weight'), onPressed: () => showLogWeight(context)),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.gap),
        const _Composition(),
        const SizedBox(height: AppTheme.gap),
        const _HistoryRows(),
        const IntelligenceObservationsCard(
          screen: IntelligenceScreen.progressBody,
          title: 'M4 body composition',
        ),
      ],
    );
  }
}

DateTime _at(BodyMeasurement m) => m.occurredAt ?? DateTime.parse('${m.localDate}T12:00:00');

/// Weight (kg) closest in time to a reading, or null when no weight is logged.
double? _weightNear(List<WeightPoint> weights, DateTime at) {
  if (weights.isEmpty) return null;
  return (List.of(weights)..sort((a, b) => a.at.difference(at).abs().compareTo(b.at.difference(at).abs()))).first.kg;
}

/// Neck and waist are kept in the reading's note as `neck:38.5;waist:81.5`.
double? _noteValue(String? notes, String key) {
  for (final part in (notes ?? '').split(';')) {
    final kv = part.split(':');
    if (kv.length == 2 && kv[0].trim() == key) return double.tryParse(kv[1].trim());
  }
  return null;
}

String _stamp(DateTime t) {
  final l = t.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '${dateText(_ymd(l))} · $h:${l.minute.toString().padLeft(2, '0')} ${l.hour < 12 ? 'AM' : 'PM'}';
}

class _Composition extends ConsumerStatefulWidget {
  const _Composition();

  @override
  ConsumerState<_Composition> createState() => _CompositionState();
}

class _CompositionState extends ConsumerState<_Composition> {
  int _range = 1;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final fat = [...(ref.watch(bodyFatHistoryProvider).valueOrNull ?? const <BodyMeasurement>[])]
      ..sort((a, b) => _at(a).compareTo(_at(b)));
    final weights = ref.watch(weightPointsProvider).valueOrNull ?? const <WeightPoint>[];
    final latest = fat.isEmpty ? null : fat.last;
    final w = latest == null ? null : _weightNear(weights, _at(latest));
    final cutoff = DateTime.now().subtract(Duration(days: _rangeDays[_range]));
    final shown = [for (final m in fat) if (_at(m).isAfter(cutoff)) m];
    final delta = shown.length >= 2 ? shown.last.value - shown.first.value : null;
    final d0 = shown.isEmpty ? DateTime.now() : _at(shown.first);
    String lbl(DateTime t) => dateText(_ymd(t)).split(', ').last;

    return AppCard(
      key: const Key('body-composition'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('BODY COMPOSITION', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
              ),
              if (latest != null)
                InkWell(
                  key: const Key('measure-plus'),
                  onTap: () => showMeasureDialog(context),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(border: Border.all(color: p.divider), borderRadius: BorderRadius.circular(999)),
                    child: Text('+ Measure', style: TextStyle(color: p.text, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final allowAnthro = ref.watch(
                intelligenceDirectOutputAllowedProvider((
                  modelId: 'm4',
                  outputId: 'bmi_whtr_weight_trends',
                )),
              );
              final allowRfm = ref.watch(
                intelligenceDirectOutputAllowedProvider((
                  modelId: 'm4',
                  outputId: 'rfm_recal_bf_fm_ffm',
                )),
              );
              if (!allowAnthro && !allowRfm) {
                return const SizedBox.shrink();
              }
              final now = DateTime.now().toUtc();
              final anchor = DateTime.utc(now.year, now.month, now.day, 23, 59, 59);
              final m4 = ref.watch(intelligenceM4ResultsProvider(anchor)).valueOrNull;
              final anthro = m4?.where((r) => r.outputId == 'bmi_whtr_weight_trends').firstOrNull;
              final rfm = m4?.where((r) => r.outputId == 'rfm_recal_bf_fm_ffm').firstOrNull;
              final amap = anthro?.value is Map ? anthro!.value as Map<Object?, Object?> : null;
              final rmap = rfm?.value is Map ? rfm!.value as Map<Object?, Object?> : null;
              final bmi = amap?['bmi'];
              final whtr = amap?['whtr'];
              final bf = rmap?['bf_pct_est'];
              final fm = rmap?['fat_mass_kg'];
              final ffm = rmap?['ffm_kg'];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (allowAnthro)
                      Text(
                        'M4 metrics · BMI ${bmi is num ? bmi.toStringAsFixed(1) : '—'} · WHtR ${whtr is num ? whtr.toStringAsFixed(2) : '—'}',
                        key: const Key('m4-anthro-summary'),
                        style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    if (allowRfm)
                      Text(
                        bf is num
                            ? 'RFM estimate ${bf.toStringAsFixed(1)}% (FM ${fm is num ? fm.toStringAsFixed(1) : '—'} · FFM ${ffm is num ? ffm.toStringAsFixed(1) : '—'} kg; FFM ≠ skeletal muscle)'
                            : 'RFM estimate unavailable/abstained (separate from historical Navy records).',
                        key: const Key('m4-rfm-summary'),
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                  ],
                ),
              );
            },
          ),
          if (latest == null)
            const MutedText('No body fat reading yet.')
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${latest.value.toStringAsFixed(1)}%', key: const Key('body-fat-value'), style: TextStyle(color: p.text, fontSize: 32, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                if (delta != null)
                  PillBadge('${signed(delta, digits: 1)}%', delta <= 0 ? p.green : p.amber),
                const Spacer(),
                if (w != null)
                  Flexible(
                    child: Text(
                      'Fat ${(w * latest.value / 100).toStringAsFixed(1)} kg · Lean ${(w * (1 - latest.value / 100)).toStringAsFixed(1)} kg',
                      key: const Key('body-masses'),
                      style: TextStyle(color: p.muted, fontSize: 13),
                      textAlign: TextAlign.end,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            PillTabs(labels: _ranges, index: _range, container: true, onChanged: (i) => setState(() => _range = i)),
            const SizedBox(height: 12),
            if (shown.length < 2)
              const MutedText('Two readings in this range are needed for a chart.')
            else
              SeriesChart(
                values: [for (final m in shown) m.value],
                xs: [for (final m in shown) _at(m).difference(d0).inHours / 24],
                xLabels: {0: lbl(_at(shown.first)), shown.length - 1: lbl(_at(shown.last))},
                color: p.amber,
                unit: '%',
                height: 140,
              ),
          ],
          const SizedBox(height: 12),
          AppButton('Measure body fat', key: const Key('measure-body-fat'), onPressed: () => showMeasureDialog(context)),
          const SizedBox(height: 8),
          AppButton('Log waist (cm)', key: const Key('log-waist-standalone'), onPressed: () => showWaistDialog(context)),
        ],
      ),
    );
  }
}

/// Bottom rows: Body fat history and Weight history, each opening its full list.
class _HistoryRows extends ConsumerWidget {
  const _HistoryRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fat = ref.watch(bodyFatHistoryProvider).valueOrNull ?? const <BodyMeasurement>[];
    final weights = ref.watch(measurementsProvider('weight')).valueOrNull ?? const <BodyMeasurement>[];
    final lf = fat.isEmpty ? null : fat.first; // newest first
    final lw = weights.isEmpty ? null : weights.first;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      child: RowList([
        RowItem(
          key: const Key('body-fat-history-row'),
          title: 'Body fat history',
          subtitle: lf == null ? 'No readings yet' : null,
          trailing: lf == null ? null : '${lf.value.toStringAsFixed(1)}% · ${dateText(lf.localDate).split(', ').last}',
          chevron: lf != null,
          onTap: lf == null ? null : () => showDialog<void>(context: context, builder: (_) => const _FatHistoryDialog()),
        ),
        RowItem(
          key: const Key('body-weight-row'),
          title: 'Weight history',
          subtitle: lw == null ? 'No weight yet' : null,
          trailing: lw == null ? null : '${lw.value.toStringAsFixed(1)} kg · ${dateText(lw.localDate).split(', ').last}',
          chevron: lw != null,
          onTap: lw == null ? null : () => showDialog<void>(context: context, builder: (_) => const _WeightHistoryDialog()),
        ),
      ]),
    );
  }
}

class _FatHistoryDialog extends ConsumerWidget {
  const _FatHistoryDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fat = ref.watch(bodyFatHistoryProvider).valueOrNull ?? const <BodyMeasurement>[];
    final weights = ref.watch(weightPointsProvider).valueOrNull ?? const <WeightPoint>[];
    return ModalCard(
      title: 'Body fat history',
      child: fat.isEmpty
          ? const MutedText('No readings yet.')
          : RowList([
            for (final m in fat)
              RowItem(
                key: Key('fat-${m.id}'),
                title: '${m.value.toStringAsFixed(1)}% · ${bodyFatMethodLabel(m.method)}',
                subtitle: () {
                  final w = _weightNear(weights, _at(m));
                  final neck = _noteValue(m.notes, 'neck');
                  final waist = _noteValue(m.notes, 'waist');
                  return [
                    _stamp(_at(m)),
                    if (w != null) 'Fat ${(w * m.value / 100).toStringAsFixed(1)} kg · Lean ${(w * (1 - m.value / 100)).toStringAsFixed(1)} kg',
                    if (neck != null) 'Neck ${neck.toStringAsFixed(1)} cm',
                    if (waist != null) 'Waist ${waist.toStringAsFixed(1)} cm',
                  ].join('\n');
                }(),
              ),
          ]),
    );
  }
}

class _WeightHistoryDialog extends ConsumerWidget {
  const _WeightHistoryDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weights = ref.watch(measurementsProvider('weight')).valueOrNull ?? const <BodyMeasurement>[];
    return ModalCard(
      title: 'Weight history',
      child: RowList([
        for (final m in weights.take(60))
          RowItem(title: '${m.value.toStringAsFixed(1)} kg', subtitle: _stamp(_at(m))),
      ]),
    );
  }
}

String bodyFatMethodLabel(String? m) => switch (m) {
  'smart_scale_bia' => 'scale',
  'skinfold' => 'skinfold',
  'circumference_estimate' => 'tape (Navy)',
  _ => 'manual',
};

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InnerTile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
          Text(value, style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

/// Centered dialog: Neck and Waist with the profile height and latest weight, Calculate, then Save measurement.
/// Male U.S. Navy formula only (no sex toggle, no hip). Nothing is saved until Save.
Future<void> showMeasureDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _MeasureDialog());

class _MeasureDialog extends ConsumerStatefulWidget {
  const _MeasureDialog();

  @override
  ConsumerState<_MeasureDialog> createState() => _MeasureDialogState();
}

class _MeasureDialogState extends ConsumerState<_MeasureDialog> {
  late final _height = TextEditingController(
    text: () {
      final h = ref.read(profileProvider).valueOrNull?.heightCm;
      return h == null ? '' : h.toStringAsFixed(1);
    }(),
  );
  late final _weight = TextEditingController(
    text: () {
      final w = ref.read(weightPointsProvider).valueOrNull;
      return w == null || w.isEmpty ? '' : w.last.kg.toStringAsFixed(1);
    }(),
  );
  final _neck = TextEditingController();
  final _waist = TextEditingController();
  final DateTime _opened = DateTime.now();
  double? _result;
  bool _busy = false;

  @override
  void dispose() {
    _height.dispose();
    _weight.dispose();
    _neck.dispose();
    _waist.dispose();
    super.dispose();
  }

  double? _n(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  void _calculate() {
    final v = navyBodyFat(female: false, heightCm: _n(_height) ?? 0, neckCm: _n(_neck) ?? 0, waistCm: _n(_waist) ?? 0);
    if (v == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Those numbers do not give an estimate. Check height, neck and waist.')));
      return;
    }
    setState(() => _result = double.parse(v.toStringAsFixed(1)));
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      final svc = ref.read(lifestyleServiceProvider);
      await svc.logMeasurement(
        type: 'body_fat',
        value: _result!,
        method: 'circumference_estimate',
        notes: 'neck:${_n(_neck)!.toStringAsFixed(1)};waist:${_n(_waist)!.toStringAsFixed(1)}',
      );
      await svc.logMeasurement(type: 'waist', value: _n(_waist)!);
      messenger.showSnackBar(const SnackBar(content: Text('Saved')));
      nav.pop();
    } on ArgumentError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _box(String label, TextEditingController c, Key key) => Expanded(
    child: TextField(
      key: key,
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, isDense: true),
      onChanged: (v) {
        // Any edit makes the shown result stale.
        if (_result != null) setState(() => _result = null);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final prev = ref.watch(bodyFatHistoryProvider).valueOrNull;
    final baseline = _result ?? (prev == null || prev.isEmpty ? null : prev.first.value);
    final w = _n(_weight);
    String mass(double Function(double bf, double w) f) => _result == null || w == null ? '–' : '${f(_result!, w).toStringAsFixed(1)} kg';
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(t, style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
    );
    return ModalCard(
      title: 'Measure body fat',
      subtitle: _stamp(_opened),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('BODY FAT %', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
              const Spacer(),
              Container(
                key: const Key('measure-pill'),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(999)),
                child: Text(baseline == null ? '– %' : '${baseline.toStringAsFixed(1)} %', style: TextStyle(color: _result == null ? p.muted : p.text, fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          label('BODY MEASUREMENTS'),
          Row(children: [_box('Height (cm)', _height, const Key('navy-height')), const SizedBox(width: 10), _box('Weight (kg)', _weight, const Key('navy-weight'))]),
          const SizedBox(height: 10),
          Row(children: [_box('Neck (cm)', _neck, const Key('navy-neck')), const SizedBox(width: 10), _box('Waist (cm)', _waist, const Key('navy-waist'))]),
          const SizedBox(height: 12),
          AppButton('Calculate', key: const Key('navy-estimate'), onPressed: _calculate),
          label('RESULT'),
          Row(
            children: [
              Expanded(child: _Tile('Fat mass', mass((bf, w) => w * bf / 100))),
              const SizedBox(width: 10),
              Expanded(child: _Tile('Lean mass', mass((bf, w) => w * (1 - bf / 100)))),
            ],
          ),
          const SizedBox(height: 12),
          AppButton('Save measurement', key: const Key('navy-save'), kind: ButtonKind.primary, onPressed: _result == null || _busy ? null : _save),
        ],
      ),
    );
  }
}

/// Optional standalone waist circumference entry (cm) without requiring the
/// Navy body-fat calculator.
Future<void> showWaistDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _WaistDialog());

class _WaistDialog extends ConsumerStatefulWidget {
  const _WaistDialog();

  @override
  ConsumerState<_WaistDialog> createState() => _WaistDialogState();
}

class _WaistDialogState extends ConsumerState<_WaistDialog> {
  final _waist = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _waist.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = double.tryParse(_waist.text.trim().replaceAll(',', '.'));
    if (value == null || value < 20 || value > 250) {
      setState(() => _error = 'Enter a waist measurement between 20 and 250 cm.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await ref.read(lifestyleServiceProvider).logMeasurement(
        type: 'waist',
        value: value,
      );
      messenger.showSnackBar(const SnackBar(content: Text('Waist saved')));
      nav.pop();
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '${e.message}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ModalCard(
      title: 'Log waist',
      subtitle: 'Optional measurement in centimetres',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('waist-cm-input'),
            controller: _waist,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Waist (cm)', isDense: true),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, key: const Key('waist-error'), style: TextStyle(color: p.red, fontSize: 13)),
          ],
          const SizedBox(height: 12),
          AppButton('Save waist', key: const Key('waist-save'), kind: ButtonKind.primary, onPressed: _busy ? null : _save),
        ],
      ),
    );
  }
}
