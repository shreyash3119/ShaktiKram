import '../common/numeric.dart';
import 'm3_exposure.dart';
import 'm3_types.dart';

class M3RuleEvaluation {
  const M3RuleEvaluation({
    required this.regionId,
    required this.primaryRuleId,
    required this.rulePriorityRank,
    required this.overallStatus,
    required this.evidenceTier,
    required this.dataQualityPassed,
    required this.history4wPassed,
    required this.recommendationEligible,
    required this.m01LatestDirectSets,
    required this.m02LatestIndirectSets,
    required this.m014wDirectMean,
    required this.m024wIndirectMean,
    required this.m10Status,
    required this.m10ShortfallSets,
    required this.m11Status,
    required this.withinUserM01Rank,
    required this.withinUserRankTied,
    required this.injuryContextStatus,
    required this.triggeredRules,
    required this.suppressedRules,
    required this.reasonCodes,
    required this.explanationText,
    required this.prohibitedClaimCheck,
  });

  final String regionId;
  final String primaryRuleId;
  final int rulePriorityRank;
  final String overallStatus;
  final String evidenceTier;
  final bool dataQualityPassed;
  final bool history4wPassed;
  final bool recommendationEligible;
  final int m01LatestDirectSets;
  final int m02LatestIndirectSets;
  final double m014wDirectMean;
  final double m024wIndirectMean;
  final String m10Status;
  final double? m10ShortfallSets;
  final String m11Status;
  final int? withinUserM01Rank;
  final bool withinUserRankTied;
  final String injuryContextStatus;
  final List<String> triggeredRules;
  final List<String> suppressedRules;
  final List<String> reasonCodes;
  final String explanationText;
  final bool prohibitedClaimCheck;

  Map<String, Object?> toJson() => <String, Object?>{
        'region_id': regionId,
        'primary_rule_id': primaryRuleId,
        'rule_priority_rank': rulePriorityRank,
        'overall_status': overallStatus,
        'evidence_tier': evidenceTier,
        'data_quality_passed': dataQualityPassed,
        'history_4w_passed': history4wPassed,
        'recommendation_eligible': recommendationEligible,
        'm01_latest_direct_sets': m01LatestDirectSets,
        'm02_latest_indirect_sets': m02LatestIndirectSets,
        'm01_4w_direct_mean': m014wDirectMean,
        'm02_4w_indirect_mean': m024wIndirectMean,
        'm10_status': m10Status,
        'm10_shortfall_sets': m10ShortfallSets,
        'm11_status': m11Status,
        'within_user_m01_rank': withinUserM01Rank,
        'within_user_rank_tied': withinUserRankTied,
        'injury_context_status': injuryContextStatus,
        'triggered_rules': triggeredRules,
        'suppressed_rules': suppressedRules,
        'reason_codes': reasonCodes,
        'explanation_text': explanationText,
        'prohibited_claim_check': prohibitedClaimCheck,
      };
}

