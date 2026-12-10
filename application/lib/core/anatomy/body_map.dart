// Native Flutter 2D body map: reads assets/muscles.json, paints front/back muscle
// shapes with the 4-tier semantic heat palette, and resolves taps to a muscle GROUP.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_drawing/path_drawing.dart';

import 'muscle_exposure_mapper.dart';

// ------------------------------------------------------------------ palette
// Semantic tiers on the dark-navy (#090D16 / #111827) app background.

Color tierColor(ExposureTier t) {
  switch (t) {
    case ExposureTier.idle:
      return const Color(0xFF64748B); // muted slate
    case ExposureTier.underworked:
      return const Color(0xFFEF4444); // coral red
    case ExposureTier.maintenance:
      return const Color(0xFFF59E0B); // warm amber
    case ExposureTier.optimal:
      return const Color(0xFF3B82F6); // electric blue
    case ExposureTier.peak:
      return const Color(0xFF10B981); // emerald green
  }
}

double tierOpacity(ExposureTier t) {
  switch (t) {
    case ExposureTier.idle:
      return 0.60;
    case ExposureTier.underworked:
      return 0.40;
    case ExposureTier.maintenance:
      return 0.45;
    case ExposureTier.optimal:
    case ExposureTier.peak:
      return 0.50;
  }
}

const Color kSelectedBorder = Color(0xFFF8FAFC);
const Color kShapeOutline = Color(0xFF090D16);

// -------------------------------------------------------------------- bundle

class MuscleShape {
  const MuscleShape({
    required this.id,
    required this.view,
    required this.groupId,
    required this.subHeadId,
    required this.path,
  });
  final String id;
  final String view; // 'front' | 'back'
  final String groupId;
  final String subHeadId;
  final Path path; // parsed once, in the SVG coordinates of its view box
}

class MuscleBundle {
  MuscleBundle({
    required this.version,
    required this.viewRects,
    required this.groups,
    required this.shapes,
  })  : groupById = {for (final g in groups) g.id: g},
        _byView = {
          'front': [for (final s in shapes) if (s.view == 'front') s],
          'back': [for (final s in shapes) if (s.view == 'back') s],
        };

  final String version;
  final Map<String, Rect> viewRects;
  final List<MuscleGroup> groups;
  final List<MuscleShape> shapes;
  final Map<String, MuscleGroup> groupById;
  final Map<String, List<MuscleShape>> _byView;

  List<MuscleShape> shapesFor(String view) => _byView[view] ?? const [];
}

/// Parse once at startup (or in a provider) and reuse the result.
Future<MuscleBundle> loadMuscleBundle([String asset = 'assets/anatomy/muscles.json']) async {
  final j = jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>;
  final views = j['views'] as Map<String, dynamic>;
  Rect rect(String k) {
    final v = views[k] as Map<String, dynamic>;
    return Rect.fromLTWH((v['x'] as num).toDouble(), (v['y'] as num).toDouble(),
        (v['width'] as num).toDouble(), (v['height'] as num).toDouble());
  }

  return MuscleBundle(
    version: j['version'] as String,
    viewRects: {'front': rect('front'), 'back': rect('back')},
    groups: (j['groups'] as List<dynamic>)
        .map((e) => MuscleGroup.fromJson(e as Map<String, dynamic>))
        .toList(growable: false),
    shapes: (j['shapes'] as List<dynamic>).map((e) {
      final m = e as Map<String, dynamic>;
      return MuscleShape(
        id: m['id'] as String,
        view: m['view'] as String,
        groupId: m['groupId'] as String,
        subHeadId: m['subHeadId'] as String,
        path: parseSvgPathData(m['d'] as String),
      );
    }).toList(growable: false),
  );
}

// -------------------------------------------------------------------- widget

class BodyMap extends StatelessWidget {
  const BodyMap({
    super.key,
    required this.bundle,
    required this.back,
    this.groupIntensities = const {},
    this.selectedGroupId,
    this.onGroupTap,
    this.groupFills = const {},
  });

