import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/anatomy/body_map.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../../core/widgets/editor_sheet.dart';
import '../../intelligence/data/intelligence_composer_providers.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../../lifestyle/data/lifestyle_models.dart';
import '../../lifestyle/data/lifestyle_providers.dart';
import '../../training/presentation/exercise_sheet.dart' show muscleBundleProvider;
import '../data/progress_local.dart';
import '../data/progress_math.dart';

const _blue = Color(0xFF3B82F6);
const _amber = Color(0xFFF59E0B);
const _coral = Color(0xFFEF4444);
const _green = Color(0xFF10B981);

Color tierColor(MuscleRow r) {
  if (r.effective <= 0) return const Color(0xFF334155);
  if (r.target.mode == MuscleMode.priority && r.tier == MuscleTier.optimal) return _green;
  return switch (r.tier) {
    MuscleTier.optimal => _blue,
    MuscleTier.building => _amber,
    _ => _coral,
  };
}

String tierName(MuscleTier t) => switch (t) {
  MuscleTier.idle => 'Not trained',
  MuscleTier.underworked => 'Under target',
  MuscleTier.building => 'Building',
  MuscleTier.optimal => 'On target',
};

String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Muscles: the body shaded by how many effective sets each group got in the last 4 weeks (primary 1.0, secondary
/// 0.5), what is furthest from its target, and a sheet per group to adjust its target and mode.
class ProgressMuscles extends ConsumerStatefulWidget {
  const ProgressMuscles({super.key});

  @override
  ConsumerState<ProgressMuscles> createState() => _ProgressMusclesState();
}

class _ProgressMusclesState extends ConsumerState<ProgressMuscles> {
  bool _back = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final bundle = ref.watch(muscleBundleProvider).valueOrNull;
    final rows = ref.watch(muscleRowsProvider).valueOrNull ?? const <MuscleRow>[];
    final goals = rows.where((r) => r.isGoal).toList();
    int count(bool Function(MuscleRow) f) => goals.where(f).length;
    final gaps = [for (final r in goals) if (r.percent < 100) r]
      ..sort((a, b) {
        final pa = a.target.mode == MuscleMode.priority ? 0 : 1;
        final pb = b.target.mode == MuscleMode.priority ? 0 : 1;
        return pa != pb ? pa.compareTo(pb) : (b.target.min - b.effective).compareTo(a.target.min - a.effective);
      });
    final fills = {for (final r in rows) if (r.isGoal) r.group.id: tierColor(r)};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          key: const Key('muscle-map'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('MUSCLE EXPOSURE · 4 WEEKS', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
              if (ref.watch(
                intelligenceDirectOutputAllowedProvider((
                  modelId: 'm3',
                  outputId: 'm01_direct_m02_indirect_exposure',
                )),
              ))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Map shading uses legacy blended heuristic (display only; separate M01/M02 counts appear below).',
                    key: const Key('m3-legacy-map-note'),
                    style: TextStyle(color: p.muted, fontSize: 11),
                  ),
                ),
              const SizedBox(height: 10),
              PillTabs(labels: const ['Front', 'Back'], index: _back ? 1 : 0, container: true, onChanged: (i) => setState(() => _back = i == 1)),
              const SizedBox(height: 12),
              if (bundle != null)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: BodyMap(
                      bundle: bundle,
                      back: _back,
                      groupFills: fills,
                      onGroupTap: (g) {
                        final r = rows.where((x) => x.group.id == g.id).firstOrNull;
                        if (r != null) showMuscleSheet(context, ref, r);
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _Count('On target', count((r) => r.tier == MuscleTier.optimal), _blue)),
                  Expanded(child: _Count('Building', count((r) => r.tier == MuscleTier.building), _amber)),
                  Expanded(child: _Count('Under', count((r) => r.tier == MuscleTier.underworked), _coral)),
                  Expanded(child: _Count('Idle', count((r) => r.tier == MuscleTier.idle), const Color(0xFF64748B))),
                ],
              ),
              const SizedBox(height: 4),
              Text('${goals.length} of ${rows.length} groups are goals. Tap a muscle for its detail.', style: TextStyle(color: p.muted, fontSize: 12)),
            ],
          ),
        ),
        const IntelligenceObservationsCard(
          screen: IntelligenceScreen.progressMuscles,
          title: 'M3 muscle context',
        ),
        const SizedBox(height: AppTheme.gap),
        AppCard(
          key: const Key('muscle-gaps'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Biggest gaps'),
              const SizedBox(height: 8),
              if (gaps.isEmpty) MutedText(rows.isEmpty ? 'Nothing to show yet.' : 'Every goal group is at its target.'),
              for (final r in gaps.take(5))
                InkWell(
                  key: Key('gap-${r.group.id}'),
                  onTap: () => showMuscleSheet(context, ref, r),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${r.group.label}${r.target.mode == MuscleMode.priority ? ' · priority' : ''}',
                                style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text('${_n(r.effective)} / ${_n(r.target.min)} sets', style: TextStyle(color: tierColor(r), fontSize: 13, fontWeight: FontWeight.w700)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (r.percent / 100).clamp(0.0, 1.0),
                            minHeight: 6,
                            color: tierColor(r),
                            backgroundColor: p.tile,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value, this.color);
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      children: [
        Text('$value', style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.w800)),
        Text(label, style: TextStyle(color: p.muted, fontSize: 11)),
      ],
    );
  }
}

