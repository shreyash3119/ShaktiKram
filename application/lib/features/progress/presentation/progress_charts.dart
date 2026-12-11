import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// A line or area chart. Points sit at [xs] (default 0, 1, 2 ...) so uneven dates are drawn as they are. Tapping
/// selects the nearest point ([onSelect]); [selected] is drawn with a ring.
class SeriesChart extends StatelessWidget {
  const SeriesChart({
    super.key,
    required this.values,
    this.xs,
    this.xLabels = const {},
    this.secondary,
    this.referenceY,
    this.band,
    this.projection,
    this.color,
    this.area = true,
    this.dots = false,
    this.height = 180,
    this.selected,
    this.onSelect,
    this.yMin,
    this.yMax,
    this.unit = '',
  });

  final List<double> values;
  final List<double>? xs;

  /// Labels under the axis, by point index (only the ones given are drawn).
  final Map<int, String> xLabels;

  /// A second line drawn dashed over the first (the 7-day trend), same length as [values].
  final List<double>? secondary;

  /// A dashed horizontal line (the goal) and its label.
  final ({double y, String label})? referenceY;

  /// A shaded horizontal band (the weekly-rate corridor, drawn around the last point's level).
  final ({double lo, double hi})? band;

  /// A dashed continuation: (x, y) points after the data, with a shaded cone between [lo] and [hi] at the last one.
  final ({List<Offset> mid, List<Offset> lo, List<Offset> hi})? projection;

  final Color? color;
  final bool area;
  final bool dots;
  final double height;
  final int? selected;
  final ValueChanged<int>? onSelect;
  final double? yMin;
  final double? yMax;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, c) {
          final painter = _SeriesPainter(
            values: values,
            xs: xs ?? [for (var i = 0; i < values.length; i++) i.toDouble()],
            xLabels: xLabels,
            secondary: secondary,
            referenceY: referenceY,
            band: band,
            projection: projection,
            color: color ?? p.link,
            grid: p.divider,
            text: p.muted,
            amber: p.amber,
            area: area,
            dots: dots,
            selected: selected,
            yMin: yMin,
            yMax: yMax,
            unit: unit,
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: onSelect == null || values.isEmpty
                ? null
                : (d) => onSelect!(painter.nearest(d.localPosition.dx, Size(c.maxWidth, height))),
            child: CustomPaint(painter: painter, size: Size(c.maxWidth, height)),
          );
        },
      ),
    );
  }
}

class _SeriesPainter extends CustomPainter {
  _SeriesPainter({
    required this.values,
    required this.xs,
    required this.xLabels,
    required this.secondary,
    required this.referenceY,
    required this.band,
    required this.projection,
    required this.color,
    required this.grid,
    required this.text,
    required this.amber,
    required this.area,
    required this.dots,
    required this.selected,
    required this.yMin,
    required this.yMax,
    required this.unit,
  });

  final List<double> values;
  final List<double> xs;
  final Map<int, String> xLabels;
  final List<double>? secondary;
  final ({double y, String label})? referenceY;
  final ({double lo, double hi})? band;
  final ({List<Offset> mid, List<Offset> lo, List<Offset> hi})? projection;
  final Color color;
  final Color grid;
  final Color text;
  final Color amber;
  final bool area;
  final bool dots;
  final int? selected;
  final double? yMin;
  final double? yMax;
  final String unit;

  static const _left = 36.0, _bottom = 20.0, _top = 8.0, _right = 8.0;

  double get _x0 => [...xs, ...?projection?.mid.map((o) => o.dx)].reduce(math.min);
  double get _x1 {
    final m = [...xs, ...?projection?.mid.map((o) => o.dx)].reduce(math.max);
    return m == _x0 ? _x0 + 1 : m;
  }

  (double, double) _range() {
    final all = <double>[
      ...values,
      ...?secondary,
      if (referenceY != null) referenceY!.y,
      if (band != null) ...[band!.lo, band!.hi],
      ...?projection?.mid.map((o) => o.dy),
      ...?projection?.lo.map((o) => o.dy),
      ...?projection?.hi.map((o) => o.dy),
    ];
    var lo = yMin ?? all.reduce(math.min);
    var hi = yMax ?? all.reduce(math.max);
    if (hi - lo < 1e-9) {
      hi = lo + 1;
    }
    final pad = (hi - lo) * 0.12;
    return (yMin ?? lo - pad, yMax ?? hi + pad);
  }

