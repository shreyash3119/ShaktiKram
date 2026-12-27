import '../engine/common/analytic_enums.dart';
import '../engine/common/analytic_result.dart';
import '../engine/config/gate_resolution.dart';
import '../engine/config/restriction_config.dart';
import 'intelligence_feature_flags.dart';

/// Screens requesting tailored Intelligence observations.
enum IntelligenceScreen {
  home,
  progressOverview,
  progressStrength,
  progressBody,
  progressMuscles,
  progressGoals,
  training,
  lifestyle,
  reports,
}

/// Fixed deterministic priority hierarchy (never collapsed into a numeric score):
/// 1. Injury / restriction context
/// 2. Data sufficiency limitations
/// 3. Scientific & deployment restrictions
/// 4. Eligible analytical observations
enum ObservationPriority {
  injuryRestriction(1),
  dataSufficiency(2),
  scientificRestriction(3),
  observation(4);

  const ObservationPriority(this.rank);
  final int rank;
}

/// One resolved scientific disclosure note safe to show to the owner.
class ResolvedDisclosure {
  const ResolvedDisclosure({
    required this.id,
    required this.text,
    required this.isKnown,
  });

  final String id;
  final String text;
  final bool isKnown;
}

/// Immutable, closed-template observation produced by [IntelligenceComposer].
class ComposedObservation {
  const ComposedObservation({
    required this.id,
    required this.modelId,
    required this.outputId,
    required this.priority,
    required this.availabilityStatus,
    required this.outputClass,
    required this.scientificEligibility,
    required this.deploymentFlags,
    required this.recommendationEligible,
    required this.title,
    required this.body,
    required this.reasonCodes,
    required this.restrictionCodes,
    required this.disclosures,
    required this.calculatedAtUtc,
    this.observationTimestamp,
    this.historyWindow,
    this.inputsHash,
    this.methodVersion,
    this.configVersion,
    this.pendingChanges,
    this.lastFullSync,
    this.syncIncomplete,
  });

  final String id;
  final String modelId;
  final String outputId;
  final ObservationPriority priority;
  final AvailabilityStatus availabilityStatus;
  final OutputClass outputClass;
  final ScientificEligibility scientificEligibility;
  final DeploymentFlags deploymentFlags;
  final bool recommendationEligible;
  final String title;
  final String body;
  final List<String> reasonCodes;
  final List<String> restrictionCodes;
  final List<ResolvedDisclosure> disclosures;
  final DateTime calculatedAtUtc;
  final DateTime? observationTimestamp;
  final String? historyWindow;
  final String? inputsHash;
  final String? methodVersion;
  final String? configVersion;
  final int? pendingChanges;
  final DateTime? lastFullSync;
  final bool? syncIncomplete;
}

/// Pure Dart closed-template composer over [AnalyticResult] envelopes.
///
/// Performs zero scientific modeling, zero LLM/generative calls, zero Flutter
/// imports, and zero mutation of legacy analytics.
class IntelligenceComposer {
  const IntelligenceComposer();

  static const String _genericDisclosureText = 'Details unavailable.';
  static const String _groupedAliasOutputId =
      'f07_volume_f08_intensity_f09_freq';

  /// Models required lazily for a given [screen].
  static Set<String> modelsForScreen(IntelligenceScreen screen) {
    switch (screen) {
      case IntelligenceScreen.home:
        return const <String>{'m1', 'm2', 'm3', 'm4'};
      case IntelligenceScreen.progressOverview:
        return const <String>{'m1', 'm3', 'm4'};
      case IntelligenceScreen.progressStrength:
        return const <String>{'m1'};
      case IntelligenceScreen.progressBody:
      case IntelligenceScreen.progressGoals:
        return const <String>{'m4'};
      case IntelligenceScreen.progressMuscles:
        return const <String>{'m3'};
      case IntelligenceScreen.training:
        return const <String>{'m1', 'm3'};
      case IntelligenceScreen.lifestyle:
        return const <String>{'m2'};
      case IntelligenceScreen.reports:
        return const <String>{'m1', 'm2', 'm3', 'm4'};
    }
  }

