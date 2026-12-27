import '../engine/common/local_date.dart';
import '../engine/common/normalized_inputs.dart';
import '../engine/common/numeric.dart';
import '../engine/common/set_ordering.dart';

/// Shared record-to-normalized-input adapters for Intelligence (IT-03) and
/// Skills reuse. Pure mapping only: no I/O, no clocks, no legacy analytics,
/// and never substitutes `created_at` for an observation timestamp.
abstract final class IntelligenceInputAdapter {
  static double? _double(Object? v) {
    if (v is num) return v.isFinite ? v.toDouble() : null;
    if (v is String) {
      final parsed = double.tryParse(v.trim());
      return parsed != null && parsed.isFinite ? parsed : null;
    }
    return null;
  }

  static int? _int(Object? v) {
    if (v is int) return v;
    if (v is num && v.isFinite && v == v.roundToDouble()) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static DateTime? _utcInstant(Object? v) {
    if (v is! String || v.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(v.trim());
    return parsed?.toUtc();
  }

  static LocalDate? _localDate(Object? v) {
    if (v is! String) return null;
    final trimmed = v.trim();
    if (trimmed.length >= 10) {
      final day = LocalDate.tryParse(trimmed.substring(0, 10));
      if (day != null) return day;
    }
    return null;
  }

  /// Resolves an exercise's effective load semantics for both Intelligence and
  /// Skills callers.
  ///
  /// Legacy rows without a valid `type_confirmed_at` timestamp MUST resolve to
  /// [ExerciseKind.unknown], even when `exercise_type` defaults to `weighted`.
  static ExerciseKind resolveEffectiveExerciseType({
    required String? declaredTypeWire,
    required Object? typeConfirmedAt,
  }) {
    final confirmed = _utcInstant(typeConfirmedAt) != null;
    final declared = ExerciseKind.tryParse(declaredTypeWire);
    if (confirmed && declared != null && declared != ExerciseKind.unknown) {
      return declared;
    }
    return ExerciseKind.unknown;
  }

  /// Maps a raw `exercises` record into an immutable [ExerciseInput].
  static ExerciseInput adaptExercise(
    Map<String, dynamic> row, {
    Map<String, String>? equipmentTypesById,
  }) {
    final id = row['id'] as String;
    final equipmentId = row['equipment_id'] as String?;
    final equipmentType = equipmentId == null
        ? (row['equipment_type'] as String?)
        : (equipmentTypesById?[equipmentId] ?? (row['equipment_type'] as String?));
    final confirmed = _utcInstant(row['type_confirmed_at']) != null;
    final declared = ExerciseKind.tryParse(row['exercise_type'] as String?);
    return ExerciseInput(
      exerciseId: id,
      typeConfirmed: confirmed,
      declaredType: declared,
      equipmentType: equipmentType,
    );
  }

  /// Maps raw `sets` rows using canonical sequential `set_order` per
  /// `(session_id, session_exercise_id)` and preserving distinct same-day
  /// sessions. Never substitutes `created_at` for `recorded_at_utc`.
  static List<SetInput> adaptSets(
    Iterable<Map<String, dynamic>> setRows, {
    required Map<String, Map<String, dynamic>> sessionsById,
    required Map<String, Map<String, dynamic>> sessionExercisesById,
  }) {
    final candidates = <({
      Map<String, dynamic> row,
      String setId,
      String sessionId,
      String sessionExerciseId,
      String exerciseId,
      LocalDate sessionDate,
      bool isWarmup,
      DateTime? recordedAtUtc,
    })>[];

    for (final row in setRows) {
      if (row['deleted_at'] != null) continue;
      final setId = row['id'] as String?;
      final seId = row['session_exercise_id'] as String?;
      if (setId == null || seId == null) continue;
      final se = sessionExercisesById[seId];
      if (se == null || se['deleted_at'] != null) continue;
      final sessionId = (row['session_id'] ?? se['session_id']) as String?;
      final exerciseId = (row['exercise_id'] ?? se['exercise_id']) as String?;
      if (sessionId == null || exerciseId == null) continue;
      final session = sessionsById[sessionId];
      if (session == null || session['deleted_at'] != null) continue;
      final sessionDate = _localDate(session['local_date'] ?? row['session_date']);
      if (sessionDate == null) continue;
      final setType = row['set_type'] as String?;
      final isWarmup = row['is_warmup'] == true || setType == 'warmup';
      final recordedAt = _utcInstant(row['recorded_at'] ?? row['occurred_at']);

      candidates.add((
        row: row,
        setId: setId,
        sessionId: sessionId,
        sessionExerciseId: seId,
        exerciseId: exerciseId,
        sessionDate: sessionDate,
        isWarmup: isWarmup,
        recordedAtUtc: recordedAt,
      ));
    }

    final orders = sequentialSetOrders(
      candidates.map(
        (c) => SetOrderRow(
          setId: c.setId,
          sessionId: c.sessionId,
          sessionExerciseId: c.sessionExerciseId,
          isWarmup: c.isWarmup,
          setNumber: _int(c.row['set_number'] ?? c.row['set_order']),
          recordedAtUtc: c.recordedAtUtc,
        ),
      ),
    );

    final out = <SetInput>[
      for (final c in candidates)
        SetInput(
          setId: c.setId,
          sessionId: c.sessionId,
          sessionExerciseId: c.sessionExerciseId,
          exerciseId: c.exerciseId,
          sessionDate: c.sessionDate,
          setOrder: orders[c.setId]!,
          isWarmup: c.isWarmup,
          weightKg: _double(c.row['weight_kg']),
          reps: _int(c.row['reps']),
          durationSeconds: _int(c.row['duration_s']),
          recordedAtUtc: c.recordedAtUtc,
        ),
    ];

    return stableSorted<SetInput>(out, (a, b) {
      final byDate = a.sessionDate.compareTo(b.sessionDate);
      if (byDate != 0) return byDate;
      final bySession = a.sessionId.compareTo(b.sessionId);
      if (bySession != 0) return bySession;
      final bySe = a.sessionExerciseId.compareTo(b.sessionExerciseId);
      return bySe != 0 ? bySe : a.setOrder.compareTo(b.setOrder);
    });
  }

  /// Maps a raw `body_measurements` record. Preserves missing values as null,
  /// unit provenance verbatim, and never substitutes `created_at`.
  static BodyMeasurementInput? adaptBodyMeasurement(Map<String, dynamic> row) {
    if (row['deleted_at'] != null) return null;
    final id = row['id'] as String?;
    final type = row['measurement_type'] as String?;
    final date = _localDate(row['local_date']);
    if (id == null || type == null || date == null) return null;
    final rawUnit = row['unit_provenance'] as String?;
    final unitProvenance = rawUnit ??
        ((type == 'weight' || type == 'waist' || type == 'muscle_mass')
            ? 'metric_kg_cm'
            : null);
    return BodyMeasurementInput(
      measurementId: id,
      type: type,
      localDate: date,
      value: _double(row['value']),
      unitProvenance: unitProvenance,
      observedAtUtc: _utcInstant(row['occurred_at']),
      source: row['source'] as String?,
      method: row['method'] as String?,
    );
  }

  /// Shared dated bodyweight series helper (reusable by Skills callers).
  /// Excludes deleted and non-positive entries; preserves causal ordering.
  static List<BodyMeasurementInput> buildDatedBodyweightSeries(
    Iterable<Map<String, dynamic>> measurementRows,
  ) {
    final weights = <BodyMeasurementInput>[];
    for (final row in measurementRows) {
      final m = adaptBodyMeasurement(row);
      if (m != null && m.type == 'weight' && m.value != null && m.value! > 0) {
        weights.add(m);
      }
    }
    return stableSorted<BodyMeasurementInput>(weights, (a, b) {
      final byDate = a.localDate.compareTo(b.localDate);
      if (byDate != 0) return byDate;
      final ta = a.observedAtUtc?.toUtc();
      final tb = b.observedAtUtc?.toUtc();
      if (ta == null && tb == null) {
        return a.measurementId.compareTo(b.measurementId);
      }
      if (ta == null) return -1;
      if (tb == null) return 1;
      final byTime = ta.compareTo(tb);
      return byTime != 0 ? byTime : a.measurementId.compareTo(b.measurementId);
    });
  }

  /// Maps a raw `profile_versions` row. Reads `preferences.sex` strictly as
  /// `M` or `F`; absent or unrecognized values remain null.
  static ProfileInput? adaptProfileVersion(Map<String, dynamic> row) {
    if (row['deleted_at'] != null) return null;
    final id = (row['id'] ?? row['version_id']) as String?;
    final from = _utcInstant(row['effective_from']);
    if (id == null || from == null) return null;
    final prefs = row['preferences'];
    final sexWire = prefs is Map ? prefs['sex'] as String? : null;
    return ProfileInput(
      versionId: id,
      effectiveFromUtc: from,
      effectiveToUtc: _utcInstant(row['effective_to']),
      heightCm: _double(row['height_cm']),
      dateOfBirth: _localDate(row['date_of_birth']),
      sex: SexCode.tryParse(sexWire),
      bodyWeightKg: _double(row['body_weight_kg']),
    );
  }

  /// Maps a raw `daily_checkins` row. Preserves paired `(occurred_at, tz_offset_minutes)`
  /// for new rows and paired nulls for historical day-resolution rows.
  /// Never reads `created_at`.
  static CheckinInput? adaptCheckin(Map<String, dynamic> row) {
    if (row['deleted_at'] != null) return null;
    final date = _localDate(row['local_date']);
    if (date == null) return null;
    final occurredAt = _utcInstant(row['occurred_at']);
    final tzOffset = _int(row['tz_offset_minutes']);
    final validPair = occurredAt != null &&
        tzOffset != null &&
        tzOffset >= -840 &&
        tzOffset <= 840;
    return CheckinInput(
      localDate: date,
      occurredAtUtc: validPair ? occurredAt : null,
      tzOffsetMinutes: validPair ? tzOffset : null,
      energy: _int(row['energy']),
      sleepQuality: _int(row['sleep_quality']),
      soreness: _int(row['soreness']),
      fatigue: _int(row['fatigue']),
      motivation: _int(row['motivation']),
      stress: _int(row['stress']),
      painFlag: row['pain_flag'] is bool ? row['pain_flag'] as bool : null,
    );
  }

  /// Maps muscle-context tables into [MuscleContextInput], keeping `null`
  /// (unknown/not supplied) distinct from an empty list (known empty).
  /// Converts 4-week muscle targets to weekly values (`value / 4.0`).
  static MuscleContextInput adaptMuscleContext({
    Iterable<Map<String, dynamic>>? exerciseMuscleRows,
    Iterable<Map<String, dynamic>>? ratingRows,
    Map<String, Map<String, dynamic>>? muscleTargets4w,
    Iterable<Map<String, dynamic>>? injuryRows,
    Iterable<Map<String, dynamic>>? plannedBreakRows,
    Iterable<LocalDate>? confirmedRestDates,
  }) {
    List<MuscleMapLink>? links;
    if (exerciseMuscleRows != null) {
      links = <MuscleMapLink>[];
      for (final row in exerciseMuscleRows) {
        if (row['deleted_at'] != null) continue;
        final exId = row['exercise_id'] as String?;
        final regionId = (row['region_id'] ?? row['muscle_id']) as String?;
        final role = MuscleRole.tryParse(row['role'] as String?);
        if (exId == null || regionId == null || role == null) continue;
        final isAdductor = regionId.toLowerCase().contains('adductor');
        links.add(
          MuscleMapLink(
            exerciseId: exId,
            regionId: regionId,
            role: role,
            noBodyMapShape: row['no_body_map_shape'] == true || isAdductor,
          ),
        );
      }
    }

    List<MuscleRatingInput>? ratings;
    if (ratingRows != null) {
      ratings = <MuscleRatingInput>[];
      for (final row in ratingRows) {
        if (row['deleted_at'] != null) continue;
        final regionId = (row['region_id'] ?? row['muscle_id']) as String?;
        if (regionId == null) continue;
        ratings.add(
          MuscleRatingInput(
            regionId: regionId,
            level: _int(row['level']),
            ratedAtUtc: _utcInstant(row['rated_at'] ?? row['occurred_at']),
          ),
        );
      }
    }

    List<MuscleTargetInput>? targets;
    if (muscleTargets4w != null) {
      targets = <MuscleTargetInput>[];
      for (final entry in muscleTargets4w.entries) {
        final raw = entry.value;
        final target4w = _double(raw['min'] ?? raw['target_4w']);
        targets.add(
          MuscleTargetInput(
            regionId: entry.key,
            targetDirectSetsPerWeek: target4w == null ? null : target4w / 4.0,
            mode: raw['mode'] as String?,
          ),
        );
      }
    }

    List<InterruptionEvent>? events;
    if (injuryRows != null || plannedBreakRows != null) {
      events = <InterruptionEvent>[];
      for (final row in injuryRows ?? const <Map<String, dynamic>>[]) {
        if (row['deleted_at'] != null) continue;
        final id = row['id'] as String?;
        final start = _localDate(row['start_date']);
        if (id == null || start == null) continue;
        events.add(
          InterruptionEvent(
            eventId: id,
            eventType: 'injury',
            affectedRegionId: (row['body_region_id'] as String?) ?? '',
            startDate: start,
            endDate: _localDate(row['resolved_on'] ?? row['end_date']),
          ),
        );
      }
      for (final row in plannedBreakRows ?? const <Map<String, dynamic>>[]) {
        if (row['deleted_at'] != null) continue;
        final id = row['id'] as String?;
        final start = _localDate(row['start_date']);
        if (id == null || start == null) continue;
        // Global breaks use empty string '', never 'all'.
        final rawRegion = row['affected_app_region_id'] as String?;
        final regionId =
            (rawRegion == null || rawRegion == 'all') ? '' : rawRegion;
        events.add(
          InterruptionEvent(
            eventId: id,
            eventType: (row['event_type'] as String?) ?? 'planned_break',
            affectedRegionId: regionId,
            startDate: start,
            endDate: _localDate(row['end_date']),
          ),
        );
      }
    }

    return MuscleContextInput(
      links: links,
      ratings: ratings,
      targets: targets,
      events: events,
      confirmedRestDates: confirmedRestDates?.toList(),
    );
  }
}
