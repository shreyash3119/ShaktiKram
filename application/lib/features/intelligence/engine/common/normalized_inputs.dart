import 'canonical_json.dart';
import 'causal_window.dart';
import 'local_date.dart';
import 'numeric.dart';

/// Normalized, immutable inputs for the engines. Plain Dart: no application entities.
/// Rules for every type: missing is null (never 0 or a default); numbers must be finite; source identity is kept.

/// Exercise load semantics. Wire values match the application's `exercise_type` plus [unknown].
enum ExerciseKind {
  weighted('weighted'),
  bodyweight('bodyweight'),
  weightedBodyweight('weighted_bodyweight'),
  assisted('assisted'),
  duration('duration'),
  unknown('unknown');

  const ExerciseKind(this.wire);
  final String wire;

  static ExerciseKind? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

enum SexCode {
  male('M'),
  female('F');

  const SexCode(this.wire);
  final String wire;

  /// `M` or `F` only; anything else (including null and empty) is absent, never defaulted.
  static SexCode? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// Role of a muscle in the application's native exercise mapping. Whether primary means "direct" exposure and
/// secondary "indirect" exposure is the open D-F06 audit question and is decided by the M3 engine, not here.
enum MuscleRole {
  primary('primary'),
  secondary('secondary');

  const MuscleRole(this.wire);
  final String wire;

  static MuscleRole? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// One set. [setOrder] is the canonical sequential order inside (sessionId, sessionExerciseId), see `sequentialSetOrders`.
class SetInput implements JsonEncodable, Observed {
  SetInput({
    required this.setId,
    required this.sessionId,
    required this.sessionExerciseId,
    required this.exerciseId,
    required this.sessionDate,
    required this.setOrder,
    required this.isWarmup,
    double? weightKg,
    this.reps,
    this.durationSeconds,
    this.recordedAtUtc,
  }) : weightKg = requireFiniteOrNull(weightKg, 'weightKg') {
    if (setOrder < 1) throw ArgumentError.value(setOrder, 'setOrder', 'must be 1 or more');
  }

  final String setId;
  final String sessionId;
  final String sessionExerciseId;
  final String exerciseId;
  final LocalDate sessionDate;
  final int setOrder;
  final bool isWarmup;

  /// Null = not recorded (not zero). Zero kilograms is a real recorded value.
  final double? weightKg;
  final int? reps;
  final int? durationSeconds;
  final DateTime? recordedAtUtc;

  @override
  ObservationStamp get observation => ObservationStamp(localDate: sessionDate, occurredAtUtc: recordedAtUtc);

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'set_id': setId,
        'session_id': sessionId,
        'session_exercise_id': sessionExerciseId,
        'exercise_id': exerciseId,
        'session_date': sessionDate.toString(),
        'set_order': setOrder,
        'is_warmup': isWarmup,
        'weight_kg': weightKg,
        'reps': reps,
        'duration_s': durationSeconds,
        'recorded_at_utc': recordedAtUtc?.toUtc().toIso8601String(),
      };
}

/// An exercise and its load semantics. [typeConfirmed] has no default on purpose: the legacy application default
/// (`weighted`) is not a confirmation. Use [effectiveType], which never reports an unconfirmed type as known.
class ExerciseInput implements JsonEncodable {
  const ExerciseInput({
    required this.exerciseId,
    required this.typeConfirmed,
    this.declaredType,
    this.equipmentType,
  });

  final String exerciseId;

  /// The stored `exercise_type`, if any (may be the legacy default).
  final ExerciseKind? declaredType;

  /// True only when the owner explicitly confirmed [declaredType].
  final bool typeConfirmed;
  final String? equipmentType;

  /// [declaredType] when confirmed, otherwise [ExerciseKind.unknown].
  ExerciseKind get effectiveType {
    final declared = declaredType;
    if (typeConfirmed && declared != null) return declared;
    return ExerciseKind.unknown;
  }

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'exercise_id': exerciseId,
        'exercise_type': declaredType?.wire,
        'type_confirmed': typeConfirmed,
        'equipment_type': equipmentType,
      };
}

/// A body measurement (`body_measurements` row). [type] is the stored `measurement_type` string
/// (`weight`, `waist`, ...); [value] keeps the stored unit meaning (see [unitProvenance]).
class BodyMeasurementInput implements JsonEncodable, Observed {
  BodyMeasurementInput({
    required this.measurementId,
    required this.type,
    required this.localDate,
    double? value,
    this.unitProvenance,
    this.observedAtUtc,
    this.source,
    this.method,
  }) : value = requireFiniteOrNull(value, 'value');