/// One group: sets against target, where they came from, the last four weeks, and its mode and target range.
Future<void> showMuscleSheet(BuildContext context, WidgetRef ref, MuscleRow row) {
  return showEditorSheet<void>(
    context,
    title: row.group.label,
    builder: (ctx) => _MuscleSheet(row: row),
  );
}

class _MuscleSheet extends ConsumerStatefulWidget {
  const _MuscleSheet({required this.row});
  final MuscleRow row;

  @override
  ConsumerState<_MuscleSheet> createState() => _MuscleSheetState();
}

class _MuscleSheetState extends ConsumerState<_MuscleSheet> {
  late MuscleMode _mode = widget.row.target.mode;
  late double _min = widget.row.target.min;
  late double _max = widget.row.target.max;
  bool _busy = false;

  Future<void> _save({bool reset = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      final current = {...?ref.read(targetsProvider).valueOrNull?.muscleTargets};
      if (reset) {
        current.remove(widget.row.group.id);
      } else {
        current[widget.row.group.id] = MuscleTarget(_min, _max, _mode);
      }
      await ref.read(lifestyleServiceProvider).setTargets(muscleTargets: current, reason: 'Muscle target');
      messenger.showSnackBar(const SnackBar(content: Text('Saved')));
      nav.pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _stepper(String label, double v, ValueChanged<double> on, {Key? key}) {
    final p = context.pal;
    return Row(
      key: key,
      children: [
        Expanded(child: Text(label, style: TextStyle(color: p.muted, fontSize: 14))),
        IconButton(onPressed: v > 0 ? () => on(v - 4) : null, icon: const Icon(Icons.remove_circle_outline)),
        SizedBox(width: 36, child: Text(_n(v), textAlign: TextAlign.center, style: TextStyle(color: p.text, fontWeight: FontWeight.w700))),
        IconButton(onPressed: () => on(v + 4), icon: const Icon(Icons.add_circle_outline)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = widget.row;
    final weeks = r.sets.weekly;
    final top = weeks.fold(1.0, (a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(_n(r.effective), key: const Key('muscle-effective'), style: TextStyle(color: tierColor(r), fontSize: 36, fontWeight: FontWeight.w800)),
            const SizedBox(width: 8),
            Text('of ${_n(r.target.min)}–${_n(r.target.max)} effective sets · ${tierName(r.tier)}', style: TextStyle(color: p.muted, fontSize: 13)),
          ],
        ),
        const SizedBox(height: 4),
        Text('${r.sets.direct} direct sets (×1.0) + ${r.sets.indirect} indirect sets (×0.5) in the last 28 days.', style: TextStyle(color: p.muted, fontSize: 13)),
        const SizedBox(height: 14),
        SizedBox(
          height: 70,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(_n(weeks[i]), style: TextStyle(color: p.text, fontSize: 11)),
                        const SizedBox(height: 2),
                        Container(height: (weeks[i] / top * 40).clamp(2.0, 40.0), decoration: BoxDecoration(color: tierColor(r), borderRadius: BorderRadius.circular(3))),
                        const SizedBox(height: 2),
                        Text('W${i + 1}', style: TextStyle(color: p.muted, fontSize: 10)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 28),
        Text('MODE', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final m in MuscleMode.values)
              ChoiceChip(key: Key('mode-${m.wire}'), label: Text(m.label), selected: _mode == m, onSelected: (_) => setState(() => _mode = m)),
          ],
        ),
        if (_mode == MuscleMode.notAGoal)
          const Padding(padding: EdgeInsets.only(top: 6), child: MutedText('Left out of the radar, counts and gaps.', size: 13)),
        const SizedBox(height: 10),
        _stepper('Minimum sets / 4 weeks', _min, (v) => setState(() {
          _min = v;
          if (_max < _min) _max = _min;
        }), key: const Key('target-min')),
        _stepper('Maximum sets / 4 weeks', _max, (v) => setState(() => _max = v < _min ? _min : v), key: const Key('target-max')),
        const SizedBox(height: 12),
        AppButton('Save', key: const Key('muscle-save'), kind: ButtonKind.primary, onPressed: _busy ? null : () => _save()),
        const SizedBox(height: 8),
        AppButton('Reset to default', key: const Key('muscle-reset'), onPressed: _busy ? null : () => _save(reset: true)),
      ],
    );
  }
}
