import 'dart:typed_data';

import '../common/artifact_integrity.dart';

/// RFM recalibration coefficients loaded exclusively from the frozen IT-02
/// artifact (`rfm_recal_inference_params_v1.0.json`). Zero scientific
/// constants are duplicated as Dart literals.
class RfmArtifactParams {
  const RfmArtifactParams({
    required this.sha256,
    required this.intercept,
    required this.slope,
    required this.conformal90HalfWidthPp,
  });

  final String sha256;
  final double intercept;
  final double slope;
  final double conformal90HalfWidthPp;
}

class RfmArtifactLoadResult {
  const RfmArtifactLoadResult._(this.params, this.failure, this.message);

  final RfmArtifactParams? params;
  final ArtifactFailure? failure;
  final String? message;

  bool get ok => params != null;

  /// Only checksum mismatch maps to a registered scientific reason code.
  String? get reasonCode => failure?.reasonCode;
}

/// Verifies [bytes] against [expectedSha256] and extracts required finite RFM
/// recalibration parameters. Never throws on bad bytes or schema errors.
RfmArtifactLoadResult loadRfmArtifactParams({
  required Uint8List? bytes,
  required String expectedSha256,
}) {
  if (bytes == null) {
    return const RfmArtifactLoadResult._(
      null,
      ArtifactFailure.empty,
      'RFM artifact bytes were not supplied',
    );
  }
  final decoded = verifyAndDecodeJsonArtifact(
    bytes,
    expectedSha256: expectedSha256,
  );
  if (!decoded.ok) {
    return RfmArtifactLoadResult._(
      null,
      decoded.check.failure,
      decoded.check.message,
    );
  }
  final json = decoded.json!;
  const section = 'full_release_reference_params';

  final intercept = requireFiniteNumberAt(json, const <String>[section, 'intercept']);
  if (!intercept.ok) {
    return RfmArtifactLoadResult._(null, intercept.failure, intercept.message);
  }
  final slope = requireFiniteNumberAt(json, const <String>[section, 'slope']);
  if (!slope.ok) {
    return RfmArtifactLoadResult._(null, slope.failure, slope.message);
  }
  final halfWidth = requireFiniteNumberAt(
    json,
    const <String>[section, 'conformal_90_half_width_pp'],
  );
  if (!halfWidth.ok) {
    return RfmArtifactLoadResult._(null, halfWidth.failure, halfWidth.message);
  }

  return RfmArtifactLoadResult._(
    RfmArtifactParams(
      sha256: decoded.check.actualSha256!,
      intercept: intercept.value!,
      slope: slope.value!,
      conformal90HalfWidthPp: halfWidth.value!,
    ),
    null,
    null,
  );
}
