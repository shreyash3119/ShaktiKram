import 'analytic_enums.dart';
import 'canonical_json.dart';
import 'json_read.dart';

/// The four independent deployment flags (R2 T02). None implies another; the UI shows a value only when
/// every required flag passes.
class DeploymentFlags {
  const DeploymentFlags({
    required this.implemented,
    required this.eligible,
    required this.licenceOk,
    required this.active,
  });

  /// Everything off.
  static const DeploymentFlags none =
      DeploymentFlags(implemented: false, eligible: false, licenceOk: false, active: false);

  final bool implemented;
  final bool eligible;
  final bool licenceOk;
  final bool active;

  bool get allPass => implemented && eligible && licenceOk && active;

  factory DeploymentFlags.fromReader(JsonReader r) => DeploymentFlags(
        implemented: r.boolean('implemented'),
        eligible: r.boolean('eligible'),
        licenceOk: r.boolean('licence_ok'),
        active: r.boolean('active'),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'implemented': implemented,
        'eligible': eligible,
        'licence_ok': licenceOk,
        'active': active,
      };

  @override
  bool operator ==(Object other) =>
      other is DeploymentFlags &&
      other.implemented == implemented &&
      other.eligible == eligible &&
      other.licenceOk == licenceOk &&
      other.active == active;

  @override
  int get hashCode => Object.hash(implemented, eligible, licenceOk, active);
}

/// Provenance of a result. R2 wire keys: `inputs_hash`, `pending_changes`, `last_full_sync`,
/// `artifact_sha256`. The other keys are additive (see INTERFACES.md) and always emitted.
///
/// `null` means unknown, never "zero" or "complete".
class Provenance {
  Provenance({
    this.inputsHash,
    this.pendingChanges,
    this.lastFullSync,
    this.artifactSha256,
    this.syncIncomplete,
    Map<String, int> sourceCounts = const <String, int>{},
    this.firstObservationDate,
    this.lastObservationDate,
  }) : sourceCounts = Map<String, int>.unmodifiable(sourceCounts);

  /// SHA-256 hex from [computeInputsHash]; null only when no inputs were hashed (for example an artifact failure).
  final String? inputsHash;

  /// Local changes not yet synchronized that were included in the inputs; null = unknown.
  final int? pendingChanges;

  /// UTC time of the last completed full pull; null = never or unknown.
  final DateTime? lastFullSync;

  /// SHA-256 of the artifact the result depends on (for example the RFM parameter file).
  final String? artifactSha256;

  /// True when the local history is known to be incomplete (a pull has not finished); null = unknown.
  final bool? syncIncomplete;

  /// Source entity name to record count used.
  final Map<String, int> sourceCounts;

  /// `yyyy-mm-dd` of the earliest and latest observation used.
  final String? firstObservationDate;
  final String? lastObservationDate;

  /// True when the result includes unsynchronized changes or history known to be incomplete.
  bool get hasPendingOrIncomplete => (pendingChanges ?? 0) > 0 || syncIncomplete == true;

