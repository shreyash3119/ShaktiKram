import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Why an artifact cannot be used. Every failure should produce an `unavailable` result.
enum ArtifactFailure {
  invalidExpectedHash,
  empty,
  checksumMismatch,
  malformed,
  missingValue,
  nonFiniteValue;

  /// Only a checksum mismatch has a registered scientific code. Other failures
  /// retain their typed diagnostic and still make the dependent result unavailable.
  String? get reasonCode => this == ArtifactFailure.checksumMismatch ? 'ARTIFACT_CHECKSUM_MISMATCH' : null;

  /// Explicit alias matching the R1 interface contract. Only `ARTIFACT_CHECKSUM_MISMATCH`
  /// exists in the registry; nothing else may be written into `reason_codes`.
  String? get registeredReasonCode => reasonCode;

  /// Implementation-specific diagnostic (lowercase so it cannot be mistaken for a registered code).
  /// Carry it in `data_sufficiency['artifact_diagnostic']`, never in `reason_codes`.
  String get diagnosticCode {
    switch (this) {
      case ArtifactFailure.checksumMismatch:
        return 'artifact_checksum_mismatch';
      case ArtifactFailure.invalidExpectedHash:
        return 'artifact_expected_hash_invalid';
      case ArtifactFailure.empty:
        return 'artifact_empty';
      case ArtifactFailure.malformed:
        return 'artifact_malformed';
      case ArtifactFailure.missingValue:
        return 'artifact_value_missing';
      case ArtifactFailure.nonFiniteValue:
        return 'artifact_value_non_finite';
    }
  }

  /// `[registeredReasonCode]` as a list (empty when none), ready for `reason_codes`.
  List<String> get registeredReasonCodes {
    final code = registeredReasonCode;
    return code == null ? const <String>[] : <String>[code];
  }

  /// `data_sufficiency` content for an `unavailable` result caused by this failure.
  Map<String, Object?> get dataSufficiency => <String, Object?>{'artifact_diagnostic': diagnosticCode};
}

class ArtifactCheck {
  const ArtifactCheck.ok(this.actualSha256)
      : failure = null,
        message = null;
  const ArtifactCheck.failed(this.failure, this.message, {this.actualSha256});

  final String? actualSha256;
  final ArtifactFailure? failure;
  final String? message;

  bool get ok => failure == null;
}

/// Lowercase hex SHA-256 of [bytes].
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');

/// Checks [bytes] against [expectedSha256] (64 hex characters, any case). Pure: the data layer supplies the bytes.
ArtifactCheck verifyArtifactBytes(Uint8List bytes, String expectedSha256) {
  final expected = expectedSha256.trim().toLowerCase();
  if (!_hex64.hasMatch(expected)) {
    return const ArtifactCheck.failed(ArtifactFailure.invalidExpectedHash, 'expected SHA-256 is not 64 hex characters');
  }
  if (bytes.isEmpty) return const ArtifactCheck.failed(ArtifactFailure.empty, 'artifact is empty');
  final actual = sha256Hex(bytes);
  if (actual != expected) {
    return ArtifactCheck.failed(ArtifactFailure.checksumMismatch, 'SHA-256 mismatch', actualSha256: actual);
  }
  return ArtifactCheck.ok(actual);
}

/// Result of [verifyAndDecodeJsonArtifact].
class ArtifactJsonResult {
  const ArtifactJsonResult._(this.check, this.json);

  final ArtifactCheck check;

  /// The decoded top-level JSON object; null unless [ok].
  final Map<String, Object?>? json;

  bool get ok => check.ok && json != null;
}

/// Verifies the checksum first, then decodes UTF-8 JSON that must be an object. A mismatch or malformed content
/// returns a failure; nothing is thrown.
ArtifactJsonResult verifyAndDecodeJsonArtifact(Uint8List bytes, {required String expectedSha256}) {
  final check = verifyArtifactBytes(bytes, expectedSha256);
  if (!check.ok) return ArtifactJsonResult._(check, null);
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) {
      return const ArtifactJsonResult._(
        ArtifactCheck.failed(ArtifactFailure.malformed, 'top level is not a JSON object'),
        null,
      );
    }
    final out = <String, Object?>{};
    for (final e in decoded.entries) {
      if (e.key is! String) {
        return const ArtifactJsonResult._(
          ArtifactCheck.failed(ArtifactFailure.malformed, 'object key is not a string'),
          null,
        );
      }
      out[e.key as String] = e.value;
    }
    return ArtifactJsonResult._(check, out);
  } on FormatException catch (e) {
    return ArtifactJsonResult._(ArtifactCheck.failed(ArtifactFailure.malformed, e.message), null);
  }
}

/// A required finite number read from a decoded artifact.
class ArtifactNumber {
  const ArtifactNumber._(this.value, this.failure, this.message);
  const ArtifactNumber.value(double this.value)
      : failure = null,
        message = null;

  final double? value;
  final ArtifactFailure? failure;
  final String? message;

  bool get ok => value != null;
}

/// Reads the number at [path] (for example `['full_release_reference_params', 'slope']`). Missing, non-numeric or
/// non-finite (for example `1e999`) values fail explicitly.
ArtifactNumber requireFiniteNumberAt(Map<String, Object?> json, List<String> path) {
  Object? current = json;
  for (final key in path) {
    if (current is Map && current.containsKey(key)) {
      current = current[key];
    } else {
      return ArtifactNumber._(null, ArtifactFailure.missingValue, 'missing ${path.join('.')}');
    }
  }
  if (current is! num) {
    return ArtifactNumber._(null, ArtifactFailure.missingValue, '${path.join('.')} is not a number');
  }
  if (!current.isFinite) {
    return ArtifactNumber._(null, ArtifactFailure.nonFiniteValue, '${path.join('.')} is not finite');
  }
  return ArtifactNumber.value(current.toDouble());
}
