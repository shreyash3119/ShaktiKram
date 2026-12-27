import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../../../core/db/local_store.dart';
import '../adapters/intelligence_input_adapter.dart';
import '../engine/common/analytic_result.dart';
import '../engine/common/causal_window.dart';
import '../engine/common/normalized_inputs.dart';
import '../engine/config/intelligence_config.dart';
import '../engine/m1_strength/m1_engine.dart';
import '../engine/m1_strength/m1_formulas.dart';
import '../engine/m2_recovery/m2_engine.dart';
import '../engine/m3_muscle/m3_engine.dart';
import '../engine/m4_body/m4_engine.dart';

const String kIntelligenceAssetsPrefix = 'assets/intelligence/';
const String kMethodRegistryAssetPath =
    '${kIntelligenceAssetsPrefix}method_registry_v1.2.json';
const String kRestrictionConfigAssetPath =
    '${kIntelligenceAssetsPrefix}restriction_config_v1.2.json';
const String kDisclosuresAssetPath =
    '${kIntelligenceAssetsPrefix}disclosures_v1.0.json';
const String kRfmArtifactAssetPath =
    '${kIntelligenceAssetsPrefix}rfm_recal_inference_params_v1.0.json';
const String kPinnedRfmArtifactSha256 =
    'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3';

/// Normalized offline snapshot read strictly from [LocalStore].
class IntelligenceSnapshot {
  const IntelligenceSnapshot({
    required this.exercisesById,
    required this.sets,
    required this.bodyMeasurements,
    required this.profileVersions,
    required this.checkins,
    required this.muscleContext,
    required this.pendingChanges,
    required this.lastFullSync,
    required this.syncIncomplete,
  });

  final Map<String, ExerciseInput> exercisesById;
  final List<SetInput> sets;
  final List<BodyMeasurementInput> bodyMeasurements;
  final List<ProfileInput> profileVersions;
  final List<CheckinInput> checkins;
  final MuscleContextInput muscleContext;
  final int pendingChanges;
  final DateTime? lastFullSync;
  final bool syncIncomplete;
}

/// Offline-first repository connecting [LocalStore] and bundled IT-02 assets
/// to the pure Dart M1 and M4 engines. Performs zero network calls.
class IntelligenceRepository {
  const IntelligenceRepository(this._store);

  final LocalStore _store;

  Future<IntelligenceConfig> loadConfig() async {
    final registryJson = await rootBundle.loadString(kMethodRegistryAssetPath);
    final restrictionsJson = await rootBundle.loadString(
      kRestrictionConfigAssetPath,
    );
    final disclosuresJson = await rootBundle.loadString(kDisclosuresAssetPath);
    final parsed = IntelligenceConfig.parse(
      registryJson: registryJson,
      restrictionsJson: restrictionsJson,
      disclosuresJson: disclosuresJson,
    );
    if (!parsed.ok) {
      throw StateError('Invalid Intelligence config: ${parsed.error}');
    }
    return parsed.value!;
  }

