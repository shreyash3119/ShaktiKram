import '../common/json_read.dart';
import 'config_result.dart';

/// One licensing / scientific / data / operational gate. Read-only data: nothing here switches a feature on.
class RestrictionGate {
  const RestrictionGate({
    required this.gateId,
    required this.component,
    required this.type,
    required this.engOk,
    required this.personalActive,
    required this.redistributionOk,
    this.status,
    this.requirement,
  });

  final String gateId;
  final String component;
  final String type;

  /// Engineering may proceed.
  final bool engOk;

  /// Personal-use activation is permitted by this gate.
  final bool personalActive;
  final bool redistributionOk;
  final String? status;
  final String? requirement;

  factory RestrictionGate.fromReader(JsonReader r) => RestrictionGate(
        gateId: r.string('gate_id'),
        component: r.string('component'),
        type: r.string('type'),
        engOk: r.boolean('eng_ok'),
        personalActive: r.boolean('personal_active'),
        redistributionOk: r.boolean('redistribution_ok'),
        status: r.optionalString('status'),
        requirement: r.optionalString('requirement'),
      );
}

class RestrictionConfig {
  RestrictionConfig._(this.schemaVersion, this.policy, List<RestrictionGate> gates)
      : gates = List<RestrictionGate>.unmodifiable(gates);

  final String? schemaVersion;
  final String? policy;
  final List<RestrictionGate> gates;

  RestrictionGate? gate(String gateId) {
    for (final g in gates) {
      if (g.gateId == gateId) return g;
    }
    return null;
  }

  /// Throws [FormatException] for a malformed file or a duplicate gate id.
  factory RestrictionConfig.fromJson(Object? json) {
    final r = JsonReader.root(json, 'restriction_config');
    final list = r.list('gates');
    final gates = <RestrictionGate>[];
    final seen = <String>{};
    for (var i = 0; i < list.length; i++) {
      final gate = RestrictionGate.fromReader(JsonReader.root(list[i], 'restriction_config.gates[$i]'));
      if (!seen.add(gate.gateId)) throw FormatException('restriction_config: duplicate gate ${gate.gateId}');
      gates.add(gate);
    }
    return RestrictionConfig._(r.optionalString('schema_version'), r.optionalString('policy'), gates);
  }

  static ConfigResult<RestrictionConfig> parse(String text) =>
      parseConfigText<RestrictionConfig>('restriction_config', text, RestrictionConfig.fromJson);
}
