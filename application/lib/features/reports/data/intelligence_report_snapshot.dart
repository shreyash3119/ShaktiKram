import '../../intelligence/data/intelligence_composer_providers.dart'
    show evaluateDirectOutputGate;
import '../../intelligence/engine/common/analytic_enums.dart';
import '../../intelligence/engine/common/analytic_result.dart';
import '../../intelligence/engine/config/method_registry.dart';
import '../../intelligence/engine/config/restriction_config.dart';
import '../../intelligence/insights/intelligence_feature_flags.dart';

/// Wire contract version shared with `backend/fastapi/app/reports/intelligence.py`.
const intelligenceSnapshotSchemaVersion = 'skx_intel_report_snapshot_v1.0';

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Object? _sanitizeValue(Object? v) {
  if (v == null || v is bool || v is int || v is String) return v;
  if (v is double) return v.isFinite ? v : null;
  if (v is Map) {
    final out = <String, Object?>{};
    for (final e in v.entries) {
      final key = '${e.key}';
      final sv = e.value;
      if (sv == null || sv is bool || sv is int || sv is String) {
        out[key] = sv;
      } else if (sv is double && sv.isFinite) {
        out[key] = sv;
      }
      if (out.length >= 32) break;
    }
    return out;
  }
  return null;
}

Map<String, Object?>? _sanitizeFlatMap(Map<String, Object?>? raw) {
  if (raw == null || raw.isEmpty) return null;
  final out = <String, Object?>{};
  for (final e in raw.entries) {
    final v = e.value;
    if (v == null || v is bool || v is int || v is String) {
      out[e.key] = v;
    } else if (v is double && v.isFinite) {
      out[e.key] = v;
    }
    if (out.length >= 32) break;
  }
  return out.isEmpty ? null : out;
}

/// Builds a bounded, request-scoped Intelligence snapshot JSON payload for
/// `POST /api/v1/reports/export`.
///
/// Returns `null` when zero eligible results qualify (allowing callers to keep
/// the existing `GET /api/v1/reports/export` path unchanged).
///
/// Enforces:
/// - Feature switch enabled (`flags.isFamilyEnabled`)
/// - Fail-closed registry/gate check (`evaluateDirectOutputGate`)
/// - Deduplication by `(modelId, outputId, subject)`
/// - Causal `asOfUtc` clamped inside `[periodStart, periodEnd]`
/// - No raw workout history, credentials, or full artifacts
Map<String, dynamic>? buildIntelligenceReportSnapshot({
  required Iterable<AnalyticResult> results,
  required IntelligenceFeatureFlags flags,
  required MethodRegistry registry,
  required RestrictionConfig restrictions,
  required DateTime periodStart,
  required DateTime periodEnd,
  required DateTime asOfUtc,
  required DateTime calculatedAtUtc,
  String subject = 'owner',
  int? pendingChanges,
  DateTime? lastFullSyncUtc,
  bool? syncIncomplete,
}) {
  final start = DateTime.utc(periodStart.year, periodStart.month, periodStart.day);
  final end = DateTime.utc(periodEnd.year, periodEnd.month, periodEnd.day);
  final asOf = asOfUtc.toUtc();
  final calc = calculatedAtUtc.toUtc();

  if (end.isBefore(start)) {
    throw ArgumentError('periodEnd must not be before periodStart');
  }
  final asOfDay = DateTime.utc(asOf.year, asOf.month, asOf.day);
  if (asOfDay.isBefore(start) || asOfDay.isAfter(end)) {
    throw ArgumentError('asOfUtc must fall within [periodStart, periodEnd]');
  }
  if (asOf.isAfter(calc)) {
    throw ArgumentError('asOfUtc must not be after calculatedAtUtc');
  }

  final seen = <String>{};
  final items = <Map<String, dynamic>>[];

  for (final r in results) {
    if (!flags.isFamilyEnabled(r.modelId, r.outputId)) continue;
    final key = '${r.modelId}|${r.outputId}|$subject';
    if (!seen.add(key)) continue;

    final entry = registry.find(r.modelId, r.outputId);
    if (entry == null) continue;

    final canExportValues = evaluateDirectOutputGate(
      modelId: r.modelId,
      outputId: r.outputId,
      registry: registry,
      restrictions: restrictions,
    );

    final isValueState =
        r.availabilityStatus == AvailabilityStatus.available ||
        r.availabilityStatus == AvailabilityStatus.limited;

    // Never export restricted/gated values or blocked recommendation claims.
    if (isValueState && !canExportValues) continue;
    final sanitizedVal = isValueState ? _sanitizeValue(r.value) : null;
    if (isValueState && sanitizedVal == null) continue;

    final disclosureSet = <String>{
      ...entry.disclosureIds,
      ...r.disclosureIds,
    }.toList(growable: false);

    items.add(<String, dynamic>{
      'model_id': r.modelId,
      'output_id': r.outputId,
      'subject': subject,
      'method_id': r.methodId,
      'method_version': r.methodVersion,
      'config_version': r.configVersion,
      'output_class': r.outputClass.wire,
      'availability_status': r.availabilityStatus.wire,
      'scientific_eligibility': r.scientificEligibility.wire,
      if (r.evidenceTier != null) 'evidence_tier': r.evidenceTier,
      'recommendation_eligible': canExportValues && r.recommendationEligible,
      'deployment_flags': <String, bool>{
        'implemented': r.deploymentFlags.implemented,
        'eligible': r.deploymentFlags.eligible,
        'licence_ok': r.deploymentFlags.licenceOk,
        'active': canExportValues && r.deploymentFlags.active,
      },
      'value': sanitizedVal,
      if (r.unit != null) 'unit': r.unit,
      if (r.historyWindow != null) 'history_window': r.historyWindow,
      if (r.observationTimestamp != null)
        'observation_timestamp': r.observationTimestamp!.toUtc().toIso8601String(),
      if (r.dataSufficiency != null)
        'data_sufficiency': _sanitizeFlatMap(r.dataSufficiency),
      'reason_codes': r.reasonCodes,
      'restriction_codes': r.restrictionCodes,
      'disclosure_ids': disclosureSet,
      if (r.provenance.inputsHash != null && r.provenance.inputsHash!.isNotEmpty)
        'inputs_hash': r.provenance.inputsHash,
      if (r.provenance.artifactSha256 != null &&
          RegExp(r'^[0-9a-f]{64}$').hasMatch(r.provenance.artifactSha256!))
        'artifact_sha256': r.provenance.artifactSha256,
    });
  }

  if (items.isEmpty) return null;

  return <String, dynamic>{
    'schema_version': intelligenceSnapshotSchemaVersion,
    'calculated_at_utc': calc.toIso8601String(),
    'as_of_utc': asOf.toIso8601String(),
    'period_start': _ymd(start),
    'period_end': _ymd(end),
    'source_scope': 'client_local_snapshot',
    if (pendingChanges != null) 'pending_changes': pendingChanges,
    if (lastFullSyncUtc != null)
      'last_full_sync_utc': lastFullSyncUtc.toUtc().toIso8601String(),
    if (syncIncomplete != null) 'sync_incomplete': syncIncomplete,
    'results': items,
  };
}