  /// Optional per-group colour that replaces the exposure tiers (used by the exercise sheet: primary blue, secondary
  /// amber, the rest slate). A group missing from this map is painted slate. Empty = use [groupIntensities].
  final Map<String, Color> groupFills;

  final MuscleBundle bundle;

  /// false = front view, true = back view.
  final bool back;

  /// groupId -> 0-10 (e.g. ExposureResult.groupIntensities). Missing = 0 (idle).
  final Map<String, int> groupIntensities;

  /// All shapes of this group get the white border; the rest are dimmed.
  final String? selectedGroupId;

  /// Fired with the tapped shape's parent group (tappable groups only).
  final ValueChanged<MuscleGroup>? onGroupTap;

  static const double _tapToleranceDp = 6.0;

  @override
  Widget build(BuildContext context) {
    final view = back ? 'back' : 'front';
    final rect = bundle.viewRects[view]!;
    final shapes = bundle.shapesFor(view);

    return AspectRatio(
      aspectRatio: rect.width / rect.height,
      child: LayoutBuilder(builder: (context, c) {
        final scale = c.maxWidth / rect.width; // dp per SVG unit
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final p = d.localPosition / scale + rect.topLeft;
            final g = _hitGroup(shapes, p, _tapToleranceDp / scale);
            if (g != null) onGroupTap?.call(g);
          },
          child: CustomPaint(
            size: Size.infinite,
            painter: _BodyPainter(
              shapes: shapes,
              rect: rect,
              groupIntensities: groupIntensities,
              selectedGroupId: selectedGroupId,
              groupFills: groupFills,
            ),
          ),
        );
      }),
    );
  }

  /// Exact hit first; if the tap fell in a seam, probe rings up to the tolerance.
  MuscleGroup? _hitGroup(List<MuscleShape> shapes, Offset p, double tol) {
    for (final r in [0.0, tol * 0.5, tol]) {
      final probes = r == 0
          ? [p]
          : [for (var i = 0; i < 8; i++) p + Offset.fromDirection(i * math.pi / 4, r)];
      for (final q in probes) {
        for (final s in shapes.reversed) {
          final g = bundle.groupById[s.groupId];
          if (g == null || !g.tappable) continue;
          if (s.path.contains(q)) return g;
        }
      }
    }
    return null;
  }
}

class _BodyPainter extends CustomPainter {
  _BodyPainter({
    required this.shapes,
    required this.rect,
    required this.groupIntensities,
    required this.selectedGroupId,
    required this.groupFills,
  });

  final Map<String, Color> groupFills;
  final List<MuscleShape> shapes;
  final Rect rect;
  final Map<String, int> groupIntensities;
  final String? selectedGroupId;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / rect.width;
    canvas.save();
    canvas.scale(scale);
    canvas.translate(-rect.left, -rect.top);

    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8 / scale // 0.8 dp
      ..strokeJoin = StrokeJoin.round
      ..color = kShapeOutline;

    for (final s in shapes) {
      Color fill;
      double opacity;
      if (groupFills.isNotEmpty) {
        final c = groupFills[s.groupId];
        fill = c ?? const Color(0xFF334155);
        opacity = c == null ? 0.55 : 0.8;
      } else {
        final tier = tierForIntensity(groupIntensities[s.groupId] ?? 0);
        fill = tierColor(tier);
        opacity = tierOpacity(tier);
      }
      if (selectedGroupId != null && s.groupId != selectedGroupId) opacity *= 0.75;
      canvas.drawPath(s.path, Paint()..color = fill.withAlpha((opacity * 255).round()));
      canvas.drawPath(s.path, outline);
    }

    // Selected group: crisp 1.5 dp border, drawn last so neighbours can't cover it.
    if (selectedGroupId != null) {
      final border = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 / scale // 1.5 dp
        ..strokeJoin = StrokeJoin.round
        ..color = kSelectedBorder;
      for (final s in shapes) {
        if (s.groupId == selectedGroupId) canvas.drawPath(s.path, border);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      old.shapes != shapes ||
      old.rect != rect ||
      old.selectedGroupId != selectedGroupId ||
      !mapEquals(old.groupFills, groupFills) ||
      !mapEquals(old.groupIntensities, groupIntensities);
}
