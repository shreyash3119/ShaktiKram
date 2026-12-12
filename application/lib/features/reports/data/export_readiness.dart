import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/local_store.dart';
import 'report_period.dart';

/// The export sections, in screen order. The names are what the reporting service expects in `sections`.
enum ExportSection {
  workouts('workouts', 'Workouts & Volume', 'Sessions, sets, reps, duration'),
  strength(
    'strength',
    'Strength & PRs',
    'Exercise logs, estimated 1RM, personal records',
  ),
  body(
    'body',
    'Body & Measurements',
    'Weight, body composition, muscle exposure',
  ),
  lifestyle(
    'lifestyle',
    'Lifestyle & Recovery',
    'Sleep, hydration, nutrition, supplements',
  );

  const ExportSection(this.wire, this.title, this.subtitle);

  final String wire;
  final String title;
  final String subtitle;
}

/// What is on this phone for the chosen period, so an empty export is never started blind. These are counts of the
/// phone's own records; the file itself is made by the reporting service from what has synced.
class ExportCounts {
  const ExportCounts({
    this.sessions = 0,
    this.workingSets = 0,
    this.records = 0,
    this.measurements = 0,
    this.sleepNights = 0,
    this.stepDays = 0,
    this.meals = 0,
    this.supplementLogs = 0,
  });

  final int sessions;
  final int workingSets;
  final int records;
  final int measurements;
  final int sleepNights;
  final int stepDays;
  final int meals;
  final int supplementLogs;

  int get lifestyle => sleepNights + stepDays + meals + supplementLogs;

  int forSection(ExportSection s) => switch (s) {
    ExportSection.workouts => sessions,
    ExportSection.strength => workingSets + records,
    ExportSection.body => measurements,
    ExportSection.lifestyle => lifestyle,
  };

  /// "14 sessions logged" and so on, or null when the section has nothing.
  String? describe(ExportSection s) {
    if (forSection(s) == 0) return null;
    String n(int c, String one, String many) => '$c ${c == 1 ? one : many}';
    switch (s) {
      case ExportSection.workouts:
        return '${n(sessions, 'session', 'sessions')} logged';
      case ExportSection.strength:
        return [
          n(workingSets, 'working set', 'working sets'),
          n(records, 'PR', 'PRs'),
        ].join(' · ');
      case ExportSection.body:
        return n(measurements, 'measurement', 'measurements');
      case ExportSection.lifestyle:
        return [
          if (sleepNights > 0) n(sleepNights, 'sleep night', 'sleep nights'),
          if (stepDays > 0) n(stepDays, 'step day', 'step days'),
          if (meals > 0) n(meals, 'meal', 'meals'),
          if (supplementLogs > 0) n(supplementLogs, 'supplement log', 'supplement logs'),
        ].join(' · ');
    }
  }
}

/// Counts for [query] from the phone's own records (soft-deleted ones excluded by the store).
final exportCountsProvider = FutureProvider.autoDispose
    .family<ExportCounts, ReportQuery>((ref, query) async {
      final store = ref.read(localStoreProvider);
      final range = query.range;
      final from = range == null ? null : ymd(range.$1);
      final to = range == null ? null : ymd(range.$2);
      bool inRange(Map<String, dynamic> r, String field) {
        final d = r[field] as String?;
        if (d == null) return false;
        if (from == null || to == null) return true;
        return d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
      }

      Future<int> count(String entity, {String field = 'local_date', bool Function(Map<String, dynamic>)? where}) async {
        final rows = await store.list(entity);
        return rows.where((r) => inRange(r, field) && (where?.call(r) ?? true)).length;
      }

      return ExportCounts(
        sessions: await count('workout_sessions', where: (r) => r['status'] == 'completed'),
        workingSets: await count('sets', where: (r) => r['set_type'] == 'working'),
        records: await count('personal_records', field: 'achieved_on'),
        measurements: await count('body_measurements'),
        sleepNights: await count('sleep_logs', where: (r) => r['is_nap'] != true),
        stepDays: await count('daily_steps'),
        meals: await count('meal_plan_entries', where: (r) => r['status'] == 'eaten'),
        supplementLogs: await count('supplement_logs', where: (r) => r['outcome'] == 'taken'),
      );
    });
