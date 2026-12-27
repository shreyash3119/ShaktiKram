import '../common/normalized_inputs.dart';

/// Exact precedence hierarchy from authoritative `engineer_model3_rules.py`.
///
/// Note: `R3_INTERRUPTION_CONTEXT` emits independent annotations
/// (`BREAK_CONTEXT_ACTIVE`, `UNLOGGED_GAP_OBSERVED`) in `reason_codes` while
/// `primary_rule_id` selects `R1 -> R2 -> R4 -> R5 -> R6`.
const List<String> m3RulePrecedence = <String>[
  'R1_INJURY_GUARD',
  'R2_DATA_SUFFICIENCY',
  'R3_INTERRUPTION_CONTEXT',
  'R4_CONFIG_PREREQUISITE',
  'R5_WEAK_MUSCLE_PRIORITY',
  'R6_CONSISTENCY_AND_DESCRIPTIVE_FALLBACK',
];

const List<String> m3ProhibitedPhrases = <String>[
  'predicted growth',
  'hypertrophy score',
  'muscle loss forecast',
  'prescribed sets',
  'medical diagnosis',
  'recovery timeline',
];

/// Disabled/deferred/blocked M3 objectives per the frozen registry contract.
const Map<String, String> m3DisabledDeferredBlocked = <String, String>{
  'M03': 'disabled',
  'M04': 'deferred',
  'M12': 'deferred',
  'M16': 'blocked',
};

/// Categorical crosswalk for native 1-5 muscle ratings (no numeric score blend).
enum MuscleRatingCategory {
  weak('weak', 0),
  average('average', 1),
  strong('strong', 2);

  const MuscleRatingCategory(this.wire, this.rank);
  final String wire;
  final int rank;

  static MuscleRatingCategory? fromLevel(int? level) {
    if (level == null) return null;
    if (level == 1 || level == 2) return MuscleRatingCategory.weak;
    if (level == 3) return MuscleRatingCategory.average;
    if (level == 4 || level == 5) return MuscleRatingCategory.strong;
    return null;
  }

  static MuscleRatingCategory? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// Provisional engineering configuration matching `Model3AppConfig` and
/// `Model3RulesConfig` (`v1.0`).
class M3Config {
  const M3Config({
    this.parameterVersion = '1.0',
    this.minClassificationCoverage = 0.95,
    this.minMappingCoverage = 0.90,
    this.consistencyMinWeeks = 2,
    this.attentionMinWeeks = 4,
    this.volumeDeltaMinWeeks = 8,
    this.undertrainedMinConsecutiveWeeks = 2,
    this.ratingCurrentDays = 14,
    this.ratingAgingDays = 28,
    this.balancePairs = const <(String, String, String)>[
      ('upper_chest_vs_lats', 'chest', 'lats'),
      ('lower_quads_vs_hamstrings', 'quads', 'hamstrings'),
    ],
  });

  final String parameterVersion;
  final double minClassificationCoverage;
  final double minMappingCoverage;
  final int consistencyMinWeeks;
  final int attentionMinWeeks;
  final int volumeDeltaMinWeeks;
  final int undertrainedMinConsecutiveWeeks;
  final int ratingCurrentDays;
  final int ratingAgingDays;
  final List<(String, String, String)> balancePairs;
}

/// Converts a stored 4-week muscle target into the weekly target expected by
/// Model 3 (`weekly = target_4w / 4.0`).
double convert4wTargetToWeekly(double target4w) {
  if (!target4w.isFinite || target4w < 0) {
    throw ArgumentError.value(target4w, 'target4w', 'must be finite and >= 0');
  }
  return target4w / 4.0;
}

/// Resolves an exercise's muscle-role map per `model3_common.py`:
/// `primary -> direct`, `secondary -> indirect`, with `direct > indirect`
/// deduplication per `(exerciseId, regionId)`.
///
/// Preserves exposure-only regions (`noBodyMapShape == true`, e.g. adductors)
/// without dropping or fabricating a visual body-map shape.
class ResolvedExerciseMapping {
  const ResolvedExerciseMapping({
    required this.regionRoles,
    required this.noBodyMapShapeRegions,
  });

  /// `regionId -> 'direct' | 'indirect'`.
  final Map<String, String> regionRoles;
  final Set<String> noBodyMapShapeRegions;
}

Map<String, ResolvedExerciseMapping> indexExerciseMappings(
  Iterable<MuscleMapLink>? links,
) {
  if (links == null) return const <String, ResolvedExerciseMapping>{};
  final rolesByEx = <String, Map<String, String>>{};
  final noShapeByEx = <String, Set<String>>{};
  for (final link in links) {
    final roleWire = link.role == MuscleRole.primary ? 'direct' : 'indirect';
    final map = rolesByEx.putIfAbsent(link.exerciseId, () => <String, String>{});
    final prev = map[link.regionId];
    if (prev == null || (prev == 'indirect' && roleWire == 'direct')) {
      map[link.regionId] = roleWire;
    }
    if (link.noBodyMapShape) {
      noShapeByEx
          .putIfAbsent(link.exerciseId, () => <String>{})
          .add(link.regionId);
    }
  }
  return <String, ResolvedExerciseMapping>{
    for (final entry in rolesByEx.entries)
      entry.key: ResolvedExerciseMapping(
        regionRoles: Map<String, String>.unmodifiable(entry.value),
        noBodyMapShapeRegions: Set<String>.unmodifiable(
          noShapeByEx[entry.key] ?? const <String>{},
        ),
      ),
  };
}

/// Adductor exposure-only contract per `OD-06` and `D-F06`.
Map<String, Object?> adductorsExposureContract() => const <String, Object?>{
      'included_in_m01_m02': true,
      'included_in_coverage': true,
      'draw_on_body_map': false,
      'no_body_map_shape': true,
      'disclosure_id': 'DIS_M3_ADDUCTORS_NO_SHAPE',
    };
