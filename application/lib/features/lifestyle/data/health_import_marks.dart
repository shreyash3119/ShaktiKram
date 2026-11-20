import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the phone remembers about Health Connect imports: which Health Connect record became which saved record
/// (so a record is never imported twice and the list can say "Health Connect"), and when each kind last synced.
/// Kept on this phone only, because the sleep table has no source column.
abstract class ImportMarks {
  /// Health Connect id to saved record id. A value of `-` means "seen, matched an entry you already had; not imported".
  Map<String, String> read(String kind);

  Future<void> add(String kind, String externalId, String recordId);

  DateTime? lastSync(String kind);

  Future<void> setLastSync(String kind, DateTime at);
}

class MemoryImportMarks implements ImportMarks {
  final Map<String, Map<String, String>> _marks = {};
  final Map<String, DateTime> _last = {};

  @override
  Map<String, String> read(String kind) => Map.of(_marks[kind] ?? const {});

  @override
  Future<void> add(String kind, String externalId, String recordId) async {
    (_marks[kind] ??= {})[externalId] = recordId;
  }

  @override
  DateTime? lastSync(String kind) => _last[kind];

  @override
  Future<void> setLastSync(String kind, DateTime at) async => _last[kind] = at;
}

class PrefsImportMarks implements ImportMarks {
  PrefsImportMarks(this._prefs);

  final SharedPreferences _prefs;

  @override
  Map<String, String> read(String kind) {
    final raw = _prefs.getString('hc_marks_$kind');
    if (raw == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> add(String kind, String externalId, String recordId) async {
    final m = read(kind)..[externalId] = recordId;
    await _prefs.setString('hc_marks_$kind', jsonEncode(m));
  }

  @override
  DateTime? lastSync(String kind) {
    final s = _prefs.getString('hc_last_$kind');
    return s == null ? null : DateTime.tryParse(s);
  }

  @override
  Future<void> setLastSync(String kind, DateTime at) => _prefs.setString('hc_last_$kind', at.toUtc().toIso8601String());
}

/// Replaced in `main.dart` with the version that is saved on the phone.
final importMarksProvider = Provider<ImportMarks>((ref) => MemoryImportMarks());