  Offset _pt(Size s, double x, double y, double lo, double hi) => Offset(
    _left + (x - _x0) / (_x1 - _x0) * (s.width - _left - _right),
    _top + (1 - (y - lo) / (hi - lo)) * (s.height - _top - _bottom),
  );

  int nearest(double dx, Size s) {
    var best = 0;
    var d = double.infinity;
    for (var i = 0; i < xs.length; i++) {
      final px = _left + (xs[i] - _x0) / (_x1 - _x0) * (s.width - _left - _right);
      if ((px - dx).abs() < d) {
        d = (px - dx).abs();
        best = i;
      }
    }
    return best;
  }

  void _label(Canvas c, String t, Offset at, {TextAlign align = TextAlign.left, Color? col, double size = 10}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: col ?? text, fontSize: size)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = align == TextAlign.right ? at.dx - tp.width : (align == TextAlign.center ? at.dx - tp.width / 2 : at.dx);
    tp.paint(c, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final (lo, hi) = _range();
    final gridPaint = Paint()..color = grid..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final v = lo + (hi - lo) * i / 2;
      final y = _pt(size, _x0, v, lo, hi).dy;
      canvas.drawLine(Offset(_left, y), Offset(size.width - _right, y), gridPaint);
      _label(canvas, '${_num(v)}$unit', Offset(_left - 4, y), align: TextAlign.right);
    }
    if (band != null) {
      final a = _pt(size, _x0, band!.hi, lo, hi);
      final b = _pt(size, _x1, band!.lo, lo, hi);
      canvas.drawRect(Rect.fromPoints(a, b), Paint()..color = color.withValues(alpha: 0.10));
    }
    final pts = [for (var i = 0; i < values.length; i++) _pt(size, xs[i], values[i], lo, hi)];
    if (area && pts.length > 1) {
      final path = Path()..moveTo(pts.first.dx, size.height - _bottom);
      for (final o in pts) {
        path.lineTo(o.dx, o.dy);
      }
      path.lineTo(pts.last.dx, size.height - _bottom);
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.02)],
          ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
      );
    }
    if (referenceY != null) {
      final y = _pt(size, _x0, referenceY!.y, lo, hi).dy;
      _dashed(canvas, Offset(_left, y), Offset(size.width - _right, y), Paint()..color = amber..strokeWidth = 1.2);
      _label(canvas, referenceY!.label, Offset(size.width - _right, y - 8), align: TextAlign.right, col: amber);
    }
    if (projection != null && pts.isNotEmpty) {
      final p = projection!;
      final lower = [pts.last, ...[for (final o in p.lo) _pt(size, o.dx, o.dy, lo, hi)]];
      final upper = [pts.last, ...[for (final o in p.hi) _pt(size, o.dx, o.dy, lo, hi)]];
      final cone = Path()..moveTo(upper.first.dx, upper.first.dy);
      for (final o in upper.skip(1)) {
        cone.lineTo(o.dx, o.dy);
      }
      for (final o in lower.reversed) {
        cone.lineTo(o.dx, o.dy);
      }
      cone.close();
      canvas.drawPath(cone, Paint()..color = color.withValues(alpha: 0.12));
      var prev = pts.last;
      for (final o in p.mid) {
        final q = _pt(size, o.dx, o.dy, lo, hi);
        _dashed(canvas, prev, q, Paint()..color = color..strokeWidth = 1.6);
        prev = q;
      }
    }
    final line = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    if (pts.length > 1) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, line);
    }
    if (dots || pts.length == 1) {
      for (final o in pts) {
        canvas.drawCircle(o, dots ? 2.5 : 3.5, Paint()..color = color.withValues(alpha: dots ? 0.55 : 1));
      }
    }
    if (secondary != null && secondary!.length == values.length && pts.length > 1) {
      final s = [for (var i = 0; i < values.length; i++) _pt(size, xs[i], secondary![i], lo, hi)];
      final sp = Path()..moveTo(s.first.dx, s.first.dy);
      for (final o in s.skip(1)) {
        sp.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(sp, Paint()..color = Colors.white..strokeWidth = 2..style = PaintingStyle.stroke);
    }
    if (selected != null && selected! >= 0 && selected! < pts.length) {
      final o = pts[selected!];
      canvas.drawLine(Offset(o.dx, _top), Offset(o.dx, size.height - _bottom), Paint()..color = color.withValues(alpha: 0.4));
      canvas.drawCircle(o, 6, Paint()..color = color.withValues(alpha: 0.3));
      canvas.drawCircle(o, 3.5, Paint()..color = color);
    }
    xLabels.forEach((i, t) {
      if (i >= 0 && i < pts.length) {
        _label(canvas, t, Offset(pts[i].dx, size.height - 8), align: TextAlign.center);
      }
    });
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint paint) {
    final len = (b - a).distance;
    if (len == 0) return;
    final dir = (b - a) / len;
    for (var d = 0.0; d < len; d += 8) {
      c.drawLine(a + dir * d, a + dir * math.min(d + 4, len), paint);
    }
  }

  @override
  bool shouldRepaint(_SeriesPainter o) => true;
}

