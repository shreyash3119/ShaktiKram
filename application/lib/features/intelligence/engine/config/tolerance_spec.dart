import '../common/json_read.dart';

enum ToleranceKind {
  exact('exact'),
  abs('abs'),
  maxAbsRel('max_abs_rel');

  const ToleranceKind(this.wire);
  final String wire;

  static ToleranceKind? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

/// A fixture manifest's per-file `tolerance` object, as data only. Comparing values is the parity harness's job
/// (IT-06); nothing here compares.
class ToleranceSpec {
  const ToleranceSpec._(this.kind, this.absTol, this.relTol, this.unit);

  const ToleranceSpec.exact()
      : kind = ToleranceKind.exact,
        absTol = null,
        relTol = null,
        unit = null;

  final ToleranceKind kind;
  final double? absTol;
  final double? relTol;
  final String? unit;

  /// Throws [FormatException] for an unknown kind, a missing required tolerance, or a negative/non-finite value.
  factory ToleranceSpec.fromJson(Object? json, {String path = 'tolerance'}) {
    final r = JsonReader.root(json, path);
    final kind = ToleranceKind.tryParse(r.string('kind'));
    if (kind == null) throw FormatException('$path.kind: unsupported tolerance kind', r.raw('kind'));
    switch (kind) {
      case ToleranceKind.exact:
        return const ToleranceSpec.exact();
      case ToleranceKind.abs:
        return ToleranceSpec._(kind, _nonNegative(r, 'abs_tol', path), null, r.optionalString('unit'));
      case ToleranceKind.maxAbsRel:
        return ToleranceSpec._(
          kind,
          _nonNegative(r, 'abs_tol', path),
          _nonNegative(r, 'rel_tol', path),
          r.optionalString('unit'),
        );
    }
  }
}

double _nonNegative(JsonReader r, String key, String path) {
  final v = r.optionalFiniteDouble(key);
  if (v == null || v < 0) throw FormatException('$path.$key: expected a finite number >= 0');
  return v;
}
