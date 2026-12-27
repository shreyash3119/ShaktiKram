import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the reminder choices are kept. The app uses [SharedPrefsReminderStore]; tests use the in-memory one.
abstract class ReminderStore {
  bool? getBool(String key);
  int? getInt(String key);
  Future<void> setBool(String key, bool value);
  Future<void> setInt(String key, int value);
  String? getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
}

class MemoryReminderStore implements ReminderStore {
  final Map<String, Object> _values = {};

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  int? getInt(String key) => _values[key] as int?;

  @override
  Future<void> setBool(String key, bool value) async => _values[key] = value;

  @override
  Future<void> setInt(String key, int value) async => _values[key] = value;

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  Future<void> setString(String key, String value) async => _values[key] = value;

  @override
  Future<void> remove(String key) async => _values.remove(key);
}

class SharedPrefsReminderStore implements ReminderStore {
  SharedPrefsReminderStore(this._prefs);

  final SharedPreferences _prefs;

  @override
  bool? getBool(String key) => _prefs.getBool(key);

  @override
  int? getInt(String key) => _prefs.getInt(key);

  @override
  Future<void> setBool(String key, bool value) => _prefs.setBool(key, value);

  @override
  Future<void> setInt(String key, int value) => _prefs.setInt(key, value);

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) => _prefs.setString(key, value);

  @override
  Future<void> remove(String key) => _prefs.remove(key);
}

final reminderStoreProvider = Provider<ReminderStore>((ref) => MemoryReminderStore());

/// How often the sync reminder repeats: every day, one day a week, or several chosen days a week.
enum SyncReminderMode { daily, weekly, custom }

/// Which reminders are on, and at what time of day (minutes after midnight, phone time).
class ReminderSettings {
  const ReminderSettings({
    this.workout = true,
    this.leaveForGym = true,
    this.supplements = true,
    this.water = false,
    this.reassessment = true,
    this.workoutMinutes = 18 * 60,
    this.supplementMinutes = 9 * 60,
    this.trainingDays = defaultTrainingDays,
    this.syncReminder = true,
    this.syncMode = SyncReminderMode.weekly,
    this.syncDays = 1 << 6, // Sunday
    this.syncMinutes = 20 * 60,
    this.skills = false,
    this.skillsDays = defaultTrainingDays,
    this.skillsMinutes = 18 * 60,
  });

  /// Monday, Wednesday and Friday. Bit 0 is Monday, bit 6 is Sunday.
  static const defaultTrainingDays = 1 | 4 | 16;

  final bool workout;
  final bool leaveForGym;
  final bool supplements;
  final bool water;
  final bool reassessment;
  final int workoutMinutes;
  final int supplementMinutes;

  /// The days you train, as a bit mask (bit 0 Monday ... bit 6 Sunday). Workout and leave-for-gym reminders repeat on them.
  final int trainingDays;

  /// "Turn on your laptop and sync" reminder. Only sent while changes are waiting to be synced.
  final bool syncReminder;
  final SyncReminderMode syncMode;
  final int syncDays;
  final int syncMinutes;

  /// Scheduled practice nudges for active skills (default off until the owner starts a skill).
  final bool skills;
  final int skillsDays;
  final int skillsMinutes;

  bool trains(int weekday) => trainingDays & (1 << (weekday - 1)) != 0;
  bool syncOn(int weekday) => syncDays & (1 << (weekday - 1)) != 0;
  bool skillsOn(int weekday) => skillsDays & (1 << (weekday - 1)) != 0;

  ReminderSettings copyWith({
    bool? workout,
    bool? leaveForGym,
    bool? supplements,
    bool? water,
    bool? reassessment,
    int? workoutMinutes,
    int? supplementMinutes,
    int? trainingDays,
    bool? syncReminder,
    SyncReminderMode? syncMode,
    int? syncDays,
    int? syncMinutes,
    bool? skills,
    int? skillsDays,
    int? skillsMinutes,
  }) => ReminderSettings(
    workout: workout ?? this.workout,
    leaveForGym: leaveForGym ?? this.leaveForGym,
    supplements: supplements ?? this.supplements,
    water: water ?? this.water,
    reassessment: reassessment ?? this.reassessment,
    workoutMinutes: workoutMinutes ?? this.workoutMinutes,
    supplementMinutes: supplementMinutes ?? this.supplementMinutes,
    trainingDays: trainingDays ?? this.trainingDays,
    syncReminder: syncReminder ?? this.syncReminder,
    syncMode: syncMode ?? this.syncMode,
    syncDays: syncDays ?? this.syncDays,
    syncMinutes: syncMinutes ?? this.syncMinutes,
    skills: skills ?? this.skills,
    skillsDays: skillsDays ?? this.skillsDays,
    skillsMinutes: skillsMinutes ?? this.skillsMinutes,
  );

