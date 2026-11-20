import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/time/local_stamp.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../training/presentation/training_dialogs.dart' show ModalCard;
import '../data/lifestyle_models.dart';
import '../data/lifestyle_providers.dart';
import '../data/lifestyle_service.dart';

const _methods = ['manual', 'smart_scale_bia', 'skinfold', 'circumference_estimate'];
const _methodNames = ['Manual', 'Smart scale', 'Skinfold', 'Tape estimate'];

String bodyFatMethodText(String? m) {
  final i = _methods.indexOf(m ?? '');
  return i < 0 ? 'Method not stated' : _methodNames[i];
}

String _pct(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// The change from the reading before, as text like "-0.4 points", or null for the first reading.
String? bodyFatChangeText(List<BodyMeasurement> newestFirst, int index) {
  if (index + 1 >= newestFirst.length) return null;
  final d = newestFirst[index].value - newestFirst[index + 1].value;
  if (d.abs() < 0.05) return 'no change';
  return '${d > 0 ? '+' : '-'}${_pct(d.abs())} points';
}

/// Body fat on the Lifestyle screen: latest reading, the one before, history, a trend line and corrections.
/// Readings come from the same records Progress > Body reads, and are only ever typed in by the user.
class BodyFatCard extends ConsumerWidget {
  const BodyFatCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final async = ref.watch(bodyFatHistoryProvider);
    final list = async.valueOrNull ?? const <BodyMeasurement>[];
    final latest = list.isEmpty ? null : list.first;
    final change = latest == null ? null : bodyFatChangeText(list, 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Body fat', style: TextStyle(color: p.text, fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (async.isLoading && list.isEmpty)
              const MutedText('Loading…')
            else if (async.hasError && list.isEmpty)
              const MutedText('Could not read body fat from this phone.')
            else if (latest == null)
              const MutedText('No body-fat readings yet. Add one you measured yourself; nothing is estimated for you.')
            else ...[
              Text('${_pct(latest.value)}%', key: const Key('bodyfat-latest'), style: TextStyle(color: p.text, fontSize: 34, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('${latest.localDate} · ${bodyFatMethodText(latest.method)}', style: TextStyle(color: p.muted, fontSize: 15)),
              if (list.length > 1) ...[
                const SizedBox(height: 8),
                Text(
                  'Before: ${_pct(list[1].value)}% on ${list[1].localDate}${change == null ? '' : ' · $change'}',
                  key: const Key('bodyfat-previous'),
                  style: TextStyle(color: p.muted, fontSize: 15),
                ),
              ],
              if (list.length > 1) ...[
                const SizedBox(height: 12),
                SizedBox(height: 56, width: double.infinity, child: CustomPaint(key: const Key('bodyfat-trend'), painter: _Trend([for (final m in list.take(12).toList().reversed) m.value], p.primary, p.divider))),
              ],
            ],
            const SizedBox(height: 14),
            AppButton('Add reading', key: const Key('bodyfat-add'), onPressed: () => showDialog<void>(context: context, builder: (_) => const _BodyFatForm())),
            if (list.isNotEmpty) ...[
              const SizedBox(height: 8),
              LinkText('History ›', onTap: () => showDialog<void>(context: context, builder: (_) => const _BodyFatHistory())),
            ],
          ],
        ),
      ),
    );
  }
}

class _Trend extends CustomPainter {
  _Trend(this.values, this.line, this.grid);

  final List<double> values;
  final Color line;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var lo = values.reduce((a, b) => a < b ? a : b);
    var hi = values.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 1) {
      lo -= 0.5;
      hi += 0.5;
    }
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = grid);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - (values[i] - lo) / (hi - lo) * (size.height - 6) - 3;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, Paint()..color = line..style = PaintingStyle.stroke..strokeWidth = 2.5..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_Trend old) => old.values != values || old.line != line;
}

class _BodyFatHistory extends ConsumerWidget {
  const _BodyFatHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(bodyFatHistoryProvider).valueOrNull ?? const <BodyMeasurement>[];
    return ModalCard(
      title: 'Body-fat history',
      subtitle: 'Tap a reading to correct it. The old reading is kept.',
      child: list.isEmpty
          ? const MutedText('No readings yet.')
          : RowList([
              for (var i = 0; i < list.length; i++)
                RowItem(
                  key: Key('bodyfat-${list[i].id}'),
                  title: '${_pct(list[i].value)}%',
                  subtitle: '${list[i].localDate} · ${bodyFatMethodText(list[i].method)}${bodyFatChangeText(list, i) == null ? '' : ' · ${bodyFatChangeText(list, i)}'}',
                  trailing: 'Correct',
                  onTap: () => showDialog<void>(context: context, builder: (_) => _BodyFatForm(correcting: list[i])),
                ),
            ]),
    );
  }
}

class _BodyFatForm extends ConsumerStatefulWidget {
  const _BodyFatForm({this.correcting});

  final BodyMeasurement? correcting;

  @override
  ConsumerState<_BodyFatForm> createState() => _BodyFatFormState();
}

class _BodyFatFormState extends ConsumerState<_BodyFatForm> {
  late String _value = widget.correcting == null ? '' : _pct(widget.correcting!.value);
  late String _date = widget.correcting?.localDate ?? localStampOf(DateTime.now()).localDate;
  late int _method = widget.correcting == null ? -1 : _methods.indexOf(widget.correcting!.method ?? '');
  bool _busy = false;

  Future<void> _pick() async {
    final d = await showDatePicker(context: context, initialDate: DateTime.tryParse(_date) ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime.now());
    if (d != null && mounted) setState(() => _date = localStampOf(d).localDate);
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final v = double.tryParse(_value.trim().replaceAll(',', '.'));
    if (v == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Type the body-fat percentage.')));
      return;
    }
    if (_method < 0) {
      messenger.showSnackBar(const SnackBar(content: Text('Say how it was measured.')));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(lifestyleServiceProvider).logMeasurement(type: 'body_fat', value: v, method: _methods[_method], date: _date, correctsId: widget.correcting?.id);
      messenger.showSnackBar(SnackBar(content: Text(widget.correcting == null ? 'Saved' : 'Corrected. The old reading is kept.')));
      nav.pop();
    } on ArgumentError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ModalCard(
      title: widget.correcting == null ? 'Add body fat' : 'Correct reading',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FieldBox(fieldKey: const Key('bodyfat-value'), hint: 'Body fat %', initial: _value, keyboard: const TextInputType.numberWithOptions(decimal: true), textAlign: TextAlign.start, suffix: '%', onChanged: (v) => _value = v),
          const SizedBox(height: 10),
          InkWell(
            key: const Key('bodyfat-date'),
            onTap: _pick,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(AppTheme.radius)),
              child: Row(children: [Text('Date', style: TextStyle(color: p.muted, fontSize: 16)), const Spacer(), Text(_date, style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w700))]),
            ),
          ),
          const SizedBox(height: 10),
          const FieldLabel('How was it measured?'),
          PillTabs(labels: _methodNames, index: _method, layout: PillLayout.scroll, onChanged: (i) => setState(() => _method = i)),
          const SizedBox(height: 14),
          AppButton(_busy ? 'Saving…' : 'Save', key: const Key('bodyfat-save'), onPressed: _busy ? null : _submit),
        ],
      ),
    );
  }
}
