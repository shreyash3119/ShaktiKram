// Backend data adapter: workout-set data  ->  0-10 intensity per muscle group,
// plus everything the three Progress -> Muscles cards need.
//
// Pure Dart (no Flutter imports) so it can be unit-tested with `dart test`.
// The group definitions come from assets/muscles.json (see body_map.dart).
import 'dart:math' as math;

// ---------------------------------------------------------------- group model

class SubHead {
  const SubHead({required this.id, required this.label});
  final String id;
  final String label;

  factory SubHead.fromJson(Map<String, dynamic> j) =>
      SubHead(id: j['id'] as String, label: j['label'] as String);
}

class MuscleGroup {
  const MuscleGroup({
    required this.id,
    required this.label,
    required this.primaryView,
    required this.tappable,
    required this.targetMin,
    required this.targetMax,
    required this.subHeads,
    required this.shapeIds,
  });

  final String id;
  final String label;

  /// 'front' or 'back' - the view the body map should flip to for this group.
  final String primaryView;
  final bool tappable;

  /// targetSets4Wk[0]: minimum effective sets (28 days) that counts as "optimal".
  final double targetMin;
  final double targetMax;
  final List<SubHead> subHeads;
  final List<String> shapeIds;

  factory MuscleGroup.fromJson(Map<String, dynamic> j) {
    final t = (j['targetSets4Wk'] as List<dynamic>).map((e) => (e as num).toDouble()).toList();
    return MuscleGroup(
      id: j['id'] as String,
      label: j['label'] as String,
      primaryView: j['primaryView'] as String,
      tappable: j['tappable'] as bool,
      targetMin: t[0],
      targetMax: t[1],
      subHeads: (j['subHeads'] as List<dynamic>)
          .map((e) => SubHead.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      shapeIds: (j['shapeIds'] as List<dynamic>).cast<String>().toList(growable: false),
    );
  }
}

// ------------------------------------------------------------------ tiers

enum ExposureTier { idle, underworked, maintenance, optimal, peak }

/// 0 idle | 1-3 underworked | 4-6 maintenance | 7-8 optimal | 9-10 peak
ExposureTier tierForIntensity(int i) {
  if (i <= 0) return ExposureTier.idle;
  if (i <= 3) return ExposureTier.underworked;
  if (i <= 6) return ExposureTier.maintenance;
  if (i <= 8) return ExposureTier.optimal;
  return ExposureTier.peak;
}

// ------------------------------------------------------------ backend input

/// Sets for one sub-head over the window. Credit = direct + supporting * 0.5.
class SubHeadSets {
  const SubHeadSets({this.direct = 0, this.supporting = 0});
  final double direct;
  final double supporting;
  double get effective => direct + supporting * 0.5;

  factory SubHeadSets.fromJson(Map<String, dynamic> j) => SubHeadSets(
        direct: (j['direct'] as num?)?.toDouble() ?? 0,
        supporting: (j['supporting'] as num?)?.toDouble() ?? 0,
      );
}

/// Contract the backend / local DB provides (see docs/sample_exposure_input.json).
/// Keys are canonical sub-head ids WITHOUT -left/-right (e.g. "biceps-long").
class ExposureInput {
  const ExposureInput({
    required this.windowDays,
    required this.subHeadSets,
    this.userRatings = const {},
  });

  final int windowDays;
  final Map<String, SubHeadSets> subHeadSets;

  /// groupId -> self-assessed development rating 1-5.
  final Map<String, int> userRatings;

