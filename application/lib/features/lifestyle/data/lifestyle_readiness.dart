import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/local_stamp.dart';
import 'lifestyle_models.dart';
import 'lifestyle_providers.dart';

/// Sleep goal used for "% of goal" and the automatic sleep-quality score. There is no stored sleep target yet.
const double kSleepGoalHours = 8;

/// Every subjective factor starts here until the person adjusts it, so a readiness percentage always exists.
const int kDefaultFactor = 4;

/// The five factors the person can adjust, in matrix order. All use ONE scale in the UI: 5 is best
/// (energised, fresh, not fatigued, motivated, calm).
const List<String> kFactorNames = [
  'Energy',
  'Soreness',
  'Fatigue',
  'Motivation',
  'Stress',
];

/// Which factors are stored inverted. The server (`calc_readiness`) reads soreness, fatigue and stress as "higher is
/// worse" (it uses 6 - value), while the matrix shows them as "5 is best". Saving and loading flip them with this.
const Set<int> kInvertedFactors = {1, 2, 4};

/// UI value (5 = best) -> value stored in `daily_checkins`.
int storedFactor(int index, int ui) => kInvertedFactors.contains(index) ? 6 - ui : ui;

/// Stored value -> UI value (5 = best). The same flip, so it is its own inverse.
int uiFactor(int index, int stored) => storedFactor(index, stored);

/// Last night's sleep: the overnight sleep that ENDED between yesterday 18:00 and now (not a session that started
/// today). When none ended in that window, the most recent completed overnight session from the last 3 days is used,
/// so the Sleep tile and the readiness input do not go blank during the day.
class LastNight {
  const LastNight(this.seconds, this.bed, this.wake);

  final int seconds;
  final DateTime? bed;
  final DateTime? wake;

  static const none = LastNight(0, null, null);
}

LastNight lastNightSleep(List<SleepLog> logs, DateTime now) {
  final windowStart = DateTime(now.year, now.month, now.day - 1, 18);
  DateTime? endOf(SleepLog s) => s.wakeAt?.toLocal();
  final overnight = [
    for (final s in logs)
      if (!s.isNap && !(endOf(s)?.isAfter(now) ?? false)) s,
  ];
  final inWindow = [
    for (final s in overnight)
      if (endOf(s) != null && !endOf(s)!.isBefore(windowStart)) s,
  ];
  // Manual entries with no wake time: use their wake date (today or yesterday).
  final todayKey = localStampOf(now).localDate;
  final yKey = localStampOf(DateTime(now.year, now.month, now.day - 1, 12)).localDate;
  final undated = [
    for (final s in overnight)
      if (s.wakeAt == null && (s.localDate == todayKey || s.localDate == yKey)) s,
  ];
  var pick = [...inWindow, ...undated];
  if (pick.isEmpty) {
    final cutoff = DateTime(now.year, now.month, now.day - 3);
    final recent = [
      for (final s in overnight)
        if (endOf(s) != null && !endOf(s)!.isBefore(cutoff)) s,
    ]..sort((a, b) => endOf(b)!.compareTo(endOf(a)!));
    if (recent.isEmpty) return LastNight.none;
    pick = [recent.first];
  }
  final secs = pick.fold<int>(0, (a, s) => a + s.durationSeconds);
  final bed = [for (final s in pick) if (s.sleepAt != null) s.sleepAt!.toLocal()];
  final wake = [for (final s in pick) if (endOf(s) != null) endOf(s)!];
  bed.sort();
  wake.sort();
  return LastNight(secs, bed.isEmpty ? null : bed.first, wake.isEmpty ? null : wake.last);
}

final lastNightProvider = Provider<LastNight>((ref) {
  final logs = ref.watch(recentSleepProvider).valueOrNull ?? const <SleepLog>[];
  return lastNightSleep(logs, DateTime.now());
});

