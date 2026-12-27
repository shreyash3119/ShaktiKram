// Closed enumerations of the R2 `AnalyticResult` envelope. Wire values are the exact R2 strings.
// Output ids, method ids and reason codes are plain strings (registry data), never enums, so new
// registry outputs need no change here.

enum AvailabilityStatus {
  available('available'),
  limited('limited'),
  insufficient('insufficient'),
  abstained('abstained'),
  disabled('disabled'),
  unavailable('unavailable');

  const AvailabilityStatus(this.wire);
  final String wire;

  static AvailabilityStatus? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }

  static AvailabilityStatus parse(String? wire, {String field = 'availability_status'}) =>
      tryParse(wire) ?? (throw FormatException('$field: unsupported value', wire));
}

enum OutputClass {
  measured('measured'),
  deterministicCalc('deterministic_calc'),
  statisticalBaseline('statistical_baseline'),
  formulaEstimate('formula_estimate'),
  ruleObservation('rule_observation'),
  researchPrediction('research_prediction');

  const OutputClass(this.wire);
  final String wire;

  static OutputClass? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }

  static OutputClass parse(String? wire, {String field = 'output_class'}) =>
      tryParse(wire) ?? (throw FormatException('$field: unsupported value', wire));
}

enum ScientificEligibility {
  personalDeterministic('personal_deterministic'),
  personalProvisionalRestricted('personal_provisional_restricted'),
  personalBaseline('personal_baseline'),
  descriptiveOnly('descriptive_only'),
  researchOnly('research_only');

  const ScientificEligibility(this.wire);
  final String wire;

  static ScientificEligibility? tryParse(String? wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }

  static ScientificEligibility parse(String? wire, {String field = 'scientific_eligibility'}) =>
      tryParse(wire) ?? (throw FormatException('$field: unsupported value', wire));
}