  factory ExposureInput.fromJson(Map<String, dynamic> j) {
    final sets = (j['subHeadSets'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final ratings = (j['userRatings'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    return ExposureInput(
      windowDays: (j['windowDays'] as num?)?.toInt() ?? 28,
      subHeadSets: sets.map((k, v) => MapEntry(k, SubHeadSets.fromJson(v as Map<String, dynamic>))),
      userRatings: ratings.map((k, v) => MapEntry(k, (v as num).toInt())),
    );
  }
}

// ----------------------------------------------------------------- results

class SubHeadRow {
  const SubHeadRow({required this.id, required this.label, required this.sets});
  final String id;
  final String label;
  final double sets; // effective sets
}

/// Card B - "Selected Muscle Detail".
class GroupDetail {
  const GroupDetail({
    required this.group,
    required this.rows,
    required this.totalSets,
    required this.intensity,
    required this.tier,
    required this.rating,
    required this.insight,
  });
  final MuscleGroup group;
  final List<SubHeadRow> rows;
  final double totalSets;
  final int intensity;
  final ExposureTier tier;
  final int? rating; // 1-5, null if the user hasn't rated it
  final String insight; // one line
}

/// Card C - "Priority Focus" chip.
class PriorityFocus {
  const PriorityFocus({required this.group, required this.intensity, required this.deficit});
  final MuscleGroup group; // group.primaryView tells the map which side to flip to
  final int intensity;
  final double deficit; // targetMin - effective sets (>= 0)
}

class ExposureResult {
  ExposureResult({
    required this.groupIntensities,
    required this.details,
    required this.tappableCount,
    required this.optimalCount,
    required this.unknownSubHeadIds,
  });

  /// Card A + BodyMap: groupId -> 0-10 (every tappable group has an entry).
  final Map<String, int> groupIntensities;

  /// Card B: groupId -> detail.
  final Map<String, GroupDetail> details;

  /// Card A headline, e.g. "10 / 13 Groups Optimal".
  final int tappableCount;
  final int optimalCount; // tappable groups with intensity >= 7

  /// Backend sub-head ids that match no group (typos / new exercises) - log these.
  final List<String> unknownSubHeadIds;

  /// Card C: tappable groups scoring 0-3, largest deficit first.
  List<PriorityFocus> priorityFocus({int max = 4}) {
    final list = <PriorityFocus>[
      for (final d in details.values)
        if (d.group.tappable && d.intensity <= 3)
          PriorityFocus(
            group: d.group,
            intensity: d.intensity,
            deficit: math.max(0.0, d.group.targetMin - d.totalSets),
          ),
    ]..sort((a, b) {
        final c = b.deficit.compareTo(a.deficit);
        return c != 0 ? c : a.group.label.compareTo(b.group.label);
      });
    return list.take(max).toList(growable: false);
  }
}

// ------------------------------------------------------------------ mapper

class MuscleExposureMapper {
  MuscleExposureMapper(this.groups);
  final List<MuscleGroup> groups;

  /// ratio = effective sets / group minimum target.
  /// 0 -> 0 | <0.5 -> 1-3 | 0.5-0.99 -> 4-6 | 1.0-1.24 -> 7-8 | >=1.25 -> 9-10
  static int intensityForRatio(double ratio) {
    if (ratio <= 0) return 0;
    if (ratio < 0.5) return 1 + math.min(2, (ratio / 0.5 * 3).floor());
    if (ratio < 1.0) return 4 + math.min(2, ((ratio - 0.5) / 0.5 * 3).floor());
    if (ratio < 1.25) return ratio < 1.125 ? 7 : 8;
    return ratio < 1.5 ? 9 : 10;
  }

  ExposureResult compute(ExposureInput input) {
    final known = <String>{};
    final intensities = <String, int>{};
    final details = <String, GroupDetail>{};

    for (final g in groups) {
      for (final s in g.subHeads) {
        known.add(s.id);
      }
      final rows = <SubHeadRow>[
        for (final s in g.subHeads)
          SubHeadRow(id: s.id, label: s.label, sets: input.subHeadSets[s.id]?.effective ?? 0),
      ];
      final total = rows.fold<double>(0, (a, r) => a + r.sets);
      final intensity =
          (g.tappable && g.targetMin > 0) ? intensityForRatio(total / g.targetMin) : 0;
      final tier = tierForIntensity(intensity);

      if (g.tappable) intensities[g.id] = intensity;
      details[g.id] = GroupDetail(
        group: g,
        rows: rows,
        totalSets: total,
        intensity: intensity,
        tier: tier,
        rating: input.userRatings[g.id],
        insight: _insight(g, rows, total, tier, input.windowDays),
      );
    }

    final tappable = groups.where((g) => g.tappable).toList();
    return ExposureResult(
      groupIntensities: intensities,
      details: details,
      tappableCount: tappable.length,
      optimalCount: tappable.where((g) => (intensities[g.id] ?? 0) >= 7).length,
      unknownSubHeadIds:
          input.subHeadSets.keys.where((k) => !known.contains(k)).toList()..sort(),
    );
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  static String _insight(
      MuscleGroup g, List<SubHeadRow> rows, double total, ExposureTier tier, int days) {
    if (!g.tappable) return '';
    if (total == 0) return 'No ${g.label.toLowerCase()} work logged in the last $days days.';
    if (rows.length >= 2) {
      final low = rows.reduce((a, b) => b.sets < a.sets ? b : a);
      final high = rows.reduce((a, b) => b.sets > a.sets ? b : a);
      if (low.sets < high.sets) {
        return '${low.label} is the lowest-volume part (${_fmt(low.sets)} sets) - add direct work.';
      }
    }
    switch (tier) {
      case ExposureTier.idle:
      case ExposureTier.underworked:
        return '${_fmt(total)} of ${_fmt(g.targetMin)} target sets in $days days.';
      case ExposureTier.maintenance:
        return 'Maintenance level: ${_fmt(total)} of ${_fmt(g.targetMin)} target sets.';
      case ExposureTier.optimal:
      case ExposureTier.peak:
        return 'On target: ${_fmt(total)} sets in $days days.';
    }
  }
}
