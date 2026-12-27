import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/local_store.dart';
import '../../../core/sync/change_writer.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/auth/uuid.dart';

/// The owner's profile: the current version of the `profile_versions` record. Every save is a new version, so the
/// earlier ones stay as history. The name has no column of its own and is kept inside `preferences`.
class Profile {
  const Profile({
    this.entityId,
    this.name,
    this.dateOfBirth,
    this.heightCm,
    this.weightKg,
    this.level,
    this.sex,
    this.preferences = const {},
  });

  final String? entityId;
  final String? name;

  /// `YYYY-MM-DD`.
  final String? dateOfBirth;
  final double? heightCm;
  final double? weightKg;
  final String? level;

  /// Optional `'M'` or `'F'` stored inside `preferences.sex`; null when unset.
  final String? sex;
  final Map<String, dynamic> preferences;

  static const levels = ['beginner', 'intermediate', 'advanced'];
  static const sexValues = ['M', 'F'];

  static String? _parseSex(Object? raw) =>
      raw == 'M' || raw == 'F' ? raw as String : null;

  factory Profile.fromRecord(Map<String, dynamic> r) {
    final prefs = r['preferences'];
    final map = prefs is Map ? Map<String, dynamic>.from(prefs) : <String, dynamic>{};
    final name = map['name'];
    return Profile(
      entityId: r['entity_id'] as String?,
      name: name is String && name.trim().isNotEmpty ? name.trim() : null,
      dateOfBirth: r['date_of_birth'] as String?,
      heightCm: (r['height_cm'] as num?)?.toDouble(),
      weightKg: (r['body_weight_kg'] as num?)?.toDouble(),
      level: r['experience_level'] as String?,
      sex: _parseSex(map['sex']),
      preferences: map,
    );
  }

  /// Whole years on [today], or null without a date of birth.
  int? ageOn(DateTime today) {
    final d = dateOfBirth == null ? null : DateTime.tryParse(dateOfBirth!);
    if (d == null) return null;
    var years = today.year - d.year;
    if (today.month < d.month || (today.month == d.month && today.day < d.day)) years--;
    return years < 0 ? null : years;
  }
}

class ProfileRepository {
  ProfileRepository(this._store);

  final LocalStore _store;

  /// The highest version that is not deleted; null before a profile has been saved.
  Future<Profile?> current() async {
    final rows = await _store.list('profile_versions');
    Map<String, dynamic>? best;
    for (final r in rows) {
      final v = r['version'];
      final bv = best?['version'];
      if (best == null || (v is num && (bv is! num || v > bv))) best = r;
    }
    return best == null ? null : Profile.fromRecord(best);
  }
}

class ProfileService {
  ProfileService({required this.writer, required this.repository});

  final ChangeWriter writer;
  final ProfileRepository repository;

  /// Saves a new version. Values left null keep what the current version has. Throws [ArgumentError] with a plain
  /// sentence for a value that cannot be right; nothing is saved then.
  Future<void> save({
    String? name,
    String? dateOfBirth,
    double? heightCm,
    double? weightKg,
    String? level,
    String? sex,
    bool clearSex = false,
    DateTime? now,
  }) async {
    final today = now ?? DateTime.now();
    final trimmed = name?.trim();
    if (trimmed != null && trimmed.length > 60) throw ArgumentError('The name is too long.');
    if (heightCm != null && (heightCm < 80 || heightCm > 250)) {
      throw ArgumentError('Height must be between 80 and 250 cm.');
    }
    if (weightKg != null && (weightKg < 25 || weightKg > 400)) {
      throw ArgumentError('Weight must be between 25 and 400 kg.');
    }
    if (level != null && !Profile.levels.contains(level)) throw ArgumentError('Pick a level from the list.');
    if (sex != null && !Profile.sexValues.contains(sex)) {
      throw ArgumentError('Sex must be M or F.');
    }
    if (dateOfBirth != null) {
      final d = DateTime.tryParse(dateOfBirth);
      if (d == null) throw ArgumentError('That date of birth is not valid.');
      final age = Profile(dateOfBirth: dateOfBirth).ageOn(today);
      if (age == null || age < 10 || age > 110) throw ArgumentError('That date of birth does not look right.');
    }
    final cur = await repository.current();
    // Preserve every existing preference key (including sex, name, and unknown keys).
    final prefs = {...?cur?.preferences};
    if (trimmed != null) {
      if (trimmed.isEmpty) {
        prefs.remove('name');
      } else {
        prefs['name'] = trimmed;
      }
    }
    if (clearSex) {
      prefs.remove('sex');
    } else if (sex != null) {
      prefs['sex'] = sex;
    }
    final dob = dateOfBirth ?? cur?.dateOfBirth;
    final h = heightCm ?? cur?.heightCm;
    final w = weightKg ?? cur?.weightKg;
    final lv = level ?? cur?.level;
    await writer.newVersion('profile_versions', {
      'entity_id': cur?.entityId ?? newUuidV7(),
      if (dob != null) 'date_of_birth': dob,
      if (h != null) 'height_cm': h,
      if (w != null) 'body_weight_kg': w,
      if (lv != null) 'experience_level': lv,
      'preferences': prefs,
    }, reason: 'Profile edited');
  }
}

final profileRepositoryProvider = Provider<ProfileRepository>((ref) => ProfileRepository(ref.read(localStoreProvider)));

final profileServiceProvider = Provider<ProfileService>(
  (ref) => ProfileService(writer: ref.read(changeWriterProvider), repository: ref.read(profileRepositoryProvider)),
);

final profileProvider = FutureProvider<Profile?>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(profileRepositoryProvider).current();
});