  bool get anyOn => workout || leaveForGym || supplements || water || reassessment || syncReminder || skills;
}

/// The settings keys double as the toggle names used on the Notifications page.
class ReminderSettingsNotifier extends Notifier<ReminderSettings> {
  static const kWorkout = 'rem_workout';
  static const kLeave = 'rem_leave';
  static const kSupplements = 'rem_supplements';
  static const kWater = 'rem_water';
  static const kReassess = 'rem_reassess';
  static const kWorkoutTime = 'rem_workout_min';
  static const kSupplementTime = 'rem_supplement_min';
  static const kTrainingDays = 'rem_training_days';
  static const kSyncOn = 'rem_sync';
  static const kSyncMode = 'rem_sync_mode';
  static const kSyncDays = 'rem_sync_days';
  static const kSyncTime = 'rem_sync_min';
  static const kSkillsOn = 'rem_skills';
  static const kSkillsDays = 'rem_skills_days';
  static const kSkillsTime = 'rem_skills_min';

  @override
  ReminderSettings build() {
    final s = ref.read(reminderStoreProvider);
    const d = ReminderSettings();
    return ReminderSettings(
      workout: s.getBool(kWorkout) ?? d.workout,
      leaveForGym: s.getBool(kLeave) ?? d.leaveForGym,
      supplements: s.getBool(kSupplements) ?? d.supplements,
      water: s.getBool(kWater) ?? d.water,
      reassessment: s.getBool(kReassess) ?? d.reassessment,
      workoutMinutes: s.getInt(kWorkoutTime) ?? d.workoutMinutes,
      supplementMinutes: s.getInt(kSupplementTime) ?? d.supplementMinutes,
      trainingDays: s.getInt(kTrainingDays) ?? d.trainingDays,
      syncReminder: s.getBool(kSyncOn) ?? d.syncReminder,
      syncMode: SyncReminderMode.values[(s.getInt(kSyncMode) ?? d.syncMode.index).clamp(0, 2)],
      syncDays: s.getInt(kSyncDays) ?? d.syncDays,
      syncMinutes: s.getInt(kSyncTime) ?? d.syncMinutes,
      skills: s.getBool(kSkillsOn) ?? d.skills,
      skillsDays: s.getInt(kSkillsDays) ?? d.skillsDays,
      skillsMinutes: s.getInt(kSkillsTime) ?? d.skillsMinutes,
    );
  }

  ReminderStore get _store => ref.read(reminderStoreProvider);

  void setWorkout(bool v) {
    state = state.copyWith(workout: v);
    _store.setBool(kWorkout, v);
  }

  void setLeaveForGym(bool v) {
    state = state.copyWith(leaveForGym: v);
    _store.setBool(kLeave, v);
  }

  void setSupplements(bool v) {
    state = state.copyWith(supplements: v);
    _store.setBool(kSupplements, v);
  }

  void setWater(bool v) {
    state = state.copyWith(water: v);
    _store.setBool(kWater, v);
  }

  void setReassessment(bool v) {
    state = state.copyWith(reassessment: v);
    _store.setBool(kReassess, v);
  }

  void setWorkoutMinutes(int v) {
    state = state.copyWith(workoutMinutes: v);
    _store.setInt(kWorkoutTime, v);
  }

  void setSupplementMinutes(int v) {
    state = state.copyWith(supplementMinutes: v);
    _store.setInt(kSupplementTime, v);
  }

  void setTrainingDays(int mask) {
    state = state.copyWith(trainingDays: mask);
    _store.setInt(kTrainingDays, mask);
  }

  void setSyncReminder(bool v) {
    state = state.copyWith(syncReminder: v);
    _store.setBool(kSyncOn, v);
  }

  void setSyncMode(SyncReminderMode v) {
    state = state.copyWith(syncMode: v);
    _store.setInt(kSyncMode, v.index);
  }

  void setSyncDays(int mask) {
    state = state.copyWith(syncDays: mask);
    _store.setInt(kSyncDays, mask);
  }

  void setSyncMinutes(int v) {
    state = state.copyWith(syncMinutes: v);
    _store.setInt(kSyncTime, v);
  }

  void setSkills(bool v) {
    state = state.copyWith(skills: v);
    _store.setBool(kSkillsOn, v);
  }

  void setSkillsDays(int mask) {
    state = state.copyWith(skillsDays: mask);
    _store.setInt(kSkillsDays, mask);
  }

  void setSkillsMinutes(int v) {
    state = state.copyWith(skillsMinutes: v);
    _store.setInt(kSkillsTime, v);
  }
}

final reminderSettingsProvider =
    NotifierProvider<ReminderSettingsNotifier, ReminderSettings>(ReminderSettingsNotifier.new);