  Future<Uint8List?> loadRfmArtifactBytes() async {
    try {
      final data = await rootBundle.load(kRfmArtifactAssetPath);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {
      return null;
    }
  }

  Future<IntelligenceSnapshot> loadSnapshot() async {
    final equipmentRows = await _store.list('equipment');
    final equipmentTypes = <String, String>{
      for (final row in equipmentRows)
        if (row['id'] is String && row['name'] is String)
          row['id'] as String: (row['name'] as String).toLowerCase(),
    };

    final exerciseRows = await _store.list('exercises');
    final exercisesById = <String, ExerciseInput>{
      for (final row in exerciseRows)
        if (row['id'] is String)
          row['id'] as String: IntelligenceInputAdapter.adaptExercise(
            row,
            equipmentTypesById: equipmentTypes,
          ),
    };

    final sessionRows = await _store.list('workout_sessions');
    final sessionsById = <String, Map<String, dynamic>>{
      for (final row in sessionRows)
        if (row['id'] is String) row['id'] as String: row,
    };

    final seRows = await _store.list('session_exercises');
    final seById = <String, Map<String, dynamic>>{
      for (final row in seRows)
        if (row['id'] is String) row['id'] as String: row,
    };

    final setRows = await _store.list('sets');
    final sets = IntelligenceInputAdapter.adaptSets(
      setRows,
      sessionsById: sessionsById,
      sessionExercisesById: seById,
    );

    final measurementRows = await _store.list('body_measurements');
    final measurements = <BodyMeasurementInput>[
      for (final row in measurementRows)
        if (IntelligenceInputAdapter.adaptBodyMeasurement(row) case final m?) m,
    ];

    final profileRows = await _store.list('profile_versions');
    final profiles = <ProfileInput>[
      for (final row in profileRows)
        if (IntelligenceInputAdapter.adaptProfileVersion(row) case final p?) p,
    ];

    final checkinRows = await _store.list('daily_checkins');
    final checkins = <CheckinInput>[
      for (final row in checkinRows)
        if (IntelligenceInputAdapter.adaptCheckin(row) case final c?) c,
    ];

    final muscleRows = await _store.list('exercise_muscles');
    final injuryRows = await _store.list('injuries');
    final breakRows = await _store.list('planned_breaks');
    final targetsRows = await _store.list('personal_targets');
    Map<String, Map<String, dynamic>>? targets4w;
    if (targetsRows.isNotEmpty) {
      final rawTargets = targetsRows.first['muscle_targets'];
      if (rawTargets is Map) {
        targets4w = <String, Map<String, dynamic>>{
          for (final e in rawTargets.entries)
            if (e.value is Map)
              '${e.key}': Map<String, dynamic>.from(e.value as Map),
        };
      }
    }

    final muscleContext = IntelligenceInputAdapter.adaptMuscleContext(
      exerciseMuscleRows: muscleRows,
      muscleTargets4w: targets4w,
      injuryRows: injuryRows,
      plannedBreakRows: breakRows,
    );

    final counts = await _store.issueCounts();
    final pending = counts.pending + counts.held;
    final lastFullSync = await _store.lastFullSyncAt();
    final syncIncomplete = pending > 0 || counts.issues > 0 || lastFullSync == null;

    return IntelligenceSnapshot(
      exercisesById: exercisesById,
      sets: sets,
      bodyMeasurements: measurements,
      profileVersions: profiles,
      checkins: checkins,
      muscleContext: muscleContext,
      pendingChanges: pending,
      lastFullSync: lastFullSync,
      syncIncomplete: syncIncomplete,
    );
  }

  /// Evaluates M1 outputs for [exerciseId] with explicit [asOf] and [formula].
  Future<List<AnalyticResult>> evaluateM1ForExercise({
    required String exerciseId,
    required E1rmFormula formula,
    required AsOf asOf,
    DateTime? calculatedAtUtc,
  }) async {
    final config = await loadConfig();
    final snapshot = await loadSnapshot();
    final exercise = snapshot.exercisesById[exerciseId] ??
        ExerciseInput(exerciseId: exerciseId, typeConfirmed: false);
    final engine = M1StrengthEngine(registry: config.registry);
    return engine.evaluateExercise(
      exerciseId: exerciseId,
      exercise: exercise,
      sets: snapshot.sets,
      bodyMeasurements: snapshot.bodyMeasurements,
      formula: formula,
      asOf: asOf,
      calculatedAtUtc: (calculatedAtUtc ?? asOf.instantUtc).toUtc(),
      pendingChanges: snapshot.pendingChanges,
      lastFullSync: snapshot.lastFullSync,
      syncIncomplete: snapshot.syncIncomplete,
    );
  }

  /// Evaluates both M4 output families with explicit [asOf].
  Future<List<AnalyticResult>> evaluateM4({
    required AsOf asOf,
    DateTime? calculatedAtUtc,
  }) async {
    final config = await loadConfig();
    final snapshot = await loadSnapshot();
    final rfmBytes = await loadRfmArtifactBytes();
    final engine = M4BodyEngine(
      registry: config.registry,
      expectedRfmSha256: kPinnedRfmArtifactSha256,
    );
    return engine.evaluate(
      measurements: snapshot.bodyMeasurements,
      profileVersions: snapshot.profileVersions,
      asOf: asOf,
      calculatedAtUtc: (calculatedAtUtc ?? asOf.instantUtc).toUtc(),
      rfmArtifactBytes: rfmBytes,
      pendingChanges: snapshot.pendingChanges,
      lastFullSync: snapshot.lastFullSync,
      syncIncomplete: snapshot.syncIncomplete,
    );
  }

  /// Evaluates all 5 registered M3 output families offline (remains non-active
  /// while D-F06 stays conditional).
  Future<List<AnalyticResult>> evaluateM3({
    required AsOf asOf,
    DateTime? calculatedAtUtc,
  }) async {
    final config = await loadConfig();
    final snapshot = await loadSnapshot();
    final engine = M3MuscleEngine(registry: config.registry);
    return engine.evaluate(
      sets: snapshot.sets,
      context: snapshot.muscleContext,
      asOf: asOf,
      calculatedAtUtc: (calculatedAtUtc ?? asOf.instantUtc).toUtc(),
      pendingChanges: snapshot.pendingChanges,
      lastFullSync: snapshot.lastFullSync,
      syncIncomplete: snapshot.syncIncomplete,
    );
  }

  /// Evaluates both registered M2 outputs offline (baselines stay disabled).
  Future<List<AnalyticResult>> evaluateM2({
    required AsOf asOf,
    DateTime? calculatedAtUtc,
  }) async {
    final config = await loadConfig();
    final snapshot = await loadSnapshot();
    final engine = M2RecoveryEngine(registry: config.registry);
    return engine.evaluate(
      checkins: snapshot.checkins,
      asOf: asOf,
      calculatedAtUtc: (calculatedAtUtc ?? asOf.instantUtc).toUtc(),
      pendingChanges: snapshot.pendingChanges,
      lastFullSync: snapshot.lastFullSync,
      syncIncomplete: snapshot.syncIncomplete,
    );
  }
}