  factory Provenance.fromReader(JsonReader r) {
    final counts = <String, int>{};
    final countsReader = r.optionalObject('source_counts');
    if (countsReader != null) {
      for (final entry in countsReader.map.entries) {
        final v = entry.value;
        if (v is! int) throw FormatException('${r.path}.source_counts.${entry.key}: expected an integer');
        counts[entry.key] = v;
      }
    }
    final lastSyncText = r.optionalString('last_full_sync');
    return Provenance(
      inputsHash: r.optionalString('inputs_hash'),
      pendingChanges: r.optionalInt('pending_changes'),
      lastFullSync: lastSyncText == null ? null : _parseUtc(lastSyncText, '${r.path}.last_full_sync'),
      artifactSha256: r.optionalString('artifact_sha256'),
      syncIncomplete: r.optionalBool('sync_incomplete'),
      sourceCounts: counts,
      firstObservationDate: r.optionalString('first_observation_date'),
      lastObservationDate: r.optionalString('last_observation_date'),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'inputs_hash': inputsHash,
        'pending_changes': pendingChanges,
        'last_full_sync': lastFullSync?.toUtc().toIso8601String(),
        'artifact_sha256': artifactSha256,
        'sync_incomplete': syncIncomplete,
        'source_counts': Map<String, Object?>.of(sourceCounts),
        'first_observation_date': firstObservationDate,
        'last_observation_date': lastObservationDate,
      };
}

DateTime _parseUtc(String text, String path) {
  final parsed = DateTime.tryParse(text);
  if (parsed == null || !parsed.isUtc) {
    throw FormatException('$path: expected an ISO-8601 timestamp with a zone (UTC)', text);
  }
  return parsed;
}

/// True when [value] is JSON-safe: null, bool, finite number, String, or a List/Map(String keys) of such.
bool isJsonSafe(Object? value) {
  if (value == null || value is bool || value is String) return true;
  if (value is num) return value.isFinite;
  if (value is List) return value.every(isJsonSafe);
  if (value is Map) {
    for (final e in value.entries) {
      if (e.key is! String || !isJsonSafe(e.value)) return false;
    }
    return true;
  }
  return false;
}

/// The unified R2 result envelope. Five orthogonal axes are kept in separate fields and never combined:
/// [availabilityStatus], [outputClass], [scientificEligibility], [evidenceTier] + [recommendationEligible],
/// and [deploymentFlags]. There is deliberately no score, confidence or readiness field.
class AnalyticResult {
  AnalyticResult({
    required this.modelId,
    required this.outputId,
    required this.methodId,
    required this.methodVersion,
    required this.configVersion,
    required this.outputClass,
    required this.scientificEligibility,
    required this.availabilityStatus,
    required this.deploymentFlags,
    required this.calculatedAtUtc,
    required this.provenance,
    this.evidenceTier,
    this.recommendationEligible = false,
    this.value,
    this.unit,
    Map<String, Object?>? uncertainty,
    this.historyWindow,
    Map<String, Object?>? dataSufficiency,
    this.observationTimestamp,
    List<String> reasonCodes = const <String>[],
    List<String> restrictionCodes = const <String>[],
    List<String> disclosureIds = const <String>[],
  })  : uncertainty = uncertainty == null ? null : Map<String, Object?>.unmodifiable(uncertainty),
        dataSufficiency = dataSufficiency == null ? null : Map<String, Object?>.unmodifiable(dataSufficiency),
        reasonCodes = List<String>.unmodifiable(reasonCodes),
        restrictionCodes = List<String>.unmodifiable(restrictionCodes),
        disclosureIds = List<String>.unmodifiable(disclosureIds) {
    if (!isJsonSafe(value)) {
      throw ArgumentError.value(value, 'value', 'must be JSON-safe and finite; use AnalyticResult.unavailable');
    }
    if (!isJsonSafe(this.uncertainty) || !isJsonSafe(this.dataSufficiency)) {
      throw ArgumentError('uncertainty and dataSufficiency must be JSON-safe and finite');
    }
  }

  /// A result whose computation failed (checksum, runtime error, non-finite value): `unavailable`, no value.
  factory AnalyticResult.unavailable({
    required String modelId,
    required String outputId,
    required String methodId,
    required String methodVersion,
    required String configVersion,
    required OutputClass outputClass,
    required ScientificEligibility scientificEligibility,
    required DeploymentFlags deploymentFlags,
    required DateTime calculatedAtUtc,
    required Provenance provenance,
    List<String> reasonCodes = const <String>[],
    Map<String, Object?>? dataSufficiency,
    List<String> restrictionCodes = const <String>[],
    List<String> disclosureIds = const <String>[],
  }) =>
      AnalyticResult(
        modelId: modelId,
        outputId: outputId,
        methodId: methodId,
        methodVersion: methodVersion,
        configVersion: configVersion,
        outputClass: outputClass,
        scientificEligibility: scientificEligibility,
        availabilityStatus: AvailabilityStatus.unavailable,
        deploymentFlags: deploymentFlags,
        calculatedAtUtc: calculatedAtUtc,
        provenance: provenance,
        reasonCodes: reasonCodes,
        dataSufficiency: dataSufficiency,
        restrictionCodes: restrictionCodes,
        disclosureIds: disclosureIds,
      );

  final String modelId;
  final String outputId;
  final String methodId;
  final String methodVersion;
  final String configVersion;

