import '../common/json_read.dart';
import 'config_result.dart';

/// Disclosure id -> approved copy. The engine only emits ids; the presentation layer shows the text.
/// Additional ids need no code change.
class DisclosureRegistry {
  DisclosureRegistry._(this.schemaVersion, Map<String, String> texts) : _texts = Map<String, String>.unmodifiable(texts);

  final String? schemaVersion;
  final Map<String, String> _texts;

  Iterable<String> get ids => _texts.keys;
  bool contains(String id) => _texts.containsKey(id);

  /// Null for an unknown id (never throws, never invents text).
  String? textFor(String id) => _texts[id];

  factory DisclosureRegistry.fromJson(Object? json) {
    final r = JsonReader.root(json, 'disclosures');
    final body = r.object('disclosures');
    final texts = <String, String>{};
    for (final entry in body.map.entries) {
      final v = entry.value;
      if (v is! String || v.isEmpty) {
        throw FormatException('disclosures.disclosures.${entry.key}: expected non-empty text');
      }
      texts[entry.key] = v;
    }
    if (texts.isEmpty) throw const FormatException('disclosures: no disclosure entries');
    return DisclosureRegistry._(r.optionalString('schema_version'), texts);
  }

  static ConfigResult<DisclosureRegistry> parse(String text) =>
      parseConfigText<DisclosureRegistry>('disclosures', text, DisclosureRegistry.fromJson);
}