  final String measurementId;
  final String type;
  final double? value;

  /// For example `metric_kg_cm`; null when unknown.
  final String? unitProvenance;
  final LocalDate localDate;
  final DateTime? observedAtUtc;
  final String? source;
  final String? method;

  @override
  ObservationStamp get observation => ObservationStamp(localDate: localDate, occurredAtUtc: observedAtUtc);

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'measurement_id': measurementId,
        'measurement_type': type,
        'value': value,
        'unit_provenance': unitProvenance,
        'local_date': localDate.toString(),
        'observed_at_utc': observedAtUtc?.toUtc().toIso8601String(),
        'source': source,
        'method': method,
      };
}

/// One profile version. Selection is causal, see `selectProfileVersion`.
class ProfileInput implements JsonEncodable {
  ProfileInput({
    required this.versionId,
    required DateTime effectiveFromUtc,
    DateTime? effectiveToUtc,
    double? heightCm,
    this.dateOfBirth,
    this.sex,
    double? bodyWeightKg,
  })  : effectiveFromUtc = effectiveFromUtc.toUtc(),
        effectiveToUtc = effectiveToUtc?.toUtc(),
        heightCm = requireFiniteOrNull(heightCm, 'heightCm'),
        bodyWeightKg = requireFiniteOrNull(bodyWeightKg, 'bodyWeightKg') {
    final to = this.effectiveToUtc;
    if (to != null && to.isBefore(this.effectiveFromUtc)) {
      throw ArgumentError('effectiveTo is before effectiveFrom for profile version $versionId');
    }
  }

  final String versionId;
  final DateTime effectiveFromUtc;

  /// Null = still current. The interval is half-open: from <= t < to.
  final DateTime? effectiveToUtc;
  final double? heightCm;
  final LocalDate? dateOfBirth;

  /// Completed years on the observation's local date using this version's DOB.
  int? ageOn(LocalDate observationDate) {
    final dob = dateOfBirth;
    return dob == null ? null : ageInYears(dob, observationDate);
  }

  /// `M`, `F` or null (absent). Never defaulted or imputed.
  final SexCode? sex;
  final double? bodyWeightKg;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'version_id': versionId,
        'effective_from_utc': effectiveFromUtc.toIso8601String(),
        'effective_to_utc': effectiveToUtc?.toIso8601String(),
        'height_cm': heightCm,
        'date_of_birth': dateOfBirth?.toString(),
        'sex': sex?.wire,
        'body_weight_kg': bodyWeightKg,
      };
}

/// A daily check-in. All six fields are descriptive-only native 1-5 values (polarity differs per field and is not
/// applied here). Deliberately no `created_at`: first-sync time must never be mistaken for observation time.
/// [occurredAtUtc] and [tzOffsetMinutes] are both set (new rows) or both null (historical, day resolution).
class CheckinInput implements JsonEncodable, Observed {
  CheckinInput({
    required this.localDate,
    this.occurredAtUtc,
    this.tzOffsetMinutes,
    this.energy,
    this.sleepQuality,
    this.soreness,
    this.fatigue,
    this.motivation,
    this.stress,
    this.painFlag,
  }) {
    if ((occurredAtUtc == null) != (tzOffsetMinutes == null)) {
      throw ArgumentError('occurredAtUtc and tzOffsetMinutes must both be set or both be null');
    }
  }

  final LocalDate localDate;
  final DateTime? occurredAtUtc;
  final int? tzOffsetMinutes;
  final int? energy;
  final int? sleepQuality;
  final int? soreness;
  final int? fatigue;
  final int? motivation;
  final int? stress;
  final bool? painFlag;

  @override
  ObservationStamp get observation => occurredAtUtc == null
      ? ObservationStamp.historicalCheckin(localDate)
      : ObservationStamp(localDate: localDate, occurredAtUtc: occurredAtUtc);

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'local_date': localDate.toString(),
        'occurred_at': occurredAtUtc?.toUtc().toIso8601String(),
        'tz_offset_minutes': tzOffsetMinutes,
        'energy': energy,
        'sleep_quality': sleepQuality,
        'soreness': soreness,
        'fatigue': fatigue,
        'motivation': motivation,
        'stress': stress,
        'pain_flag': painFlag,
      };
}

/// One exercise-to-muscle link from the application's native mapping.
class MuscleMapLink implements JsonEncodable {
  const MuscleMapLink({
    required this.exerciseId,
    required this.regionId,
    required this.role,
    required this.noBodyMapShape,
  });

