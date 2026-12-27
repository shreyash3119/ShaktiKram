import 'config_result.dart';
import 'disclosure_registry.dart';
import 'method_registry.dart';
import 'restriction_config.dart';

/// The three configuration files together, with a cross-reference check. Parsing never enables anything:
/// flags and gates are exposed exactly as written.
class IntelligenceConfig {
  const IntelligenceConfig({required this.registry, required this.restrictions, required this.disclosures});

  final MethodRegistry registry;
  final RestrictionConfig restrictions;
  final DisclosureRegistry disclosures;

  /// Human-readable problems: registry disclosure ids missing from the disclosure registry, gate ids missing from
  /// the restriction config, and outputs skipped while parsing. Empty means consistent. Never throws.
  List<String> crossReferenceProblems() {
    final problems = <String>[];
    for (final s in registry.skipped) {
      problems.add('skipped output #${s.index} (${s.outputId ?? 'no id'}): ${s.reason}');
    }
    for (final o in registry.outputs) {
      for (final d in o.disclosureIds) {
        if (!disclosures.contains(d)) problems.add('${o.key}: unknown disclosure id $d');
      }
      for (final g in o.gateIds) {
        if (restrictions.gate(g) == null) problems.add('${o.key}: unknown gate id $g');
      }
    }
    return problems;
  }

  static ConfigResult<IntelligenceConfig> parse({
    required String registryJson,
    required String restrictionsJson,
    required String disclosuresJson,
  }) {
    final registry = MethodRegistry.parse(registryJson);
    if (!registry.ok) return ConfigResult<IntelligenceConfig>.failure(registry.error!);
    final restrictions = RestrictionConfig.parse(restrictionsJson);
    if (!restrictions.ok) return ConfigResult<IntelligenceConfig>.failure(restrictions.error!);
    final disclosures = DisclosureRegistry.parse(disclosuresJson);
    if (!disclosures.ok) return ConfigResult<IntelligenceConfig>.failure(disclosures.error!);
    return ConfigResult<IntelligenceConfig>.success(IntelligenceConfig(
      registry: registry.value!,
      restrictions: restrictions.value!,
      disclosures: disclosures.value!,
    ));
  }
}
