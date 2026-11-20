import 'health_import_marks.dart';
import 'health_records_source.dart';
import 'lifestyle_repository.dart';
import 'lifestyle_service.dart';

class HealthImportResult {
  const HealthImportResult({this.sleepAdded = 0, this.sleepSkipped = 0, this.cardioAdded = 0, this.cardioSkipped = 0});

  final int sleepAdded;
  final int sleepSkipped;
  final int cardioAdded;
  final int cardioSkipped;
}

/// Maps a Health Connect activity name to the app's cardio list. Anything else is saved as a named custom activity.
({String activity, String? custom}) cardioActivityFor(String hcName) {
  final n = hcName.toUpperCase();
  if (n.contains('WALK') || n.contains('HIKING')) return (activity: 'walking', custom: null);
  if (n.contains('RUN') || n.contains('JOG')) return (activity: 'running', custom: null);
  if (n.contains('BIK') || n.contains('CYCL')) return (activity: 'cycling', custom: null);
  final pretty = hcName.toLowerCase().split('_').where((w) => w.isNotEmpty).map((w) => '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
  return (activity: 'custom', custom: pretty.isEmpty ? 'Workout' : pretty);
}

/// Copies recent sleep and workouts from Health Connect into the saved records, once each. A record you typed yourself
/// that covers the same time is kept and the Health Connect copy is skipped, so nothing is counted twice.
class HealthImportService {
  HealthImportService({required this.source, required this.lifestyle, required this.repository, required this.marks, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final HealthRecordsSource source;
  final LifestyleService lifestyle;
  final LifestyleRepository repository;
  final ImportMarks marks;
  final DateTime Function() _clock;

  static const sleepKind = 'sleep';
  static const cardioKind = 'cardio';

  Future<HealthImportResult> importRecent({int days = 14}) async {
    final now = _clock();
    final from = now.subtract(Duration(days: days));
    var sleepAdded = 0, sleepSkipped = 0, cardioAdded = 0, cardioSkipped = 0;

    final sleepMarks = marks.read(sleepKind);
    final sleeps = await source.sleepSessions(from, now);
    final existingSleep = await repository.recentSleep(limit: 200);
    for (final s in sleeps) {
      if (sleepMarks.containsKey(s.externalId)) continue;
      final secs = s.end.difference(s.start).inSeconds;
      if (secs < 20 * 60 || secs > 86400) continue;
      final overlaps = existingSleep.any((e) => e.sleepAt != null && e.wakeAt != null && s.start.isBefore(e.wakeAt!) && s.end.isAfter(e.sleepAt!));
      if (overlaps) {
        await marks.add(sleepKind, s.externalId, '-');
        sleepSkipped++;
        continue;
      }
      final id = await lifestyle.logSleep(sleepAt: s.start, wakeAt: s.end, isNap: secs < 3 * 3600);
      await marks.add(sleepKind, s.externalId, id);
      sleepAdded++;
    }
    await marks.setLastSync(sleepKind, now);

    final cardioMarks = marks.read(cardioKind);
    final workouts = await source.workouts(from, now);
    final existingCardio = await repository.recentCardio(limit: 200);
    for (final w in workouts) {
      if (cardioMarks.containsKey(w.externalId)) continue;
      final secs = w.end.difference(w.start).inSeconds;
      if (secs <= 0) continue;
      final duplicate = existingCardio.any((e) {
        final at = e.occurredAt;
        if (at == null) return false;
        final close = at.difference(w.start).abs() < const Duration(minutes: 10);
        final similar = (e.durationSeconds - secs).abs() <= secs * 0.2;
        return close && similar;
      });
      if (duplicate) {
        await marks.add(cardioKind, w.externalId, '-');
        cardioSkipped++;
        continue;
      }
      final a = cardioActivityFor(w.activity);
      final id = await lifestyle.logCardio(
        activity: a.activity,
        customActivity: a.custom,
        durationSeconds: secs,
        distanceM: w.distanceM,
        caloriesKcal: w.caloriesKcal,
        avgHeartRate: w.avgHeartRate,
        maxHeartRate: w.maxHeartRate,
        at: w.start,
        source: 'device_import',
      );
      await marks.add(cardioKind, w.externalId, id);
      cardioAdded++;
    }
    await marks.setLastSync(cardioKind, now);
    return HealthImportResult(sleepAdded: sleepAdded, sleepSkipped: sleepSkipped, cardioAdded: cardioAdded, cardioSkipped: cardioSkipped);
  }
}