  final String exerciseId;
  final String regionId;
  final MuscleRole role;

  /// True for regions that count in exposure but are not drawn (adductors): never "unmapped".
  final bool noBodyMapShape;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'exercise_id': exerciseId,
        'region_id': regionId,
        'role': role.wire,
        'no_body_map_shape': noBodyMapShape,
      };
}

class MuscleRatingInput implements JsonEncodable {
  const MuscleRatingInput({required this.regionId, this.level, this.ratedAtUtc});

  final String regionId;

  /// Native 1-5 rating; null = not rated.
  final int? level;
  final DateTime? ratedAtUtc;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'region_id': regionId,
        'level': level,
        'rated_at_utc': ratedAtUtc?.toUtc().toIso8601String(),
      };
}

class MuscleTargetInput implements JsonEncodable {
  MuscleTargetInput({required this.regionId, double? targetDirectSetsPerWeek, this.mode})
      : targetDirectSetsPerWeek = requireFiniteOrNull(targetDirectSetsPerWeek, 'targetDirectSetsPerWeek');

  final String regionId;

  /// Already converted to a weekly figure by the adapter (stored four-week value / 4); null = no target.
  final double? targetDirectSetsPerWeek;
  final String? mode;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'region_id': regionId,
        'target_direct_sets_per_week': targetDirectSetsPerWeek,
        'mode': mode,
      };
}

/// An injury or break. [affectedRegionId] is the empty string for a global break (never `all`).
class InterruptionEvent implements JsonEncodable {
  const InterruptionEvent({
    required this.eventId,
    required this.eventType,
    required this.affectedRegionId,
    required this.startDate,
    this.endDate,
  });

  final String eventId;
  final String eventType;
  final String affectedRegionId;
  final LocalDate startDate;
  final LocalDate? endDate;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'event_id': eventId,
        'event_type': eventType,
        'affected_app_region_id': affectedRegionId,
        'start_date': startDate.toString(),
        'end_date': endDate?.toString(),
      };
}

/// Context for the muscle model. Every list is nullable on purpose: **null means unknown / not supplied**, an empty
/// list means "known to be none". Missing records never imply rest or no injury.
class MuscleContextInput implements JsonEncodable {
  const MuscleContextInput({
    this.links,
    this.ratings,
    this.targets,
    this.events,
    this.confirmedRestDates,
  });

  final List<MuscleMapLink>? links;
  final List<MuscleRatingInput>? ratings;
  final List<MuscleTargetInput>? targets;
  final List<InterruptionEvent>? events;

  /// Days the person confirmed as rest days. A day with no records is not a rest day.
  final List<LocalDate>? confirmedRestDates;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'links': links,
        'ratings': ratings,
        'targets': targets,
        'events': events,
        'confirmed_rest_dates': confirmedRestDates,
      };
}

/// The profile version in force at [instantUtc]: from <= instant < to (open end = current). If several qualify
/// (overlap), the latest start wins, then the greater versionId, so the choice is deterministic. Null when none.
/// Effective dates always come from the supplied rows; nothing is hard-coded and nothing is modified.
ProfileInput? selectProfileVersion(Iterable<ProfileInput> versions, DateTime instantUtc) {
  final instant = instantUtc.toUtc();
  ProfileInput? best;
  for (final v in versions) {
    if (v.effectiveFromUtc.isAfter(instant)) continue;
    final to = v.effectiveToUtc;
    if (to != null && !instant.isBefore(to)) continue;
    if (best == null) {
      best = v;
      continue;
    }
    final byStart = v.effectiveFromUtc.compareTo(best.effectiveFromUtc);
    if (byStart > 0 || (byStart == 0 && v.versionId.compareTo(best.versionId) > 0)) best = v;
  }
  return best;
}

/// The profile version in force at the START of local day [day] (00:00 local, using [tzOffsetMinutes] east of UTC),
/// for day-resolution observations that have no instant. Conservative and causal: a version that began during or
/// after that day is not used, so no later information leaks backwards. Null when none applies.
ProfileInput? selectProfileVersionForDay(
  Iterable<ProfileInput> versions,
  LocalDate day, {
  required int tzOffsetMinutes,
}) {
  final startLocalAsUtc = DateTime.utc(day.year, day.month, day.day).subtract(Duration(minutes: tzOffsetMinutes));
  return selectProfileVersion(versions, startLocalAsUtc);
}