  /// Resolves disclosure IDs safely; unknown IDs never throw.
  static List<ResolvedDisclosure> resolveDisclosures(
    List<String> ids,
    String? Function(String id) lookup,
  ) {
    final seen = <String>{};
    final out = <ResolvedDisclosure>[];
    for (final id in ids) {
      if (!seen.add(id)) continue;
      final text = lookup(id);
      if (text == null || text.isEmpty) {
        out.add(
          ResolvedDisclosure(
            id: id,
            text: _genericDisclosureText,
            isKnown: false,
          ),
        );
      } else {
        out.add(ResolvedDisclosure(id: id, text: text, isKnown: true));
      }
    }
    return out;
  }

  /// Composes deduplicated, priority-ordered observations for [screen].
  ///
  /// Preserves independent `deploymentFlags` and never allows feature switches
  /// to override scientific eligibility, licence gates, or recommendation limits.
  List<ComposedObservation> compose({
    required IntelligenceScreen screen,
    required Iterable<AnalyticResult> results,
    required IntelligenceFeatureFlags flags,
    required String? Function(String id) disclosureLookup,
    RestrictionConfig? restrictions,
    Map<String, List<String>>? outputGateIds,
    String subject = 'owner',
    bool includeShadowDisabled = false,
  }) {
    final allowedModels = modelsForScreen(screen);
    final resultList = results
        .where((r) => allowedModels.contains(r.modelId))
        .toList(growable: false);

    // Avoid duplicating observations when both the grouped compatibility alias
    // and explicit f07/f08/f09 outputs are present.
    final hasExplicitGroupedMembers = resultList.any(
      (r) =>
          r.modelId == 'm1' &&
          (r.outputId == 'f07_session_volume_load_kg' ||
              r.outputId == 'f08_relative_intensity' ||
              r.outputId == 'f09_exposure_frequency'),
    );

    final dedupe = <String>{};
    final out = <ComposedObservation>[];

    for (final r in resultList) {
      if (r.modelId == 'm1' &&
          r.outputId == _groupedAliasOutputId &&
          hasExplicitGroupedMembers) {
        continue;
      }

      final switchOn = flags.isFamilyEnabled(r.modelId, r.outputId);
      if (!switchOn && !includeShadowDisabled) continue;

      // Failure isolation: never throw on malformed or unexpected envelopes.
      final rawGates = outputGateIds?['${r.modelId}/${r.outputId}'];
      final gateResolution = (restrictions != null && rawGates != null)
          ? resolveOutputGates(rawGates, restrictions)
          : null;
      final built = _buildObservation(
        result: r,
        subject: subject,
        disclosureLookup: disclosureLookup,
        gateResolution: gateResolution,
      );
      if (built == null) continue;
      if (!dedupe.add(built.id)) continue;
      out.add(built);
    }

    out.sort((a, b) {
      final byPriority = a.priority.rank.compareTo(b.priority.rank);
      if (byPriority != 0) return byPriority;
      final byModel = a.modelId.compareTo(b.modelId);
      if (byModel != 0) return byModel;
      final byOutput = a.outputId.compareTo(b.outputId);
      return byOutput != 0 ? byOutput : a.id.compareTo(b.id);
    });
    return out;
  }