/// Weekly stacked columns of shares (each column's parts add to 1), with a legend by the caller.
class StackedColumns extends StatelessWidget {
  const StackedColumns({super.key, required this.columns, required this.colors, required this.labels, this.height = 150});

  final List<List<double>> columns;
  final List<Color> colors;
  final List<String> labels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < columns.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Column(
                          children: [
                            for (var z = columns[i].length - 1; z >= 0; z--)
                              if (columns[i][z] > 0)
                                Expanded(
                                  flex: math.max(1, (columns[i][z] * 1000).round()),
                                  child: Container(color: colors[z]),
                                ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(labels[i], style: TextStyle(color: p.muted, fontSize: 10)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Spider chart of percent of target per region. 100% is the ring in the middle of the scale.
class RegionRadar extends StatelessWidget {
  const RegionRadar({super.key, required this.labels, required this.percents, this.height = 240});

  final List<String> labels;
  final List<double> percents;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _RadarP(labels, percents, p.link, p.divider, p.muted, p.green)),
    );
  }
}

class _RadarP extends CustomPainter {
  _RadarP(this.labels, this.percents, this.accent, this.grid, this.text, this.ring);
  final List<String> labels;
  final List<double> percents;
  final Color accent, grid, text, ring;

  @override
  void paint(Canvas canvas, Size size) {
    final n = labels.length;
    if (n < 3) return;
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2 - 26;
    const maxPct = 150.0; // outer edge
    Offset at(int i, double pct) {
      final a = -math.pi / 2 + i * 2 * math.pi / n;
      return c + Offset(math.cos(a), math.sin(a)) * (r * (pct.clamp(0, maxPct) / maxPct));
    }
    final g = Paint()..color = grid..style = PaintingStyle.stroke..strokeWidth = 1;
    for (final pct in [50.0, 100.0, 150.0]) {
      final path = Path()..moveTo(at(0, pct).dx, at(0, pct).dy);
      for (var i = 1; i < n; i++) {
        path.lineTo(at(i, pct).dx, at(i, pct).dy);
      }
      path.close();
      canvas.drawPath(path, pct == 100 ? (Paint()..color = ring.withValues(alpha: 0.7)..style = PaintingStyle.stroke..strokeWidth = 1.2) : g);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(c, at(i, maxPct), g);
    }
    final shape = Path()..moveTo(at(0, percents[0]).dx, at(0, percents[0]).dy);
    for (var i = 1; i < n; i++) {
      shape.lineTo(at(i, percents[i]).dx, at(i, percents[i]).dy);
    }
    shape.close();
    canvas.drawPath(shape, Paint()..color = accent.withValues(alpha: 0.25));
    canvas.drawPath(shape, Paint()..color = accent..style = PaintingStyle.stroke..strokeWidth = 2);
    for (var i = 0; i < n; i++) {
      final tp = TextPainter(
        text: TextSpan(text: '${labels[i]} ${percents[i].round()}%', style: TextStyle(color: text, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout();
      final o = at(i, maxPct) + Offset.fromDirection(-math.pi / 2 + i * 2 * math.pi / n, 12);
      tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_RadarP o) => true;
}

/// A tiny line with no axes (the rolling-median trend).
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, this.color, this.height = 40});
  final List<double?> values;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparkP(values, color ?? p.link)),
    );
  }
}

class _SparkP extends CustomPainter {
  _SparkP(this.values, this.color);
  final List<double?> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Offset>[];
    final v = [for (final x in values) if (x != null) x];
    if (v.length < 2) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final span = hi - lo < 1e-9 ? 1.0 : hi - lo;
    for (var i = 0; i < values.length; i++) {
      final x = values[i];
      if (x == null) continue;
      pts.add(Offset(i / (values.length - 1) * size.width, size.height - 4 - (x - lo) / span * (size.height - 8)));
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, Paint()..color = color..strokeWidth = 2..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round);
    canvas.drawCircle(pts.last, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkP o) => true;
}