/// Evaluates exact `engineer_model3_rules.py` precedence rules.
///
/// `primary_rule_id` selects `R1 -> R2 -> R4 -> R5 -> R6`.
/// `R3_INTERRUPTION_CONTEXT` annotates `reason_codes` with
/// `BREAK_CONTEXT_ACTIVE` and/or `UNLOGGED_GAP_OBSERVED` independently.
List<M3RuleEvaluation> evaluateModel3Rules({
  required List<M3WeeklyStimulus> weeklyStimulus,
  required List<M3HistorySummary> historySummaries,
  M3Config config = const M3Config(),
  bool interruptionEventsSupplied = false,
}) {
  final weeklyByRegion = <String, List<M3WeeklyStimulus>>{};
  for (final w in weeklyStimulus) {
    (weeklyByRegion[w.regionId] ??= <M3WeeklyStimulus>[]).add(w);
  }
  for (final list in weeklyByRegion.values) {
    list.sort((a, b) => a.isoWeek.compareTo(b.isoWeek));
  }

  // Pre-compute deterministic within-user M01 ranking (ascending: 1 = lowest).
  final enriched = <({
    M3HistorySummary h,
    List<M3WeeklyStimulus> nonBreakWks,
    double m014wMean,
    double m024wMean,
    int m01Latest,
    int m02Latest,
  })>[];
  final rankCandidates = <({double m01, double m02, String reg})>[];

  for (final h in historySummaries) {
    final wks = weeklyByRegion[h.regionId] ?? const <M3WeeklyStimulus>[];
    final nonBreak = wks.where((w) => !w.breakOverlapFlag).toList();
    final recent4 = nonBreak.length > 4
        ? nonBreak.sublist(nonBreak.length - 4)
        : nonBreak;
    final m01Mean = recent4.isEmpty
        ? 0.0
        : recent4.fold<int>(0, (s, w) => s + w.m01DirectWorkingSets) /
            recent4.length;
    final m02Mean = recent4.isEmpty
        ? 0.0
        : recent4.fold<int>(0, (s, w) => s + w.m02IndirectWorkingSets) /
            recent4.length;
    final latestWk =
        nonBreak.isNotEmpty ? nonBreak.last : (wks.isNotEmpty ? wks.last : null);
    enriched.add((
      h: h,
      nonBreakWks: nonBreak,
      m014wMean: m01Mean,
      m024wMean: m02Mean,
      m01Latest: latestWk?.m01DirectWorkingSets ?? 0,
      m02Latest: latestWk?.m02IndirectWorkingSets ?? 0,
    ));
    if (h.confirmedQualifyingWeeks >= config.attentionMinWeeks) {
      rankCandidates.add((m01: m01Mean, m02: m02Mean, reg: h.regionId));
    }
  }

  rankCandidates.sort((a, b) {
    final byM01 = a.m01.compareTo(b.m01);
    if (byM01 != 0) return byM01;
    final byM02 = a.m02.compareTo(b.m02);
    return byM02 != 0 ? byM02 : a.reg.compareTo(b.reg);
  });
  final m01Counts = <double, int>{};
  for (final c in rankCandidates) {
    m01Counts[c.m01] = (m01Counts[c.m01] ?? 0) + 1;
  }
  final rankLookup = <String, ({int rank, bool tied})>{
    for (var i = 0; i < rankCandidates.length; i++)
      rankCandidates[i].reg: (
        rank: i + 1,
        tied: (m01Counts[rankCandidates[i].m01] ?? 0) > 1,
      ),
  };

  final ordered = stableSorted(
    enriched,
    (a, b) => a.h.regionId.compareTo(b.h.regionId),
  );

  final results = <M3RuleEvaluation>[];
  for (final item in ordered) {
    final h = item.h;
    final reg = h.regionId;
    final clsOk = h.m14ClassificationGatePassed;
    final mapOk = h.m14MappingGatePassed &&
        h.m14RegionCoverageStatus != 'UNCERTAIN_UNMAPPED_EXERCISES';
    final dataQualityPassed = clsOk && mapOk;
    final hist4wPassed = h.confirmedQualifyingWeeks >= config.attentionMinWeeks;
    final hist2wPassed = h.confirmedQualifyingWeeks >= config.consistencyMinWeeks;
    final activeInjury = h.m13ActiveInjuryFlag;
    final targetSets = h.m08TargetDirectSetsPerWeek;
    final ratingCat = h.m15LatestRating;
    final ratingStatus = h.m15RatingStatus;

    final injuryContextStatus = activeInjury
        ? 'ACTIVE_INJURY_REPORTED'
        : (interruptionEventsSupplied
            ? 'NO_ACTIVE_INJURY_IN_LOG'
            : 'INJURY_STATUS_UNKNOWN_NO_LOG');

    final reasons = <String>[];
    final triggered = <String>[];
    final suppressed = <String>[];

    // R1: Injury guard (highest priority)
    if (activeInjury) {
      reasons.add('SUPPRESSED_INJURY_GUARD');
      suppressed.addAll(const <String>['M10', 'M11']);
    } else if (!interruptionEventsSupplied) {
      reasons.add('INJURY_STATUS_UNKNOWN');
    }

    // R2: Data sufficiency & coverage gates
    if (!clsOk) reasons.add('LOW_CLASSIFICATION_COVERAGE');
    if (!mapOk) reasons.add('UNCERTAIN_OR_LOW_MAPPING_COVERAGE');
    if (!hist4wPassed) reasons.add('INSUFFICIENT_HISTORY_4W');
    if (!(dataQualityPassed && hist4wPassed)) {
      if (!suppressed.contains('M10')) suppressed.add('M10');
      if (!suppressed.contains('M11')) suppressed.add('M11');
    }

    // R3: Interruption / break context (independent annotation in reason_codes)
    if (h.m13BreakWeeks8w > 0) reasons.add('BREAK_CONTEXT_ACTIVE');
    if (h.m13UnloggedGapDays != null && h.m13UnloggedGapDays! > 7) {
      reasons.add('UNLOGGED_GAP_OBSERVED');
    }

    // R4: User-configured target prerequisite
    if (targetSets == null) {
      reasons.add('MISSING_USER_TARGET');
      if (!suppressed.contains('M10')) suppressed.add('M10');
    }

    // M10 (user-target attention gap)
    String m10Status;
    double? m10Shortfall;
    if (activeInjury) {
      m10Status = 'SUPPRESSED';
    } else if (!(dataQualityPassed && hist4wPassed) || targetSets == null) {
      m10Status = 'UNAVAILABLE';
    } else if (item.nonBreakWks.length <
        config.undertrainedMinConsecutiveWeeks) {
      m10Status = 'UNAVAILABLE';
      reasons.add('INSUFFICIENT_NON_BREAK_WEEKS_M10');
    } else {
      final tail = item.nonBreakWks.sublist(
        item.nonBreakWks.length - config.undertrainedMinConsecutiveWeeks,
      );
      if (tail.every((w) => w.m01DirectWorkingSets < targetSets)) {
        m10Status = 'TRIGGERED';
        m10Shortfall = targetSets - item.m01Latest;
        triggered.add('M10');
        reasons.add('OBSERVED_BELOW_USER_TARGET');
      } else {
        m10Status = 'CLEAR';
        reasons.add('USER_TARGET_SATISFIED');
      }
    }

    // M11 (categorical weak-muscle priority)
    final rankInfo = rankLookup[reg];
    String m11Status;
    if (activeInjury) {
      m11Status = 'SUPPRESSED';
    } else if (!(dataQualityPassed && hist4wPassed)) {
      m11Status = 'ABSTAIN';
    } else if (ratingStatus == 'stale' ||
        ratingStatus == 'unknown' ||
        ratingCat == null) {
      m11Status = 'ABSTAIN';
      reasons.add(ratingStatus == 'stale' ? 'RATING_STALE' : 'RATING_MISSING');
    } else if (ratingCat == MuscleRatingCategory.strong) {
      m11Status = 'NOT_PRIORITY';
      reasons.add('STRONG_RATING_NO_VOLUME_REDUCTION');
    } else if (ratingCat == MuscleRatingCategory.average) {
      m11Status = 'NOT_PRIORITY';
      reasons.add('AVERAGE_RATING_NO_WEAK_PRIORITY');
    } else if (targetSets == null) {
      m11Status = 'ABSTAIN';
    } else if (m10Status == 'TRIGGERED') {
      m11Status = 'TRIGGERED';
      triggered.add('M11');
      reasons.add('PRIORITY_ATTENTION_GAP');
      if (ratingStatus == 'aging') reasons.add('RATING_AGING_REMINDER');
    } else {
      m11Status = 'NOT_PRIORITY';
      reasons.add('WEAK_RATING_TARGET_SATISFIED');
    }

    if (dataQualityPassed &&
        hist2wPassed &&
        targetSets != null &&
        h.m08ConsistencyRate != null) {
      triggered.add('M08');
      if (m11Status == 'TRIGGERED' && h.m08ConsistencyRate! >= 0.5) {
        reasons.add('CONFLICT_RESOLVED_BY_PRECEDENCE');
      }
    }

    final recEligible = (!activeInjury) &&
        dataQualityPassed &&
        hist4wPassed &&
        targetSets != null;

    // Primary rule selection: R1 -> R2 -> R4 -> R5 -> R6 (R3 annotates reasons).
    String primaryRule;
    String overallStatus;
    String evidenceTier;
    String explanation;
    if (activeInjury) {
      primaryRule = 'R1_INJURY_GUARD';
      overallStatus = 'SUPPRESSED';
      evidenceTier = 'OBSERVED';
      explanation =
          'Active injury recorded for $reg; M10/M11 priority checks suppressed. '
          'Observed recent 4w direct mean=${item.m014wMean.toStringAsFixed(2)} '
          'sets/wk (indirect=${item.m024wMean.toStringAsFixed(2)}).';
    } else if (!(dataQualityPassed && hist4wPassed)) {
      primaryRule = 'R2_DATA_SUFFICIENCY';
      overallStatus =
          (item.m01Latest > 0 ||
                  item.m02Latest > 0 ||
                  h.confirmedQualifyingWeeks > 0)
              ? 'DESCRIPTIVE_ONLY'
              : 'ABSTAIN';
      evidenceTier = 'OBSERVED';
      explanation =
          'Descriptive fallback only for $reg due to incomplete classification/'
          'mapping coverage or <${config.attentionMinWeeks}w history. '
          'Observed latest week direct=${item.m01Latest}, indirect=${item.m02Latest}.';
    } else if (targetSets == null) {
      primaryRule = 'R4_CONFIG_PREREQUISITE';
      overallStatus = 'DESCRIPTIVE_ONLY';
      evidenceTier = 'OBSERVED';
      explanation =
          'No user-configured direct-set target for $reg; target-based '
          'attention rules unavailable. Observed 4w direct mean='
          '${item.m014wMean.toStringAsFixed(2)}, indirect mean='
          '${item.m024wMean.toStringAsFixed(2)}.';
    } else if (m11Status == 'TRIGGERED') {
      primaryRule = 'R5_WEAK_MUSCLE_PRIORITY';
      overallStatus = 'TRIGGERED';
      evidenceTier = 'SUBJECTIVE_RATING+USER_CONFIGURED+OBSERVED';
      explanation =
          "Review priority for $reg: categorical rating is 'weak' "
          '($ratingStatus) and observed direct sets (${item.m01Latest} latest; '
          '4w mean=${item.m014wMean.toStringAsFixed(2)}) are below user target '
          '($targetSets).';
    } else if (m10Status == 'TRIGGERED') {
      primaryRule = 'R6_CONSISTENCY_AND_DESCRIPTIVE_FALLBACK';
      overallStatus = 'TRIGGERED';
      evidenceTier = 'USER_CONFIGURED+OBSERVED';
      explanation =
          'Observed direct sets for $reg (${item.m01Latest} latest) are below '
          "user-configured target ($targetSets); rating='${ratingCat?.wire ?? 'unknown'}' "
          '($ratingStatus).';
    } else {
      primaryRule = 'R6_CONSISTENCY_AND_DESCRIPTIVE_FALLBACK';
      overallStatus = 'DESCRIPTIVE_ONLY';
      evidenceTier = 'OBSERVED+USER_CONFIGURED';
      explanation =
          'Descriptive summary for $reg: user target ($targetSets) satisfied or '
          "rating not priority ('${ratingCat?.wire ?? 'unknown'}', $ratingStatus); "
          '4w direct mean=${item.m014wMean.toStringAsFixed(2)}, '
          'indirect=${item.m024wMean.toStringAsFixed(2)}.';
    }

    if (h.m13BreakWeeks8w > 0 &&
        primaryRule != 'R1_INJURY_GUARD' &&
        primaryRule != 'R2_DATA_SUFFICIENCY') {
      explanation =
          '$explanation Interruption context: ${h.m13BreakWeeks8w} break '
          'week(s) excluded from trend denominators.';
    }

    final lower = explanation.toLowerCase();
    final prohibitedOk = !m3ProhibitedPhrases.any(lower.contains);

    results.add(
      M3RuleEvaluation(
        regionId: reg,
        primaryRuleId: primaryRule,
        rulePriorityRank: m3RulePrecedence.indexOf(primaryRule) + 1,
        overallStatus: overallStatus,
        evidenceTier: evidenceTier,
        dataQualityPassed: dataQualityPassed,
        history4wPassed: hist4wPassed,
        recommendationEligible: recEligible,
        m01LatestDirectSets: item.m01Latest,
        m02LatestIndirectSets: item.m02Latest,
        m014wDirectMean: item.m014wMean,
        m024wIndirectMean: item.m024wMean,
        m10Status: m10Status,
        m10ShortfallSets: m10Shortfall,
        m11Status: m11Status,
        withinUserM01Rank: rankInfo?.rank,
        withinUserRankTied: rankInfo?.tied ?? false,
        injuryContextStatus: injuryContextStatus,
        triggeredRules: triggered,
        suppressedRules: suppressed,
        reasonCodes: reasons.toSet().toList(growable: false),
        explanationText: explanation,
        prohibitedClaimCheck: prohibitedOk,
      ),
    );
  }
  return results;
}