  ComposedObservation? _buildObservation({
    required AnalyticResult result,
    required String subject,
    required String? Function(String id) disclosureLookup,
    GateResolutionResult? gateResolution,
  }) {
    final id = '${result.modelId}|${result.outputId}|$subject';
    final disclosures = resolveDisclosures(result.disclosureIds, disclosureLookup);

    // Enforce independent deployment/licence gates AND fail-closed gate resolution
    // even if a UI switch is turned on. Unknown/unresolved gates NEVER satisfy eligibility.
    final resolvedGatesOk = gateResolution?.canActivate ?? true;
    final gatesPassed = result.deploymentFlags.implemented &&
        result.deploymentFlags.eligible &&
        result.deploymentFlags.licenceOk &&
        resolvedGatesOk;

    final hasInjury = result.reasonCodes.contains('SUPPRESSED_INJURY_GUARD') ||
        result.reasonCodes.contains('R1_INJURY_GUARD');
    final isDisabledOrResearch =
        result.availabilityStatus == AvailabilityStatus.disabled ||
            result.scientificEligibility == ScientificEligibility.researchOnly;
    final isUnavailable =
        result.availabilityStatus == AvailabilityStatus.unavailable;
    final isSufficiencyGap =
        result.availabilityStatus == AvailabilityStatus.insufficient ||
            result.availabilityStatus == AvailabilityStatus.abstained;

    ObservationPriority priority;
    if (hasInjury) {
      priority = ObservationPriority.injuryRestriction;
    } else if (isSufficiencyGap ||
        result.reasonCodes.contains('PARTIAL_MAPPING') ||
        result.reasonCodes.contains('UNMAPPED_EXERCISE') ||
        result.reasonCodes.contains('MISSING_CHECKIN')) {
      priority = ObservationPriority.dataSufficiency;
    } else if (isDisabledOrResearch ||
        isUnavailable ||
        !gatesPassed ||
        result.availabilityStatus == AvailabilityStatus.limited) {
      priority = ObservationPriority.scientificRestriction;
    } else {
      priority = ObservationPriority.observation;
    }

    final copy = _templateFor(result, gatesPassed: gatesPassed);
    if (copy == null) return null;

    // Only scientifically eligible M3 R5 may ever carry recommendationEligible=true,
    // and never while D-F06 keeps eligible/active false.
    final effectiveRecEligible = result.modelId == 'm3' &&
        result.outputId == 'r1_r6_muscle_rules' &&
        gatesPassed &&
        result.deploymentFlags.active &&
        result.recommendationEligible;

    return ComposedObservation(
      id: id,
      modelId: result.modelId,
      outputId: result.outputId,
      priority: priority,
      availabilityStatus: result.availabilityStatus,
      outputClass: result.outputClass,
      scientificEligibility: result.scientificEligibility,
      deploymentFlags: result.deploymentFlags,
      recommendationEligible: effectiveRecEligible,
      title: copy.title,
      body: copy.body,
      reasonCodes: result.reasonCodes,
      restrictionCodes: result.restrictionCodes,
      disclosures: disclosures,
      calculatedAtUtc: result.calculatedAtUtc,
      observationTimestamp: result.observationTimestamp,
      historyWindow: result.historyWindow,
      inputsHash: result.provenance.inputsHash,
      methodVersion: result.methodVersion,
      configVersion: result.configVersion,
      pendingChanges: result.provenance.pendingChanges,
      lastFullSync: result.provenance.lastFullSync,
      syncIncomplete: result.provenance.syncIncomplete,
    );
  }

