import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import 'health_records_source.dart';
import 'step_source.dart';

/// Reads sleep and workouts (with heart rate) from Android Health Connect. Read only. With the step source, one of the
/// only two files that import the plugin.
class HealthConnectRecordsSource implements HealthRecordsSource {
  final Health _health = Health();
  bool _configured = false;

  static const _types = [HealthDataType.SLEEP_SESSION, HealthDataType.WORKOUT, HealthDataType.HEART_RATE];
  static const _access = [HealthDataAccess.READ, HealthDataAccess.READ, HealthDataAccess.READ];

  Future<void> _ensure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  @override
  Future<StepSourceStatus> status() async {
    if (defaultTargetPlatform != TargetPlatform.android) return StepSourceStatus.unsupported;
    await _ensure();
    final sdk = await _health.getHealthConnectSdkStatus();
    if (sdk != HealthConnectSdkStatus.sdkAvailable) return StepSourceStatus.notInstalled;
    final granted = await _health.hasPermissions(_types, permissions: _access);
    return granted == true ? StepSourceStatus.ready : StepSourceStatus.needsAccess;
  }

  @override
  Future<bool> requestAccess() async {
    await _ensure();
    return _health.requestAuthorization(_types, permissions: _access);
  }

  @override
  Future<void> openInstallPage() async {
    await _ensure();
    await _health.installHealthConnect();
  }

  @override
  Future<List<HcSleepSession>> sleepSessions(DateTime from, DateTime to) async {
    await _ensure();
    final points = await _health.getHealthDataFromTypes(startTime: from, endTime: to, types: const [HealthDataType.SLEEP_SESSION]);
    return [
      for (final p in points)
        HcSleepSession(externalId: p.uuid, start: p.dateFrom, end: p.dateTo),
    ];
  }

  @override
  Future<List<HcWorkout>> workouts(DateTime from, DateTime to) async {
    await _ensure();
    final points = await _health.getHealthDataFromTypes(startTime: from, endTime: to, types: const [HealthDataType.WORKOUT]);
    final out = <HcWorkout>[];
    for (final p in points) {
      final v = p.value;
      if (v is! WorkoutHealthValue) continue;
      int? avg;
      int? max;
      try {
        final hr = await _health.getHealthDataFromTypes(startTime: p.dateFrom, endTime: p.dateTo, types: const [HealthDataType.HEART_RATE]);
        final beats = <double>[
          for (final h in hr)
            if (h.value is NumericHealthValue) (h.value as NumericHealthValue).numericValue.toDouble(),
        ];
        if (beats.isNotEmpty) {
          avg = (beats.reduce((a, b) => a + b) / beats.length).round();
          max = beats.reduce((a, b) => a > b ? a : b).round();
        }
      } catch (_) {
        // Heart rate is optional; the workout is still imported without it.
      }
      out.add(HcWorkout(
        externalId: p.uuid,
        start: p.dateFrom,
        end: p.dateTo,
        activity: v.workoutActivityType.name,
        distanceM: v.totalDistance?.toDouble(),
        caloriesKcal: v.totalEnergyBurned?.toDouble(),
        avgHeartRate: avg,
        maxHeartRate: max,
      ));
    }
    return out;
  }
}