  final OutputClass outputClass;
  final ScientificEligibility scientificEligibility;
  final AvailabilityStatus availabilityStatus;

  /// Model-defined tier (for example `OBSERVED` for M3 rules), or null.
  final String? evidenceTier;

  /// Independent of every other axis; false unless a model contract says otherwise.
  final bool recommendationEligible;

  final DeploymentFlags deploymentFlags;

  /// JSON-safe value (number, string, bool, list, map) or null when abstained/disabled/unavailable.
  final Object? value;
  final String? unit;

  /// Model-native uncertainty object (for example `{type: formula_spread, ...}`); never a single score.
  final Map<String, Object?>? uncertainty;

  /// Window label such as `28d`, `4w`, `expanding`; the model defines the vocabulary.
  final String? historyWindow;

  /// Support counts and state (model-defined).
  final Map<String, Object?>? dataSufficiency;

  /// Causal anchor of the observation (UTC), when the model defines one.
  final DateTime? observationTimestamp;

  /// Caller-supplied computation time (UTC). The engine never reads a clock.
  final DateTime calculatedAtUtc;

  final List<String> reasonCodes;
  final List<String> restrictionCodes;
  final List<String> disclosureIds;
  final Provenance provenance;

  /// Lossless JSON with the exact R2 wire names. Optional fields are emitted as explicit nulls.
  Map<String, Object?> toJson() => <String, Object?>{
        'model_id': modelId,
        'output_id': outputId,
        'method_id': methodId,
        'method_version': methodVersion,
        'config_version': configVersion,
        'output_class': outputClass.wire,
        'scientific_eligibility': scientificEligibility.wire,
        'availability_status': availabilityStatus.wire,
        'evidence_tier': evidenceTier,
        'recommendation_eligible': recommendationEligible,
        'deployment_flags': deploymentFlags.toJson(),
        'value': value,
        'unit': unit,
        'uncertainty': uncertainty,
        'history_window': historyWindow,
        'data_sufficiency': dataSufficiency,
        'observation_timestamp': observationTimestamp?.toUtc().toIso8601String(),
        'calculated_at_utc': calculatedAtUtc.toUtc().toIso8601String(),
        'reason_codes': List<String>.of(reasonCodes),
        'restriction_codes': List<String>.of(restrictionCodes),
        'disclosure_ids': List<String>.of(disclosureIds),
        'provenance': provenance.toJson(),
      };

  /// Strict parse. Missing required fields or unsupported enum values throw [FormatException].
  /// Unknown extra keys are ignored (forward compatibility) and are not preserved.
  factory AnalyticResult.fromJson(Object? json) {
    final r = JsonReader.root(json, 'analytic_result');
    final observed = r.optionalString('observation_timestamp');
    final uncertainty = r.optionalObject('uncertainty');
    final sufficiency = r.optionalObject('data_sufficiency');
    return AnalyticResult(
      modelId: r.string('model_id'),
      outputId: r.string('output_id'),
      methodId: r.string('method_id'),
      methodVersion: r.string('method_version'),
      configVersion: r.string('config_version'),
      outputClass: OutputClass.parse(r.string('output_class')),
      scientificEligibility: ScientificEligibility.parse(r.string('scientific_eligibility')),
      availabilityStatus: AvailabilityStatus.parse(r.string('availability_status')),
      evidenceTier: r.optionalString('evidence_tier'),
      recommendationEligible: r.boolean('recommendation_eligible'),
      deploymentFlags: DeploymentFlags.fromReader(r.object('deployment_flags')),
      value: r.raw('value'),
      unit: r.optionalString('unit'),
      uncertainty: uncertainty?.map,
      historyWindow: r.optionalString('history_window'),
      dataSufficiency: sufficiency?.map,
      observationTimestamp: observed == null ? null : _parseUtc(observed, 'analytic_result.observation_timestamp'),
      calculatedAtUtc: _parseUtc(r.string('calculated_at_utc'), 'analytic_result.calculated_at_utc'),
      reasonCodes: r.stringList('reason_codes', required: true),
      restrictionCodes: r.stringList('restriction_codes', required: true),
      disclosureIds: r.stringList('disclosure_ids', required: true),
      provenance: Provenance.fromReader(r.object('provenance')),
    );
  }
}
