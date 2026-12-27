import 'dart:convert';

import '../../../core/db/local_store.dart';
import '../engine/common/analytic_result.dart';

/// Disposable `insight_cache` adapter for Intelligence outputs (IT-03).
///
/// Key format: `intel:v1:<model_id>:<output_id>:<subject>`.
/// Requires no new database columns; mismatched hash/version/revision means ignore.
class IntelligenceCache {
  const IntelligenceCache(this._store);

  final LocalStore _store;

  static String cacheKey({
    required String modelId,
    required String outputId,
    required String subject,
  }) =>
      'intel:v1:$modelId:$outputId:$subject';

  /// Reads a cached [AnalyticResult] if and only if its hash, method version,
  /// config version, and source revision all match. Returns null otherwise.
  Future<AnalyticResult?> readValid({
    required String modelId,
    required String outputId,
    required String subject,
    required String expectedInputsHash,
    required String expectedMethodVersion,
    required String expectedConfigVersion,
    int? expectedDataRevision,
  }) async {
    final key = cacheKey(
      modelId: modelId,
      outputId: outputId,
      subject: subject,
    );
    final entry = await _store.readInsight(key);
    if (entry == null) return null;
    try {
      final decoded = jsonDecode(entry.payload);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['inputs_hash'] != expectedInputsHash) return null;
      if (decoded['method_version'] != expectedMethodVersion) return null;
      if (decoded['config_version'] != expectedConfigVersion) return null;
      if (expectedDataRevision != null &&
          decoded['data_revision'] != expectedDataRevision) {
        return null;
      }
      final resultRaw = decoded['result'];
      if (resultRaw is! Map) return null;
      return AnalyticResult.fromJson(resultRaw);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  /// Stores a disposable cache payload containing provenance metadata and the
  /// serialized [AnalyticResult].
  Future<void> write({
    required AnalyticResult result,
    required String subject,
    required int dataRevision,
  }) async {
    final key = cacheKey(
      modelId: result.modelId,
      outputId: result.outputId,
      subject: subject,
    );
    final payload = jsonEncode(<String, Object?>{
      'inputs_hash': result.provenance.inputsHash,
      'method_version': result.methodVersion,
      'config_version': result.configVersion,
      'calculated_at_utc': result.calculatedAtUtc.toUtc().toIso8601String(),
      'data_revision': dataRevision,
      'pending_changes': result.provenance.pendingChanges,
      'last_full_sync': result.provenance.lastFullSync?.toUtc().toIso8601String(),
      'result': result.toJson(),
    });
    await _store.writeInsight(key, payload, result.calculatedAtUtc.toUtc());
  }
}
