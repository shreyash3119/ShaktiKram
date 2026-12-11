import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../home/presentation/home_screen.dart' show showLogWeight;
import '../../lifestyle/data/lifestyle_providers.dart';
import '../../lifestyle/data/lifestyle_models.dart';
import '../../settings/data/profile.dart';
import '../../training/presentation/training_format.dart';
import '../data/progress_local.dart';
import '../data/progress_math.dart';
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
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _pick == null
                        ? 'Dots are daily weights, the white line is the 7-day average. Daily weight moves around.'
                        : '${dateText(_ymd(shown[_pick!].at))} · ${shown[_pick!].kg.toStringAsFixed(1)} kg (average ${trendShown[_pick!].kg.toStringAsFixed(1)})',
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
      ],
    );
  }
}

class _Composition extends ConsumerWidget {
  const _Composition();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final fat = [...(ref.watch(bodyFatHistoryProvider).valueOrNull ?? const <BodyMeasurement>[])]
      ..sort((a, b) => (a.occurredAt ?? DateTime(2000)).compareTo(b.occurredAt ?? DateTime(2000)));
    final weights = ref.watch(weightPointsProvider).valueOrNull ?? const <WeightPoint>[];
    final latest = fat.isEmpty ? null : fat.last;
    double? weightAt(BodyMeasurement m) {
      if (weights.isEmpty) return null;
      final at = m.occurredAt ?? DateTime.parse('${m.localDate}T12:00:00');
      return (List.of(weights)..sort((a, b) => a.at.difference(at).abs().compareTo(b.at.difference(at).abs()))).first.kg;
    }

    final w = latest == null ? null : weightAt(latest);
    return AppCard(
      key: const Key('body-composition'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('BODY COMPOSITION', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
          const SizedBox(height: 8),
          if (latest == null)
            const MutedText('No body fat reading yet. Measure with a tape and the Navy formula, or add a reading from a scale.')
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${latest.value.toStringAsFixed(1)}%', key: const Key('body-fat-value'), style: TextStyle(color: p.text, fontSize: 32, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                Text('body fat · ${bodyFatMethodLabel(latest.method)}', style: TextStyle(color: p.muted, fontSize: 13)),
              ],
            ),
            if (w != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(child: _Tile('Fat mass', '${(w * latest.value / 100).toStringAsFixed(1)} kg')),
                    const SizedBox(width: 10),
                    Expanded(child: _Tile('Lean mass', '${(w * (1 - latest.value / 100)).toStringAsFixed(1)} kg')),
                  ],
                ),
              ),
            if (fat.length >= 2) ...[
              const SizedBox(height: 12),
              SeriesChart(
                values: [for (final m in fat) m.value],
                xs: [
                  for (final m in fat)
                    (m.occurredAt ?? DateTime.parse('${m.localDate}T12:00:00')).difference(fat.first.occurredAt ?? DateTime.parse('${fat.first.localDate}T12:00:00')).inHours / 24,
                ],
                color: p.amber,
                unit: '%',
                height: 140,
              ),
            ],
          ],
          const SizedBox(height: 12),
          AppButton('Measure body fat', key: const Key('measure-body-fat'), onPressed: () => showNavySheet(context, ref)),
        ],
      ),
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

/// Two steps: tape measurements, then the estimate with a Save button. Nothing is saved until Save.
Future<void> showNavySheet(BuildContext context, WidgetRef ref) {
  final Profile? profile = ref.read(profileProvider).valueOrNull;
  return showEditorSheet<void>(
    context,
    title: 'Measure body fat',
    builder: (ctx) => _NavyForm(heightCm: profile?.heightCm),
  );
}

class _NavyForm extends ConsumerStatefulWidget {
  const _NavyForm({this.heightCm});
  final double? heightCm;

  @override
  ConsumerState<_NavyForm> createState() => _NavyFormState();
}

class _NavyFormState extends ConsumerState<_NavyForm> {
  late final _height = TextEditingController(text: widget.heightCm == null ? '' : widget.heightCm!.toStringAsFixed(0));
  final _neck = TextEditingController();
  final _waist = TextEditingController();
  final _hip = TextEditingController();
  bool _female = false;
  double? _result;
  bool _busy = false;

  double? _n(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  void _estimate() {
    final v = navyBodyFat(
      female: _female,
      heightCm: _n(_height) ?? 0,
      neckCm: _n(_neck) ?? 0,
      waistCm: _n(_waist) ?? 0,
      hipCm: _n(_hip),
    );
    if (v == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Those numbers do not give an estimate. Check height, neck, waist (and hip).')));
      return;
    }
    setState(() => _result = v);
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      final svc = ref.read(lifestyleServiceProvider);
      await svc.logMeasurement(type: 'body_fat', value: double.parse(_result!.toStringAsFixed(1)), method: 'circumference_estimate');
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

  Widget _field(String label, TextEditingController c, {Key? key}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      key: key,
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, suffixText: 'cm'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (_result != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${_result!.toStringAsFixed(1)}%', key: const Key('navy-result'), style: TextStyle(color: p.text, fontSize: 40, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const MutedText('Estimated body fat from the U.S. Navy formula. Tape estimates are usually within 3 to 4 points, so compare readings taken the same way.'),
          const SizedBox(height: 16),
          AppButton('Save reading', key: const Key('navy-save'), kind: ButtonKind.primary, onPressed: _busy ? null : _save),
          const SizedBox(height: 8),
          AppButton('Back', key: const Key('navy-back'), onPressed: () => setState(() => _result = null)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const MutedText('Step 1 of 2. Measure with a tape, relaxed, at the narrowest neck and at the navel.'),
        const SizedBox(height: 12),
        PillTabs(labels: const ['Male', 'Female'], index: _female ? 1 : 0, container: true, onChanged: (i) => setState(() => _female = i == 1)),
        const SizedBox(height: 12),
        _field('Height', _height, key: const Key('navy-height')),
        _field('Neck', _neck, key: const Key('navy-neck')),
        _field('Waist', _waist, key: const Key('navy-waist')),
        if (_female) _field('Hip', _hip, key: const Key('navy-hip')),
        const SizedBox(height: 4),
        AppButton('Estimate', key: const Key('navy-estimate'), kind: ButtonKind.primary, onPressed: _estimate),
      ],
    );
  }
}