  ({String title, String body})? _templateFor(
    AnalyticResult r, {
    required bool gatesPassed,
  }) {
    if (r.availabilityStatus == AvailabilityStatus.unavailable) {
      final isChecksum = r.reasonCodes.contains('ARTIFACT_CHECKSUM_MISMATCH');
      return (
        title: _titleFor(r.outputId),
        body: isChecksum
            ? 'Unavailable: parameter file integrity check failed.'
            : 'Unavailable right now. No value substituted.',
      );
    }
    if (r.availabilityStatus == AvailabilityStatus.disabled ||
        r.scientificEligibility == ScientificEligibility.researchOnly) {
      return (
        title: _titleFor(r.outputId),
        body: 'Disabled or research-only. Not active in the app.',
      );
    }
    if (r.reasonCodes.contains('SUPPRESSED_INJURY_GUARD')) {
      return (
        title: 'Injury restriction active',
        body: 'Priority suggestions are suppressed while an injury is recorded.',
      );
    }
    if (r.availabilityStatus == AvailabilityStatus.abstained ||
        r.availabilityStatus == AvailabilityStatus.insufficient) {
      return (
        title: _titleFor(r.outputId),
        body: _missingDataText(r),
      );
    }
    if (!gatesPassed && r.modelId == 'm3') {
      return (
        title: _titleFor(r.outputId),
        body:
            'Descriptive context only. Recommendations remain gated pending semantic mapping review.',
      );
    }

    switch (r.outputId) {
      case 'f01_e1rm_kg':
        final lowConf = r.reasonCodes.contains('REPS_EXCEED_PROVISIONAL_CAP');
        return (
          title: 'Estimated 1RM',
          body: lowConf
              ? 'Formula estimate available. Sets above 10 reps are flagged low confidence.'
              : 'Explicit formula estimate from eligible working sets.',
        );
      case 'f02_session_best_e1rm_kg':
        final v = r.value;
        final text = v is num ? '${v.toStringAsFixed(1)} kg' : 'recorded';
        return (
          title: 'Session-best estimated 1RM',
          body: 'Best working-set formula estimate: $text.',
        );
      case 'f03_f05_f06_f10_personal_records':
        return (
          title: 'Personal record context',
          body: 'Read-only causal PR observation. Stored PR records are unchanged.',
        );
      case 'f04_rel_strength':
        final v = r.value;
        return (
          title: 'Relative strength',
          body: v is num
              ? 'Estimated strength to scale body-mass ratio: ${v.toStringAsFixed(2)}×.'
              : 'Relative strength observation available.',
        );
      case 'f07_session_volume_load_kg':
        final v = r.value;
        return (
          title: 'Session volume load',
          body: v is num
              ? 'Working-set external load: ${v.toStringAsFixed(0)} kg·reps (warm-ups excluded).'
              : 'Working-set external load recorded.',
        );
      case 'f08_relative_intensity':
        return (
          title: 'Relative intensity',
          body: 'Observed working load relative to strictly prior best.',
        );
      case 'f09_exposure_frequency':
        final v = r.value is Map ? r.value as Map<Object?, Object?> : null;
        final e7 = v?['f09_exposures_7d'];
        final e28 = v?['f09_exposures_28d'];
        return (
          title: 'Exercise frequency',
          body: (e7 is int && e28 is int)
              ? 'Observed $e7 session${e7 == 1 ? '' : 's'} in 7d · $e28 in 28d.'
              : 'Observed sessions in trailing 7d/28d windows.',
        );
      case 'f11_theil_sen_trend':
        final v = r.value;
        return (
          title: 'Strength trend (90d)',
          body: v is num
              ? 'Theil–Sen slope: ${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}% / month.'
              : 'Insufficient history for a 90-day trend.',
        );
      case 'checkin_descriptive_summary':
        return (
          title: 'Wellness log summary',
          body: 'Summary of what you logged (1–5 native scale). Not a readiness score.',
        );
      case 'm01_direct_m02_indirect_exposure':
        final partial = r.reasonCodes.contains('PARTIAL_MAPPING');
        return (
          title: 'Direct & indirect exposure',
          body: partial
              ? 'Separate working-set counts with partial mapping coverage.'
              : 'Separate direct and indirect working-set counts.',
        );
      case 'm05_m06_frequency_diversity':
        return (
          title: 'Muscle frequency & variety',
          body: 'Observed distinct sessions and exercises per muscle group.',
        );
      case 'm07_m08_delta_consistency':
        return (
          title: 'Exposure change & consistency',
          body: 'Trailing exposure comparison against logged targets (when set).',
        );
      case 'm13_m14_context_sufficiency':
        final brk = r.reasonCodes.contains('BREAK_CONTEXT_ACTIVE');
        return (
          title: 'Data sufficiency & context',
          body: brk
              ? 'Break context is active; unlogged days are never treated as rest.'
              : 'Coverage and history sufficiency recorded without confidence percentages.',
        );
      case 'r1_r6_muscle_rules':
        final brk = r.reasonCodes.contains('BREAK_CONTEXT_ACTIVE');
        return (
          title: 'Muscle rule observation',
          body: brk
              ? 'Rule observation includes BREAK_CONTEXT_ACTIVE context. No active recommendation.'
              : 'Rule observation recorded. Recommendations remain gated.',
        );
      case 'bmi_whtr_weight_trends':
        final map = r.value is Map ? r.value as Map<Object?, Object?> : null;
        final bmi = map?['bmi'];
        final whtr = map?['whtr'];
        final parts = <String>[
          if (bmi is num) 'BMI ${bmi.toStringAsFixed(1)}',
          if (whtr is num) 'WHtR ${whtr.toStringAsFixed(2)}',
        ];
        return (
          title: 'Body metrics',
          body: parts.isEmpty
              ? 'Deterministic anthropometric summary available.'
              : parts.join(' · '),
        );
      case 'rfm_recal_bf_fm_ffm':
        final map = r.value is Map ? r.value as Map<Object?, Object?> : null;
        final bf = map?['bf_pct_est'];
        return (
          title: 'RFM body-fat estimate',
          body: bf is num
              ? 'Provisional estimate ${bf.toStringAsFixed(1)}% (US DXA calibrated; FFM ≠ skeletal muscle).'
              : 'Provisional RFM formula estimate available.',
        );
      default:
        return (title: _titleFor(r.outputId), body: 'Observation recorded.');
    }
  }

