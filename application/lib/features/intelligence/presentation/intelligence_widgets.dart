import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../data/intelligence_composer_providers.dart';
import '../data/intelligence_providers.dart' show currentIntelligenceAsOfUtc;
import '../engine/common/analytic_enums.dart';
import '../insights/intelligence_composer.dart';

/// Compact availability pill reusing the existing palette (no custom theme).
class DataSufficiencyBadge extends StatelessWidget {
  const DataSufficiencyBadge(this.status, {super.key});

  final AvailabilityStatus status;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (label, color) = switch (status) {
      AvailabilityStatus.available => ('Available', p.green),
      AvailabilityStatus.limited => ('Limited', p.amber),
      AvailabilityStatus.insufficient => ('Insufficient', p.muted),
      AvailabilityStatus.abstained => ('Abstained', p.muted),
      AvailabilityStatus.disabled => ('Disabled', p.faint),
      AvailabilityStatus.unavailable => ('Unavailable', p.red),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Opens a compact dialog showing resolved scientific disclosures and provenance
/// without cluttering normal screens.
void showObservationDisclosuresDialog(
  BuildContext context,
  ComposedObservation obs,
) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(obs.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(obs.body),
            if (obs.disclosures.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final d in obs.disclosures)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• ${d.text}'),
                ),
            ],
            const SizedBox(height: 12),
            Text(
              'Status: ${obs.availabilityStatus.wire} · '
              'Class: ${obs.outputClass.wire} · '
              'Eligibility: ${obs.scientificEligibility.wire}',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            if (obs.methodVersion != null || obs.configVersion != null)
              Text(
                'Method v${obs.methodVersion ?? '?'} · Config v${obs.configVersion ?? '?'}${obs.pendingChanges != null ? ' · Pending: ${obs.pendingChanges}' : ''}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Selects up to [maxItems] observations specifically for the `Progress → Strength`
/// card while leaving global [IntelligenceComposer] priority rules unchanged.
///
/// Ordering:
/// 1. Injury / restriction alerts (priority rank 1).
/// 2. Genuine unconfirmed exercise-type warnings (`UNKNOWN_EXERCISE_TYPE`),
///    deduplicated by message body so confirmation issues are never concealed.
/// 3. Eligible `available` and `limited` exercise-specific analytics in their
///    existing composer order (preserving weighted-exercise presentation).
/// 4. Non-repetitive data-sufficiency / unavailable explanations (specific
///    reasons before generic fallback copy, and before `disabled` items).
/// 5. Fallback fill in original composer order if fewer than [maxItems] remain.
List<ComposedObservation> selectStrengthCardObservations(
  List<ComposedObservation> items, {
  int maxItems = 4,
}) {
  if (items.isEmpty || maxItems <= 0) return const <ComposedObservation>[];

  const genericFallback = 'Not enough eligible data yet. No value substituted.';
  final picked = <ComposedObservation>[];
  final pickedIds = <String>{};
  final seenBodies = <String>{};

  void addUnique(ComposedObservation obs, {bool dedupeBody = false}) {
    if (picked.length >= maxItems) return;
    if (pickedIds.contains(obs.id)) return;
    if (dedupeBody && !seenBodies.add(obs.body)) return;
    picked.add(obs);
    pickedIds.add(obs.id);
    seenBodies.add(obs.body);
  }

  // 1. Injury / restriction alerts always stay first.
  for (final obs in items) {
    if (obs.priority == ObservationPriority.injuryRestriction) {
      addUnique(obs);
    }
  }

  // 2. Never conceal genuine exercise-type confirmation problems.
  for (final obs in items) {
    if (obs.reasonCodes.contains('UNKNOWN_EXERCISE_TYPE')) {
      addUnique(obs, dedupeBody: true);
    }
  }

  // 3. Meaningful exercise-specific analytics (available & limited) in composer order.
  for (final obs in items) {
    if (obs.availabilityStatus == AvailabilityStatus.limited ||
        obs.availabilityStatus == AvailabilityStatus.available) {
      addUnique(obs);
    }
  }

  // 4a. Specific, non-repetitive sufficiency/unavailable explanations.
  for (final obs in items) {
    if (obs.availabilityStatus == AvailabilityStatus.disabled) continue;
    if (obs.body == genericFallback) continue;
    addUnique(obs, dedupeBody: true);
  }

  // 4b. Generic insufficiency fallback (at most once).
  for (final obs in items) {
    if (obs.availabilityStatus == AvailabilityStatus.disabled) continue;
    if (obs.body != genericFallback) continue;
    addUnique(obs, dedupeBody: true);
  }

  // 4c. Disabled / research-only notices only if slots remain.
  for (final obs in items) {
    if (obs.availabilityStatus == AvailabilityStatus.disabled) {
      addUnique(obs, dedupeBody: true);
    }
  }

  // 5. Fallback fill in original order if deduplication left unused slots.
  for (final obs in items) {
    addUnique(obs);
  }

  return picked;
}

/// Compact, design-preserving card displaying active Intelligence observations
/// for a screen. Renders nothing when all relevant output-family switches are off.
class IntelligenceObservationsCard extends ConsumerWidget {
  const IntelligenceObservationsCard({
    super.key,
    required this.screen,
    required this.title,
    this.exerciseId,
    this.formulaId = 'epley',
    this.maxItems = 4,
    this.itemSelector,
  });

  final IntelligenceScreen screen;
  final String title;
  final String? exerciseId;
  final String formulaId;
  final int maxItems;
  final List<ComposedObservation> Function(
    List<ComposedObservation> items,
    int maxItems,
  )? itemSelector;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flags = ref.watch(intelligenceFeatureFlagsProvider);
    final models = IntelligenceComposer.modelsForScreen(screen);
    final anyActive = models.any(flags.anyEnabledForModel);

    // Shadow mode executes silently without changing visible legacy UI.
    if (!anyActive) {
      if (flags.shadowModeEnabled) {
        final anchor = currentIntelligenceAsOfUtc();
        ref.watch(
          intelligenceScreenObservationsProvider((
            screen: screen,
            asOfUtc: anchor,
            exerciseId: exerciseId,
            formulaId: formulaId,
            includeShadow: true,
          )),
        );
      }
      return const SizedBox.shrink();
    }

    final anchor = currentIntelligenceAsOfUtc();
    final asyncObs = ref.watch(
      intelligenceScreenObservationsProvider((
        screen: screen,
        asOfUtc: anchor,
        exerciseId: exerciseId,
        formulaId: formulaId,
        includeShadow: false,
      )),
    );

    final items = asyncObs.valueOrNull ?? const <ComposedObservation>[];
    if (items.isEmpty) return const SizedBox.shrink();

    final p = context.pal;
    final shown = itemSelector != null
        ? itemSelector!(items, maxItems)
        : items.take(maxItems).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.gap),
      child: AppCard(
        key: Key('intelligence-card-${screen.name}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.toUpperCase(),
              style: TextStyle(
                color: p.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 8),
            for (final obs in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  obs.title,
                                  style: TextStyle(
                                    color: p.text,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              DataSufficiencyBadge(obs.availabilityStatus),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            obs.body,
                            style: TextStyle(color: p.muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.info_outline, size: 18, color: p.muted),
                      tooltip: 'Scientific details',
                      onPressed: () =>
                          showObservationDisclosuresDialog(context, obs),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Descriptive-only M2 wellness replacement card (native 1-5 scale, explicit
/// polarity, zero composite readiness score, zero percentage, zero level).
class DescriptiveWellnessCard extends StatelessWidget {
  const DescriptiveWellnessCard({
    super.key,
    this.localDate,
    this.energy,
    this.sleepQuality,
    this.motivation,
    this.soreness,
    this.fatigue,
    this.stress,
  });

  final String? localDate;
  final int? energy;
  final int? sleepQuality;
  final int? motivation;
  final int? soreness;
  final int? fatigue;
  final int? stress;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget row(String label, int? value, String polarity) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: p.text, fontSize: 13),
                ),
              ),
              Text(
                polarity,
                style: TextStyle(color: p.muted, fontSize: 11),
              ),
              const SizedBox(width: 10),
              Text(
                value == null ? '—' : '$value / 5',
                style: TextStyle(
                  color: value == null ? p.muted : p.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );

    return AppCard(
      key: const Key('m2-descriptive-wellness-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'CHECK-IN SUMMARY (DESCRIPTIVE ONLY)',
                  style: TextStyle(
                    color: p.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              if (localDate != null)
                Text(
                  localDate!,
                  style: TextStyle(color: p.muted, fontSize: 11),
                ),
            ],
          ),
          const SizedBox(height: 8),
          row('Energy', energy, 'higher = better'),
          row('Sleep quality', sleepQuality, 'higher = better'),
          row('Motivation', motivation, 'higher = better'),
          row('Soreness', soreness, 'higher = worse'),
          row('Fatigue', fatigue, 'higher = worse'),
          row('Stress', stress, 'higher = worse'),
          const SizedBox(height: 6),
          Text(
            'Summary of what you logged — not a readiness score, medical advice, or injury prediction.',
            style: TextStyle(color: p.muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
