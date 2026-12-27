/// Independent controlled-rollout switches for each Intelligence output family.
///
/// Every production-facing switch defaults strictly to `false` until IT-12
/// consolidated verification passes and the owner authorizes family activation.
/// A switch can NEVER override scientific eligibility, licence permission, or
/// independent engine `DeploymentFlags`.
class IntelligenceFeatureFlags {
  const IntelligenceFeatureFlags({
    this.shadowModeEnabled = false,
    this.m1StrengthAnalytics = false,
    this.m2DescriptiveWellness = false,
    this.m3ExposureAnalytics = false,
    this.m3Recommendations = false,
    this.m4BodyMetrics = false,
    this.m4RfmEstimates = false,
  });

  /// Fail-safe production default: all families inactive, shadow mode off.
  static const IntelligenceFeatureFlags allInactive =
      IntelligenceFeatureFlags();

  /// Computes eligible Intelligence outputs alongside legacy UI without
  /// replacing visible legacy outputs.
  final bool shadowModeEnabled;

  /// M1 deterministic strength analytics (`f01`-`f11`; `f14`/`O3` always stay disabled).
  final bool m1StrengthAnalytics;

  /// M2 descriptive-only check-in summary (`b1_b2_recovery_baselines` always stays disabled).
  final bool m2DescriptiveWellness;

  /// M3 descriptive exposure/coverage/sufficiency (`m01`, `m02`, `m05`-`m08`, `m13`, `m14`).
  final bool m3ExposureAnalytics;

  /// M3 recommendation-eligible `R5` pathway (also gated by `D-F06` and registry flags).
  final bool m3Recommendations;

  /// M4 deterministic anthropometrics (`BMI`, `WHtR`, descriptive weight trends).
  final bool m4BodyMetrics;

  /// M4 restricted recalibrated RFM estimate + derived FM/FFM (requires artifact & disclosures).
  final bool m4RfmEstimates;

  /// Returns true when the family switch governing `(modelId, outputId)` is enabled.
  /// Note: switching on still does NOT bypass engine `deploymentFlags` or scientific gates.
  bool isFamilyEnabled(String modelId, String outputId) {
    switch (modelId) {
      case 'm1':
        if (outputId == 'f14_plateau_and_o3_hgbt') return false;
        return m1StrengthAnalytics;
      case 'm2':
        if (outputId == 'b1_b2_recovery_baselines') return false;
        return m2DescriptiveWellness;
      case 'm3':
        if (outputId == 'r1_r6_muscle_rules') return m3Recommendations;
        return m3ExposureAnalytics;
      case 'm4':
        if (outputId == 'rfm_recal_bf_fm_ffm') return m4RfmEstimates;
        return m4BodyMetrics;
      default:
        return false;
    }
  }

  /// True when any user-facing switch is enabled for [modelId].
  bool anyEnabledForModel(String modelId) {
    switch (modelId) {
      case 'm1':
        return m1StrengthAnalytics;
      case 'm2':
        return m2DescriptiveWellness;
      case 'm3':
        return m3ExposureAnalytics || m3Recommendations;
      case 'm4':
        return m4BodyMetrics || m4RfmEstimates;
      default:
        return false;
    }
  }

  Map<String, bool> toJson() => <String, bool>{
        'shadowModeEnabled': shadowModeEnabled,
        'm1StrengthAnalytics': m1StrengthAnalytics,
        'm2DescriptiveWellness': m2DescriptiveWellness,
        'm3ExposureAnalytics': m3ExposureAnalytics,
        'm3Recommendations': m3Recommendations,
        'm4BodyMetrics': m4BodyMetrics,
        'm4RfmEstimates': m4RfmEstimates,
      };

  /// Fail-closed decoder: missing, unknown, or non-boolean values resolve to `false`.
  static IntelligenceFeatureFlags fromJsonMap(Map<String, Object?>? map) {
    if (map == null) return allInactive;
    bool flag(String key) => map[key] == true;
    return IntelligenceFeatureFlags(
      shadowModeEnabled: flag('shadowModeEnabled'),
      m1StrengthAnalytics: flag('m1StrengthAnalytics'),
      m2DescriptiveWellness: flag('m2DescriptiveWellness'),
      m3ExposureAnalytics: flag('m3ExposureAnalytics'),
      m3Recommendations: flag('m3Recommendations'),
      m4BodyMetrics: flag('m4BodyMetrics'),
      m4RfmEstimates: flag('m4RfmEstimates'),
    );
  }

  IntelligenceFeatureFlags copyWith({
    bool? shadowModeEnabled,
    bool? m1StrengthAnalytics,
    bool? m2DescriptiveWellness,
    bool? m3ExposureAnalytics,
    bool? m3Recommendations,
    bool? m4BodyMetrics,
    bool? m4RfmEstimates,
  }) =>
      IntelligenceFeatureFlags(
        shadowModeEnabled: shadowModeEnabled ?? this.shadowModeEnabled,
        m1StrengthAnalytics: m1StrengthAnalytics ?? this.m1StrengthAnalytics,
        m2DescriptiveWellness:
            m2DescriptiveWellness ?? this.m2DescriptiveWellness,
        m3ExposureAnalytics: m3ExposureAnalytics ?? this.m3ExposureAnalytics,
        m3Recommendations: m3Recommendations ?? this.m3Recommendations,
        m4BodyMetrics: m4BodyMetrics ?? this.m4BodyMetrics,
        m4RfmEstimates: m4RfmEstimates ?? this.m4RfmEstimates,
      );
}