/// Automatic sleep quality out of 5 from the synced sleep: share of the goal, one decimal, never above 5.
/// 7h24m of 8h is 92.5% -> 4.6. No sleep recorded -> null.
double? sleepQualityFor(int sleepSeconds, {double goalHours = kSleepGoalHours}) {
  if (sleepSeconds <= 0) return null;
  final ratio = (sleepSeconds / 3600 / goalHours).clamp(0.0, 1.0);
  return (ratio * 5 * 10).round() / 10;
}

/// Readiness percentage: the mean of sleep quality and the five factors (all 5 = best), as a share of 5.
/// Without a sleep record only the five factors count.
int readinessPercent({double? sleepQuality, required List<int> factors}) {
  final values = <double>[if (sleepQuality != null) sleepQuality, ...factors.map((f) => f.toDouble())];
  if (values.isEmpty) return 0;
  final mean = values.reduce((a, b) => a + b) / values.length;
  return (mean / 5 * 100).round().clamp(0, 100);
}

String readinessLabel(int percent) {
  if (percent >= 80) return 'Prime';
  if (percent >= 60) return 'Steady';
  return 'Take it easy';
}

class ReadinessInfo {
  const ReadinessInfo({
    required this.percent,
    required this.label,
    required this.adjusted,
    required this.sleepQuality,
    required this.factors,
  });

  final int percent;
  final String label;

  /// True when today's check-in has been saved (the numbers are the person's own), false for the preset defaults.
  final bool adjusted;
  final double? sleepQuality;

  /// The five adjustable factors in UI terms (5 = best), in [kFactorNames] order.
  final List<int> factors;
}

/// Today's readiness: the saved check-in when there is one, otherwise the 4/5 presets, plus the automatic sleep quality.
final readinessProvider = Provider<ReadinessInfo>((ref) {
  final today = localStampOf(DateTime.now()).localDate;
  final saved = ref.watch(checkinProvider(today)).valueOrNull;
  final sleepQ = sleepQualityFor(ref.watch(lastNightProvider).seconds);
  List<int> factors = List.filled(5, kDefaultFactor);
  if (saved != null) {
    final stored = [saved.energy, saved.soreness, saved.fatigue, saved.motivation, saved.stress];
    factors = [for (var i = 0; i < 5; i++) stored[i] == null ? kDefaultFactor : uiFactor(i, stored[i]!)];
  }
  final percent = readinessPercent(sleepQuality: sleepQ, factors: factors);
  return ReadinessInfo(
    percent: percent,
    label: readinessLabel(percent),
    adjusted: saved != null,
    sleepQuality: sleepQ,
    factors: factors,
  );
});

/// What a deep link wants Lifestyle to do once it is open. The Home screen (and others) set these; Lifestyle consumes
/// them and resets them to null.
enum LifestyleFocus { readinessCheckin, mealLogger }

/// Tab to open: 0 Overview, 1 Recovery, 2 Nutrition, 3 Supplements, 4 Activity.
final lifestyleTabRequestProvider = StateProvider<int?>((ref) => null);

final lifestyleFocusProvider = StateProvider<LifestyleFocus?>((ref) => null);

/// Supplements snoozed for an hour, by supplement id. Held in memory only: "snooze" has no backend outcome (the log
/// vocabulary is taken / missed / skipped), so nothing about it is synced and it is forgotten when the app restarts.
final snoozedSupplementsProvider = StateProvider<Map<String, DateTime>>((ref) => const {});

/// Timing tag ("Morning", "Evening"...) kept in the supplement's notes as `Timing: Morning`.
String? supplementTiming(String? notes) {
  if (notes == null) return null;
  for (final line in notes.split('\n')) {
    final t = line.trim();
    if (t.toLowerCase().startsWith('timing:')) {
      final v = t.substring(7).trim();
      return v.isEmpty ? null : v;
    }
  }
  return null;
}

/// Local dates for "Today, Yesterday, 2 days ago" (newest first).
List<String> lastThreeDates([DateTime? now]) {
  final n = now ?? DateTime.now();
  return [for (var i = 0; i < 3; i++) localStampOf(DateTime(n.year, n.month, n.day - i, 12)).localDate];
}

String dayWord(int back) => switch (back) {
  0 => 'Today',
  1 => 'Yesterday',
  _ => '$back days ago',
};