  static String _missingDataText(AnalyticResult r) {
    if (r.reasonCodes.contains('MISSING_SEX')) {
      return 'Abstained: optional sex (M/F) is not set in profile.';
    }
    if (r.reasonCodes.contains('MISSING_WAIST')) {
      return 'Abstained: waist measurement (cm) is required.';
    }
    if (r.reasonCodes.contains('MISSING_HEIGHT')) {
      return 'Abstained: height (cm) is required.';
    }
    if (r.reasonCodes.contains('AGE_OUT_OF_RANGE_18_59')) {
      return 'Abstained: RFM estimate applies only to ages 18–59.';
    }
    if (r.reasonCodes.contains('MISSING_BODY_MASS')) {
      return 'Abstained: a causal bodyweight measurement is required.';
    }
    if (r.reasonCodes.contains('BRZYCKI_UNDEFINED_GE_37')) {
      return 'Abstained: Brzycki formula is undefined at 37 or more reps.';
    }
    if (r.reasonCodes.contains('UNKNOWN_EXERCISE_TYPE')) {
      return 'Abstained: exercise type is not yet explicitly confirmed.';
    }
    if (r.reasonCodes.contains('ZERO_WEIGHT_BODYWEIGHT')) {
      return 'Not applicable to unweighted bodyweight sets (external load only; body mass is never assumed).';
    }
    if (r.reasonCodes.contains('MISSING_CHECKIN')) {
      return 'No eligible prior check-in logged yet.';
    }
    if (r.reasonCodes.contains('INSUFFICIENT_SESSIONS') ||
        r.reasonCodes.contains('INSUFFICIENT_SPAN_DAYS')) {
      return 'More history needed (4+ sessions across 21+ days in 90d window).';
    }
    return 'Not enough eligible data yet. No value substituted.';
  }

  static String _titleFor(String outputId) => switch (outputId) {
        'f01_e1rm_kg' => 'Estimated 1RM',
        'f02_session_best_e1rm_kg' => 'Session-best e1RM',
        'f03_f05_f06_f10_personal_records' => 'Personal records',
        'f04_rel_strength' => 'Relative strength',
        'f07_session_volume_load_kg' => 'Session volume',
        'f08_relative_intensity' => 'Relative intensity',
        'f09_exposure_frequency' => 'Exposure frequency',
        'f11_theil_sen_trend' => 'Strength trend',
        'f14_plateau_and_o3_hgbt' => 'Plateau / forecast',
        'checkin_descriptive_summary' => 'Wellness summary',
        'b1_b2_recovery_baselines' => 'Recovery baselines',
        'm01_direct_m02_indirect_exposure' => 'Muscle exposure',
        'm05_m06_frequency_diversity' => 'Muscle frequency',
        'm07_m08_delta_consistency' => 'Exposure change',
        'm13_m14_context_sufficiency' => 'Data sufficiency',
        'r1_r6_muscle_rules' => 'Muscle rule context',
        'bmi_whtr_weight_trends' => 'Body metrics',
        'rfm_recal_bf_fm_ffm' => 'RFM estimate',
        _ => outputId,
      };
}
