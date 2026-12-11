import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../presentation/training_format.dart';
import 'training_models.dart';
import 'training_providers.dart';

/// Planned workouts from the last 14 days that were never logged (the entry is still "planned": a logged one is
/// "completed", a skipped or moved one has its own status). Newest last.
final missedDaysProvider = FutureProvider<List<ScheduleEntry>>((ref) async {
  final today = todayDate();
  final entries = await ref.watch(
    scheduleRangeProvider((from: datePlus(today, -14), to: datePlus(today, -1))).future,
  );
  return [
    for (final e in entries)
      if (!e.isRestDay && e.status == 'planned' && e.localDate.compareTo(today) < 0) e,
  ];
});

const _dismissedKey = 'missed_days_dismissed';

/// Entry ids the user chose to keep as missed. Stored on the phone, so the prompt does not come back for them.
class MissedDismissals extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_dismissedKey) ?? const <String>[];
      state = {...state, ...saved};
    } catch (_) {
      // Preferences unavailable: the prompt may show again, which is harmless.
    }
  }

  Future<void> dismiss(String entryId) async {
    state = {...state, entryId};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_dismissedKey, state.toList());
    } catch (_) {}
  }
}

final missedDismissalsProvider =
    NotifierProvider<MissedDismissals, Set<String>>(MissedDismissals.new);
