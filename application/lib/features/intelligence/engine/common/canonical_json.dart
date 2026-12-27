import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'local_date.dart';

/// Implemented by normalized input types so they can be hashed. [toJson] returns plain JSON data
/// (null, bool, num, String, List, Map with String keys) or other [JsonEncodable]s.
abstract interface class JsonEncodable {
  Object? toJson();
}

/// Deterministic text for [value]:
/// * map keys sorted by code unit; list order is preserved (callers pass canonically ordered lists);
/// * integral doubles print without a fraction (`1.0` and `1` are the same); `-0.0` prints `0`;
/// * NaN and infinity throw [ArgumentError];
/// * [DateTime] prints as a UTC ISO-8601 string; [LocalDate] as `yyyy-mm-dd`;
/// * other objects must implement [JsonEncodable].
String canonicalJson(Object? value) {
  final out = StringBuffer();
  _write(out, value);
  return out.toString();
}

void _write(StringBuffer out, Object? value) {
  if (value == null) {
    out.write('null');
  } else if (value is bool) {
    out.write(value ? 'true' : 'false');
  } else if (value is int) {
    out.write(value.toString());
  } else if (value is double) {
    if (!value.isFinite) throw ArgumentError.value(value, 'value', 'non-finite numbers cannot be hashed');
    if (value == value.truncateToDouble()) {
      out.write(BigInt.from(value).toString());
    } else {
      out.write(value.toString());
    }
  } else if (value is String) {
    out.write(jsonEncode(value));
  } else if (value is DateTime) {
    out.write(jsonEncode(value.toUtc().toIso8601String()));
  } else if (value is LocalDate) {
    out.write(jsonEncode(value.toString()));
  } else if (value is JsonEncodable) {
    _write(out, value.toJson());
  } else if (value is Map) {
    final keys = <String>[];
    for (final k in value.keys) {
      if (k is! String) throw ArgumentError('Map keys must be strings, got ${k.runtimeType}');
      keys.add(k);
    }
    keys.sort();
    out.write('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) out.write(',');
      out.write(jsonEncode(keys[i]));
      out.write(':');
      _write(out, value[keys[i]]);
    }
    out.write('}');
  } else if (value is Iterable) {
    out.write('[');
    var first = true;
    for (final item in value) {
      if (!first) out.write(',');
      first = false;
      _write(out, item);
    }
    out.write(']');
  } else {
    throw ArgumentError('Unsupported type for canonical JSON: ${value.runtimeType}');
  }
}

/// Hash format tag. Changing the hash recipe must change this tag.
const String inputsHashFormat = 'skx_inputs_v1';

/// SHA-256 (lowercase hex) over the canonical form of the inputs actually used plus the method id and the
/// method and configuration versions, so a version change always changes the hash.
/// [inputs] must already be in canonical order where order matters (for example sets in `set_order`).
String computeInputsHash({
  required String methodId,
  required String methodVersion,
  required String configVersion,
  required Object? inputs,
}) {
  final text = canonicalJson(<String, Object?>{
    'config_version': configVersion,
    'hash_format': inputsHashFormat,
    'inputs': inputs,
    'method_id': methodId,
    'method_version': methodVersion,
  });
  return sha256.convert(utf8.encode(text)).toString();
}
