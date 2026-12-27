// Keyed-subset matcher (RULES 14): `expect` is a subset of the actual output, numbers within 0.005,
// object arrays keyed by id fields match by key, evidence lists are exact and ordered,
// stage_skips (and other listed arrays) match index-wise. Pure Dart, no packages.

const _tolerance = 0.005;
const _keyFields = ['stage_key', 'checkpoint_key', 'set_id'];
const _exactLists = {'evidence', 'evidence_ids'};
const _indexWise = {'stage_skips', 'recommendations', 'cards', 'informational', 'deferred', 'suppressed_ids'};

/// Returns a list of mismatch descriptions (empty = match).
List<String> matchSubset(Object? expected, Object? actual, [String path = r'$', String? field]) {
  final out = <String>[];
  if (expected is Map) {
    if (actual is! Map) return ['$path: expected an object, got ${actual.runtimeType}'];
    expected.forEach((k, v) {
      out.addAll(matchSubset(v, actual.containsKey(k) ? actual[k] : null, '$path.$k', k as String));
    });
    return out;
  }
  if (expected is List) {
    if (actual is! List) return ['$path: expected a list, got ${actual == null ? 'null' : actual.runtimeType}'];
    // an empty expected list of keyed rows (checkpoints, ignored sets, readiness) lists nothing to check
    if (expected.isEmpty && !_exactLists.contains(field) && !_indexWise.contains(field)) return out;
    final keyed = expected.isNotEmpty && expected.every((e) => e is Map && _keyFields.any(e.containsKey));
    if (keyed && !_exactLists.contains(field) && !_indexWise.contains(field)) {
      final kf = _keyFields.firstWhere((f) => (expected.first as Map).containsKey(f));
      for (final e in expected) {
        final id = (e as Map)[kf];
        final matches = actual.where((a) => a is Map && a[kf] == id).toList();
        if (matches.isEmpty) {
          out.add('$path: no element with $kf=$id');
          continue;
        }
        // several actual rows can share a key only if the engine duplicated one; check the first
        out.addAll(matchSubset(e, matches.first, '$path[$kf=$id]'));
      }
      return out;
    }
    if (_exactLists.contains(field)) {
      if (actual.length != expected.length) out.add('$path: length ${actual.length}, expected ${expected.length}');
      for (var i = 0; i < expected.length && i < actual.length; i++) {
        out.addAll(matchSubset(expected[i], actual[i], '$path[$i]'));
      }
      return out;
    }
    if (_indexWise.contains(field)) {
      if (actual.length != expected.length) out.add('$path: length ${actual.length}, expected ${expected.length}');
      for (var i = 0; i < expected.length && i < actual.length; i++) {
        out.addAll(matchSubset(expected[i], actual[i], '$path[$i]'));
      }
      return out;
    }
    // plain list of scalars: exact
    if (actual.length != expected.length) return ['$path: length ${actual.length}, expected ${expected.length}'];
    for (var i = 0; i < expected.length; i++) {
      out.addAll(matchSubset(expected[i], actual[i], '$path[$i]'));
    }
    return out;
  }
  if (expected is num) {
    if (actual is! num || (expected - actual).abs() > _tolerance) out.add('$path: expected $expected, got $actual');
    return out;
  }
  if (expected != actual) out.add('$path: expected $expected, got $actual');
  return out;
}
