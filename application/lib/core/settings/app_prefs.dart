import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../notifications/reminder_settings.dart' show ReminderStore, reminderStoreProvider;

/// Workout defaults and the rest-timer choices. Saved on the phone, so they survive leaving the screen and restarting
/// the app, and the workout screens read them.
class AppPrefs {
  const AppPrefs({
    this.restSeconds = 90,
    this.repMin = 8,
    this.repMax = 12,
    this.warmupDefault = false,
    this.restSound = true,
    this.restVibration = true,
  });

  /// Rest between sets when an exercise does not say.
  final int restSeconds;

  /// Rep range for a new exercise line.
  final int repMin;
  final int repMax;

  /// Start a workout with the warm-up switch on.
  final bool warmupDefault;
  final bool restSound;
  final bool restVibration;

  AppPrefs copyWith({
    int? restSeconds,
    int? repMin,
    int? repMax,
    bool? warmupDefault,
    bool? restSound,
    bool? restVibration,
  }) => AppPrefs(
    restSeconds: restSeconds ?? this.restSeconds,
    repMin: repMin ?? this.repMin,
    repMax: repMax ?? this.repMax,
    warmupDefault: warmupDefault ?? this.warmupDefault,
    restSound: restSound ?? this.restSound,
    restVibration: restVibration ?? this.restVibration,
  );

  String get repRangeText => repMin == repMax ? '$repMin' : '$repMin–$repMax';
}

class AppPrefsNotifier extends Notifier<AppPrefs> {
  static const kRest = 'pref_rest_s';
  static const kRepMin = 'pref_rep_min';
  static const kRepMax = 'pref_rep_max';
  static const kWarmup = 'pref_warmup';
  static const kSound = 'pref_rest_sound';
  static const kVibration = 'pref_rest_vibration';

  @override
  AppPrefs build() {
    final s = ref.read(reminderStoreProvider);
    const d = AppPrefs();
    return AppPrefs(
      restSeconds: s.getInt(kRest) ?? d.restSeconds,
      repMin: s.getInt(kRepMin) ?? d.repMin,
      repMax: s.getInt(kRepMax) ?? d.repMax,
      warmupDefault: s.getBool(kWarmup) ?? d.warmupDefault,
      restSound: s.getBool(kSound) ?? d.restSound,
      restVibration: s.getBool(kVibration) ?? d.restVibration,
    );
  }

  ReminderStore get _store => ref.read(reminderStoreProvider);

  void setRestSeconds(int v) {
    state = state.copyWith(restSeconds: v.clamp(10, 600));
    _store.setInt(kRest, state.restSeconds);
  }

  /// Saves a rep range; the smaller number always becomes the minimum.
  void setRepRange(int a, int b) {
    final lo = (a < b ? a : b).clamp(1, 100);
    final hi = (a < b ? b : a).clamp(1, 100);
    state = state.copyWith(repMin: lo, repMax: hi);
    _store.setInt(kRepMin, lo);
    _store.setInt(kRepMax, hi);
  }

  void setWarmupDefault(bool v) {
    state = state.copyWith(warmupDefault: v);
    _store.setBool(kWarmup, v);
  }

  void setRestSound(bool v) {
    state = state.copyWith(restSound: v);
    _store.setBool(kSound, v);
  }

  void setRestVibration(bool v) {
    state = state.copyWith(restVibration: v);
    _store.setBool(kVibration, v);
  }
}

final appPrefsProvider = NotifierProvider<AppPrefsNotifier, AppPrefs>(AppPrefsNotifier.new);
