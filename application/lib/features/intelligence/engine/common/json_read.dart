/// Small strict reader for decoded JSON objects. Errors are [FormatException]s that name the JSON path.
class JsonReader {
  JsonReader(this.map, this.path);

  /// [json] must be a JSON object with string keys.
  factory JsonReader.root(Object? json, String path) {
    if (json is! Map) throw FormatException('$path: expected a JSON object');
    final out = <String, Object?>{};
    for (final entry in json.entries) {
      final key = entry.key;
      if (key is! String) throw FormatException('$path: object keys must be strings');
      out[key] = entry.value;
    }
    return JsonReader(out, path);
  }

  final Map<String, Object?> map;
  final String path;

  String _at(String key) => '$path.$key';

  bool has(String key) => map.containsKey(key) && map[key] != null;

  Object? raw(String key) => map[key];

  String string(String key) {
    final v = map[key];
    if (v is String && v.isNotEmpty) return v;
    throw FormatException('${_at(key)}: expected a non-empty string');
  }

  String? optionalString(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is String) return v;
    throw FormatException('${_at(key)}: expected a string or null');
  }

  bool boolean(String key) {
    final v = map[key];
    if (v is bool) return v;
    throw FormatException('${_at(key)}: expected true or false');
  }

  bool? optionalBool(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is bool) return v;
    throw FormatException('${_at(key)}: expected true, false or null');
  }

  int? optionalInt(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is int) return v;
    throw FormatException('${_at(key)}: expected an integer or null');
  }

  double? optionalFiniteDouble(String key) {
    final v = map[key];
    if (v == null) return null;
    if (v is num && v.isFinite) return v.toDouble();
    throw FormatException('${_at(key)}: expected a finite number or null');
  }

  JsonReader object(String key) => JsonReader.root(map[key], _at(key));

  JsonReader? optionalObject(String key) => map[key] == null ? null : object(key);

  /// A list of strings. A missing or null key gives an empty list unless [required].
  List<String> stringList(String key, {bool required = false}) {
    final v = map[key];
    if (v == null) {
      if (required) throw FormatException('${_at(key)}: required list is missing');
      return const <String>[];
    }
    if (v is! List) throw FormatException('${_at(key)}: expected a list');
    final out = <String>[];
    for (var i = 0; i < v.length; i++) {
      final item = v[i];
      if (item is! String) throw FormatException('${_at(key)}[$i]: expected a string');
      out.add(item);
    }
    return out;
  }

  List<Object?> list(String key) {
    final v = map[key];
    if (v is List) return v;
    throw FormatException('${_at(key)}: expected a list');
  }
}
