import '../common/analytic_enums.dart';
import '../common/analytic_result.dart';
import '../common/json_read.dart';
import 'config_result.dart';

/// One registered output (a `method_registry` entry). Identifiers are strings, so additional outputs need no code
/// change. Deployment flags are copied verbatim and never altered.
class RegistryOutput {
  RegistryOutput._({
    required this.modelId,
    required this.outputId,
    required this.methodId,
    required this.methodVersion,
    required this.configId,
    required this.configVersion,
    required this.outputClass,
    required this.scientificEligibility,
    required List<AvailabilityStatus> allowedAvailability,
    required this.evidenceTier,
    required this.recommendationEligible,
    required List<String> reasonCodes,
    required List<String> restrictionCodes,
    required List<String> disclosureIds,
    required List<String> gateIds,
    required List<String> groupedAliasFor,
    required this.uncertainty,
    required this.deploymentFlags,
    required Map<String, Object?> raw,
  })  : allowedAvailability = List<AvailabilityStatus>.unmodifiable(allowedAvailability),
        reasonCodes = List<String>.unmodifiable(reasonCodes),
        restrictionCodes = List<String>.unmodifiable(restrictionCodes),
        disclosureIds = List<String>.unmodifiable(disclosureIds),
        gateIds = List<String>.unmodifiable(gateIds),
        groupedAliasFor = List<String>.unmodifiable(groupedAliasFor),
        raw = Map<String, Object?>.unmodifiable(raw);

  /// Explicit outputs grouped by this compatibility entry, in registry order.
  final List<String> groupedAliasFor;
  final String modelId;
  final String outputId;
  final String methodId;
  final String methodVersion;
  final String configId;
  final String configVersion;
  final OutputClass outputClass;
  final ScientificEligibility scientificEligibility;
  final List<AvailabilityStatus> allowedAvailability;
  final String? evidenceTier;
  final bool recommendationEligible;
  final List<String> reasonCodes;
  final List<String> restrictionCodes;
  final List<String> disclosureIds;
  final List<String> gateIds;
  final Map<String, Object?>? uncertainty;
  final DeploymentFlags deploymentFlags;

  /// The whole registry entry as decoded (inputs, sufficiency, formula validity, ...), for model engines that need
  /// model-specific settings. Treat as read-only.
  final Map<String, Object?> raw;

  String get key => '$modelId/$outputId';

  bool allows(AvailabilityStatus status) => allowedAvailability.contains(status);

  /// Throws [FormatException] for a malformed entry or an enum value this build does not know.
  factory RegistryOutput.fromReader(JsonReader r) {
    final allowed = <AvailabilityStatus>[];
    for (final wire in r.stringList('allowed_availability_states', required: true)) {
      allowed.add(AvailabilityStatus.parse(wire, field: '${r.path}.allowed_availability_states'));
    }
    final unc = r.optionalObject('uncertainty');
    return RegistryOutput._(
      modelId: r.string('model_id'),
      outputId: r.string('output_id'),
      methodId: r.string('method_id'),
      methodVersion: r.string('method_version'),
      configId: r.string('config_id'),
      configVersion: r.string('config_version'),
      outputClass: OutputClass.parse(r.string('output_class'), field: '${r.path}.output_class'),
      scientificEligibility:
          ScientificEligibility.parse(r.string('scientific_eligibility'), field: '${r.path}.scientific_eligibility'),
      allowedAvailability: allowed,
      evidenceTier: r.optionalString('evidence_tier'),
      recommendationEligible: r.boolean('recommendation_eligible'),
      reasonCodes: r.stringList('reason_codes'),
      restrictionCodes: r.stringList('restriction_codes'),
      disclosureIds: r.stringList('disclosure_ids'),
      gateIds: r.stringList('gate_ids'),
      groupedAliasFor: r.optionalObject('inputs')?.stringList('grouped_alias_for') ?? const <String>[],
      uncertainty: unc?.map,
      deploymentFlags: DeploymentFlags.fromReader(r.object('deployment_flags')),
      raw: r.map,
    );
  }

