import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'step_source.dart';

/// One sleep session as Health Connect reports it. Stages (light, deep, REM) are not kept: the database has nowhere to put them.
class HcSleepSession {
  const HcSleepSession({required this.externalId, required this.start, required this.end});

  final String externalId;
  final DateTime start;
  final DateTime end;
}

/// One workout as Health Connect reports it. Every number is null when the source did not provide it.
class HcWorkout {
  const HcWorkout({
    required this.externalId,
    required this.start,
    required this.end,
    required this.activity,
    this.distanceM,
    this.caloriesKcal,
    this.avgHeartRate,
    this.maxHeartRate,
  });

  final String externalId;
  final DateTime start;
  final DateTime end;

  /// Health Connect's activity name, for example `RUNNING` or `BIKING`.
  final String activity;
  final double? distanceM;
  final double? caloriesKcal;
  final int? avgHeartRate;
  final int? maxHeartRate;
}

/// Sleep and workouts from Health Connect. Kept as an interface so only one file imports the plugin and tests use a fake.
abstract class HealthRecordsSource {
  Future<StepSourceStatus> status();

  /// Shows the system permission screen. Returns true when sleep and workouts can now be read.
  Future<bool> requestAccess();

  Future<void> openInstallPage();

  Future<List<HcSleepSession>> sleepSessions(DateTime from, DateTime to);

  Future<List<HcWorkout>> workouts(DateTime from, DateTime to);
}

class UnavailableHealthRecordsSource implements HealthRecordsSource {
  const UnavailableHealthRecordsSource();

  @override
  Future<StepSourceStatus> status() async => StepSourceStatus.unsupported;

  @override
  Future<bool> requestAccess() async => false;

  @override
  Future<void> openInstallPage() async {}

  @override
  Future<List<HcSleepSession>> sleepSessions(DateTime from, DateTime to) async => const [];

  @override
  Future<List<HcWorkout>> workouts(DateTime from, DateTime to) async => const [];
}

/// Replaced in `main.dart` with the Health Connect source.
final healthRecordsSourceProvider = Provider<HealthRecordsSource>((ref) => const UnavailableHealthRecordsSource());
