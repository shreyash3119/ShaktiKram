import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

typedef JsonMap = Map<String, dynamic>;

T _require<T>(Object? value, String path) {
  if (value is! T) throw FormatException('$path must be $T');
  return value;
}

void _validate(Object? value, String path) {
  if (value == null || value is bool || value is String) return;
  if (value is num && value.isFinite) return;
  if (value is List) {
    for (var i = 0; i < value.length; i++) {
      _validate(value[i], '$path[$i]');
    }
    return;
  }
  if (value is Map) {
    for (final entry in value.entries) {
      _require<String>(entry.key, '$path key');
      _validate(entry.value, '$path.${entry.key}');
    }
    return;
  }
  throw FormatException('$path must be a finite JSON value');
}

class Tolerance {
  final double absolute, relative;
  final bool exact;
  const Tolerance._(this.absolute, this.relative, {this.exact = false});

  factory Tolerance.parse(JsonMap declaration) {
    double limit(String key) {
      final n = _require<num>(declaration[key], 'tolerance.$key');
      if (!n.isFinite || n < 0) throw FormatException('Invalid $key');
      return n.toDouble();
    }

    switch (declaration['kind']) {
      case 'exact':
        return const Tolerance._(0, 0, exact: true);
      case 'abs':
        return Tolerance._(limit('abs_tol'), 0);
      case 'max_abs_rel':
        return Tolerance._(limit('abs_tol'), limit('rel_tol'));
      default:
        throw FormatException('Unknown tolerance kind: ${declaration["kind"]}');
    }
  }
}

class ParityFixture {
  final String function;
  final List<JsonMap> cases;
  final JsonMap manifest;
  final Tolerance tolerance;
  ParityFixture._(this.function, this.cases, this.manifest, this.tolerance);
}

ParityFixture loadFixture(File file) {
  final sibling = File.fromUri(file.parent.uri.resolve('manifest.json'));
  return parseFixture(
    file.uri.pathSegments.last,
    file.readAsStringSync(),
    sibling.readAsStringSync(),
  );
}

ParityFixture parseFixture(String name, String source, String manifestSource) {
  JsonMap decode(String text, String label) {
    final result = _require<JsonMap>(jsonDecode(text), label);
    _validate(result, label);
    return result;
  }

  final manifest = decode(manifestSource, 'manifest');
  for (final key in ['schema_version', 'model_id']) {
    _require<String>(manifest[key], 'manifest.$key');
  }
  final files = _require<JsonMap>(manifest['files'], 'manifest.files');
  final entry = _require<JsonMap>(files[name], 'manifest.files.$name');
  _digest(entry['sha256'], name);
  final tolerance = Tolerance.parse(
    _require<JsonMap>(entry['tolerance'], '$name.tolerance'),
  );
  final fixture = decode(source, name);
  final function = _require<String>(fixture['function'], '$name.function');
  if (function != entry['function']) {
    throw FormatException('$name.function disagrees with manifest');
  }
  final cases = <JsonMap>[];
  for (final item in _require<List>(fixture['cases'], '$name.cases')) {
    final path = '$name.cases[${cases.length}]';
    final row = _require<JsonMap>(item, path);
    _require<String>(row['name'], '$path.name');
    _require<JsonMap>(row['input'], '$path.input');
    _require<JsonMap>(row['expect'], '$path.expect');
    cases.add(row);
  }
  if (_require<int>(entry['case_count'], '$name.case_count') != cases.length) {
    throw FormatException('$name.case_count disagrees with fixture');
  }
  return ParityFixture._(function, cases, manifest, tolerance);
}

final _counts = RegExp(
  r'(^|_)(count|counts|sets|reps|sessions|days|set_order)($|_)',
);
final _categorical = RegExp(
  r'(^|_)(id|ids|code|codes|tier|eligible|eligibility|status|class|active|enabled|engineered|licence|low_conf|sha256|flag|flags)$',
);

List<String> compareParity(
  Object? expected,
  Object? actual, {
  Tolerance? tolerance,
  Set<String> exactFields = const {},
}) {
  _validate(expected, 'expected');
  _validate(actual, 'actual');
  final differences = <String>[];
  void visit(Object? e, Object? a, String path, String field) {
    if (e is Map && a is Map) {
      for (final key in {...e.keys, ...a.keys}.cast<String>()) {
        final child = '$path.$key';
        if (!e.containsKey(key) || !a.containsKey(key)) {
          differences.add(
            '$child: ${a.containsKey(key) ? "unexpected" : "missing"}',
          );
        } else {
          visit(e[key], a[key], child, key);
        }
      }
      return;
    }
    if (e is List && a is List) {
      if (e.length != a.length) {
        differences.add('$path.length: expected ${e.length}, got ${a.length}');
      }
      for (var i = 0; i < math.min(e.length, a.length); i++) {
        visit(e[i], a[i], '$path[$i]', field);
      }
      return;
    }
    if (e is num && a is num) {
      if (tolerance?.exact == true ||
          exactFields.contains(field) ||
          _categorical.hasMatch(field) ||
          (e is int && _counts.hasMatch(field))) {
        if (e.runtimeType == a.runtimeType && e == a) return;
      } else {
        final magnitude = e.toDouble().abs();
        var limit = switch (field) {
          'fm_plus_ffm_minus_weight_kg' || 'target_weekly' => 1e-9,
          'slope_pct_per_month' => 1e-4,
          _ => math.max(1e-6, 1e-6 * magnitude),
        };
        if (tolerance != null) {
          limit = math.min(
            limit,
            math.max(tolerance.absolute, tolerance.relative * magnitude),
          );
        }
        if ((a.toDouble() - e.toDouble()).abs() <= limit) return;
      }
    } else if (e == a) {
      return;
    }
    differences.add('$path: expected ${jsonEncode(e)}, got ${jsonEncode(a)}');
  }

  visit(expected, actual, r'$', '');
  return differences;
}

String sha256Bytes(Uint8List bytes) => sha256.convert(bytes).toString();

String _digest(Object? value, String label) {
  if (value is! String || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value)) {
    throw FormatException('Invalid SHA-256 for $label');
  }
  return value.toLowerCase();
}

bool verifyManifestEntry(JsonMap manifest, String name, Uint8List bytes) {
  final files = _require<JsonMap>(manifest['files'], 'manifest.files');
  final entry = files[name];
  return sha256Bytes(bytes) ==
      _digest(entry is Map ? entry['sha256'] : entry, name);
}

bool verifySidecar(String sidecar, String name, Uint8List bytes) {
  final match = RegExp(
    r'^([0-9a-fA-F]{64})  ([^\r\n]+)$',
  ).firstMatch(sidecar.trimRight());
  if (match == null) throw const FormatException('Invalid SHA-256 sidecar');
  return match[2] == name && match[1]!.toLowerCase() == sha256Bytes(bytes);
}
