import 'restriction_config.dart';

/// Explicit, documented identifier compatibility map reconciling naming
/// differences between `method_registry_v1.0.json` (`skx_method_registry_v1.1`)
/// and `restriction_config_v1.0.json` (`skx_restriction_and_gate_register_v1.0`)
/// without modifying the frozen IT-02 v1.1 scientific package.
///
/// Every mapping preserves or tightens restriction semantics (for example,
/// `D-E14` expands to BOTH `D-E14_PMDATA` and `D-E14_SOCCERMON`).
const Map<String, List<String>> registryToCanonicalGateAliases =
    <String, List<String>>{
      'M1-014': <String>['M1-014/M1-002'],
      'M1-002': <String>['M1-014/M1-002'],
      'D-E14': <String>['D-E14_PMDATA', 'D-E14_SOCCERMON'],
      'D-F09_FUTURE_REDESIGN': <String>['D-F09_REDESIGN'],
      'D-F06_SEMANTIC_AUDIT': <String>['D-F06_AUDIT'],
      'M4-032': <String>['M4-032/M4-033'],
      'M4-033': <String>['M4-032/M4-033'],
      'D-F08_REAL_SEX_WAIST': <String>['D-F08_REAL_INPUTS'],
    };

/// Informational owner-decision references carried in `gate_ids` that are
/// not deployment-blocking rows inside `restriction_config_v1.0.json`.
const Set<String> knownOwnerDecisionRefs = <String>{
  'OD-08_HEIGHT_CONFIRMED_174CM',
};

/// Result of resolving an output's raw `gate_ids` against [RestrictionConfig].
///
/// Semantics are strictly **fail-closed**: any unknown/unresolved gate id,
/// or any resolved gate where `engOk == false` or `personalActive == false`,
/// forces [canActivate] to `false`.
class GateResolutionResult {
  GateResolutionResult({
    required List<RestrictionGate> resolvedGates,
    required List<String> unresolvedGateIds,
    required List<String> ownerDecisionRefs,
    required this.canActivate,
  })  : resolvedGates = List<RestrictionGate>.unmodifiable(resolvedGates),
        unresolvedGateIds = List<String>.unmodifiable(unresolvedGateIds),
        ownerDecisionRefs = List<String>.unmodifiable(ownerDecisionRefs);

  final List<RestrictionGate> resolvedGates;
  final List<String> unresolvedGateIds;
  final List<String> ownerDecisionRefs;

  /// True ONLY when zero unresolved gate IDs exist AND every resolved gate
  /// permits both engineering (`engOk`) and personal activation (`personalActive`).
  final bool canActivate;
}

/// Fail-closed resolver mapping registry `gate_ids` to [RestrictionConfig] rows.
GateResolutionResult resolveOutputGates(
  Iterable<String> rawGateIds,
  RestrictionConfig restrictions,
) {
  final resolved = <RestrictionGate>[];
  final seenGateIds = <String>{};
  final unresolved = <String>[];
  final ownerRefs = <String>[];

  for (final rawId in rawGateIds) {
    final direct = restrictions.gate(rawId);
    if (direct != null) {
      if (seenGateIds.add(direct.gateId)) resolved.add(direct);
      continue;
    }

    final aliases = registryToCanonicalGateAliases[rawId];
    if (aliases != null && aliases.isNotEmpty) {
      var allFound = true;
      for (final canonicalId in aliases) {
        final gate = restrictions.gate(canonicalId);
        if (gate == null) {
          allFound = false;
        } else if (seenGateIds.add(gate.gateId)) {
          resolved.add(gate);
        }
      }
      if (!allFound) unresolved.add(rawId);
      continue;
    }

    if (knownOwnerDecisionRefs.contains(rawId)) {
      ownerRefs.add(rawId);
      continue;
    }

    // Unknown or malformed gate ID: ALWAYS fail closed.
    unresolved.add(rawId);
  }

  final gatesAllowActivation = unresolved.isEmpty &&
      resolved.every((g) => g.engOk && g.personalActive);

  return GateResolutionResult(
    resolvedGates: resolved,
    unresolvedGateIds: unresolved,
    ownerDecisionRefs: ownerRefs,
    canActivate: gatesAllowActivation,
  );
}