  /// A result pre-filled from this entry (identifiers, versions, class, eligibility, flags, evidence tier,
  /// recommendation eligibility, restriction codes, default disclosure ids). The engine supplies the outcome. This
  /// does not check [allows]; engines should call it first.
  AnalyticResult newResult({
    required AvailabilityStatus availability,
    required DateTime calculatedAtUtc,
    required Provenance provenance,
    Object? value,
    String? unit,
    Map<String, Object?>? uncertaintyOverride,
    String? historyWindow,
    Map<String, Object?>? dataSufficiency,
    DateTime? observationTimestamp,
    List<String> reasonCodesOut = const <String>[],
    List<String>? disclosureIdsOut,
  }) =>
      AnalyticResult(
        modelId: modelId,
        outputId: outputId,
        methodId: methodId,
        methodVersion: methodVersion,
        configVersion: configVersion,
        outputClass: outputClass,
        scientificEligibility: scientificEligibility,
        availabilityStatus: availability,
        evidenceTier: evidenceTier,
        recommendationEligible: recommendationEligible,
        deploymentFlags: deploymentFlags,
        value: value,
        unit: unit,
        uncertainty: uncertaintyOverride ?? uncertainty,
        historyWindow: historyWindow,
        dataSufficiency: dataSufficiency,
        observationTimestamp: observationTimestamp,
        calculatedAtUtc: calculatedAtUtc,
        reasonCodes: reasonCodesOut,
        restrictionCodes: restrictionCodes,
        disclosureIds: disclosureIdsOut ?? disclosureIds,
        provenance: provenance,
      );
}

/// An output entry that could not be used (unknown enum value, missing field). The rest of the registry still loads.
class SkippedOutput {
  const SkippedOutput({required this.index, required this.outputId, required this.reason});

  final int index;
  final String? outputId;
  final String reason;
}

class MethodRegistry {
  MethodRegistry._(this.schemaVersion, this.contractAuthority, this.generatedAtUtc, List<RegistryOutput> outputs,
      List<SkippedOutput> skipped)
      : outputs = List<RegistryOutput>.unmodifiable(outputs),
        skipped = List<SkippedOutput>.unmodifiable(skipped);

  /// Accepted schema family. A different major version is rejected as unsupported.
  static const String supportedSchemaPrefix = 'skx_method_registry_v1.';

  final String schemaVersion;
  final String? contractAuthority;
  final String? generatedAtUtc;
  final List<RegistryOutput> outputs;
  final List<SkippedOutput> skipped;

  RegistryOutput? find(String modelId, String outputId) {
    for (final o in outputs) {
      if (o.modelId == modelId && o.outputId == outputId) return o;
    }
    return null;
  }

  Iterable<RegistryOutput> forModel(String modelId) => outputs.where((o) => o.modelId == modelId);

  /// Throws [FormatException] for a malformed file, an unsupported schema version, or a duplicate (model, output).
  /// Only legacy v1.0 allows partial loading with explicit [skipped] diagnostics.
  factory MethodRegistry.fromJson(Object? json) {
    final r = JsonReader.root(json, 'method_registry');
    final schema = r.string('schema_version');
    if (!schema.startsWith(supportedSchemaPrefix)) {
      throw FormatException('method_registry.schema_version: unsupported', schema);
    }
    final list = r.list('outputs');
    final outputs = <RegistryOutput>[];
    final skipped = <SkippedOutput>[];
    final keys = <String>{};
    for (var i = 0; i < list.length; i++) {
      String? id;
      try {
        final entry = JsonReader.root(list[i], 'method_registry.outputs[$i]');
        id = entry.optionalString('output_id');
        final output = RegistryOutput.fromReader(entry);
        if (!keys.add(output.key)) {
          throw FormatException('method_registry: duplicate output ${output.key}');
        }
        outputs.add(output);
      } on FormatException catch (e) {
        if (schema != 'skx_method_registry_v1.0' || e.message.startsWith('method_registry: duplicate')) rethrow;
        skipped.add(SkippedOutput(index: i, outputId: id, reason: e.message));
      }
    }
    return MethodRegistry._(
      schema,
      r.optionalString('contract_authority'),
      r.optionalString('generated_at_utc'),
      outputs,
      skipped,
    );
  }

  static ConfigResult<MethodRegistry> parse(String text) =>
      parseConfigText<MethodRegistry>('method_registry', text, MethodRegistry.fromJson);
}
