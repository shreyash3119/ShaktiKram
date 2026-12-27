import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/reminder_settings.dart' show ReminderStore;
import '../../../core/sync/sync_status.dart';
import '../engine/common/analytic_result.dart';
import '../engine/config/gate_resolution.dart';
import '../engine/config/method_registry.dart';
import '../engine/config/restriction_config.dart';
import '../engine/m1_strength/m1_formulas.dart';
import '../insights/intelligence_composer.dart';
import '../insights/intelligence_feature_flags.dart';
import 'intelligence_providers.dart';

/// Pure fail-closed gate evaluator for direct chart/card presentation paths.
///
/// Returns `true` ONLY when:
/// 1. The (`modelId`, `outputId`) entry exists in [registry].
/// 2. Its gate IDs (or [overrideGateIds] in tests) resolve with zero
///    unresolved IDs and every resolved gate permitting `engOk && personalActive`.
/// 3. The registry entry's own `deploymentFlags` satisfy
///    `implemented && eligible && licenceOk`.
bool evaluateDirectOutputGate({
  required String modelId,
  required String outputId,
  required MethodRegistry registry,
  required RestrictionConfig restrictions,
  Iterable<String>? overrideGateIds,
  bool requireActiveFlag = false,
}) {
  final entry = registry.find(modelId, outputId);
  if (entry == null) return false;
  final flags = entry.deploymentFlags;
  if (!flags.implemented || !flags.eligible || !flags.licenceOk) return false;
  if (requireActiveFlag && !flags.active) return false;
  final resolution = resolveOutputGates(
    overrideGateIds ?? entry.gateIds,
    restrictions,
  );
  return resolution.canActivate;
}

/// Fail-closed gate check for direct chart/card presentation paths.
///
/// Guarantees that no direct UI widget can bypass [resolveOutputGates] or
/// registry deployment flags even if a feature switch is turned on.
final intelligenceDirectOutputAllowedProvider =
    Provider.family<bool, ({String modelId, String outputId})>((ref, req) {
      final flags = ref.watch(intelligenceFeatureFlagsProvider);
      if (!flags.isFamilyEnabled(req.modelId, req.outputId)) return false;
      final config = ref.watch(intelligenceConfigProvider).valueOrNull;
      if (config == null) return false;
      return evaluateDirectOutputGate(
        modelId: req.modelId,
        outputId: req.outputId,
        registry: config.registry,
        restrictions: config.restrictions,
      );
    });

/// SharedPreferences key holding owner-authorized Intelligence feature flags.
/// Reuses the existing [ReminderStore] mechanism so future approved stage
/// changes persist without a new feature-management framework or DB table.
const String kIntelligenceFeatureFlagsKey = 'intel_feature_flags_v1';

/// Loads persisted feature flags, strictly failing closed to
/// [IntelligenceFeatureFlags.allInactive] if absent or corrupt.
IntelligenceFeatureFlags loadPersistedIntelligenceFlags(ReminderStore store) {
  final raw = store.getString(kIntelligenceFeatureFlagsKey);
  if (raw == null || raw.isEmpty) return IntelligenceFeatureFlags.allInactive;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, Object?>) {
      return IntelligenceFeatureFlags.allInactive;
    }
    return IntelligenceFeatureFlags.fromJsonMap(decoded);
  } catch (_) {
    return IntelligenceFeatureFlags.allInactive;
  }
}

/// Persists owner-authorized feature flags locally (never syncs automatically).
Future<void> savePersistedIntelligenceFlags(
  ReminderStore store,
  IntelligenceFeatureFlags flags,
) =>
    store.setString(kIntelligenceFeatureFlagsKey, jsonEncode(flags.toJson()));

/// Independent family activation switches. Production defaults strictly to
/// [IntelligenceFeatureFlags.allInactive].
final intelligenceFeatureFlagsProvider =
    StateProvider<IntelligenceFeatureFlags>(
      (ref) => IntelligenceFeatureFlags.allInactive,
    );

final intelligenceComposerProvider = Provider<IntelligenceComposer>(
  (ref) => const IntelligenceComposer(),
);

/// Request descriptor for screen-scoped lazy Intelligence composition.
typedef IntelligenceScreenRequest = ({
  IntelligenceScreen screen,
  DateTime asOfUtc,
  String? exerciseId,
  String formulaId,
  bool includeShadow,
});

/// Lazily evaluates ONLY the model engines required by [request.screen] and
/// composes deduplicated, priority-ordered observations.
///
/// When both the family switch and shadow mode are off, zero engines execute.
final intelligenceScreenObservationsProvider = FutureProvider.family<
    List<ComposedObservation>, IntelligenceScreenRequest>((ref, request) async {
  final flags = ref.watch(intelligenceFeatureFlagsProvider);
  final models = IntelligenceComposer.modelsForScreen(request.screen);
  final shouldRunActive = models.any(flags.anyEnabledForModel);
  final shouldRunShadow = request.includeShadow && flags.shadowModeEnabled;

  if (!shouldRunActive && !shouldRunShadow) {
    return const <ComposedObservation>[];
  }

  ref.watch(dataRevisionProvider);
  final config = await ref.watch(intelligenceConfigProvider.future);
  final results = <AnalyticResult>[];

  if (models.contains('m1') &&
      request.exerciseId != null &&
      (flags.anyEnabledForModel('m1') || shouldRunShadow)) {
    final formula = E1rmFormula.tryParse(request.formulaId) ?? E1rmFormula.epley;
    results.addAll(
      await ref.watch(
        intelligenceM1ResultsProvider((
          exerciseId: request.exerciseId!,
          formula: formula,
          asOfUtc: request.asOfUtc,
        )).future,
      ),
    );
  }
  if (models.contains('m2') &&
      (flags.anyEnabledForModel('m2') || shouldRunShadow)) {
    results.addAll(
      await ref.watch(intelligenceM2ResultsProvider(request.asOfUtc).future),
    );
  }
  if (models.contains('m3') &&
      (flags.anyEnabledForModel('m3') || shouldRunShadow)) {
    results.addAll(
      await ref.watch(intelligenceM3ResultsProvider(request.asOfUtc).future),
    );
  }
  if (models.contains('m4') &&
      (flags.anyEnabledForModel('m4') || shouldRunShadow)) {
    results.addAll(
      await ref.watch(intelligenceM4ResultsProvider(request.asOfUtc).future),
    );
  }

  final outputGateIds = <String, List<String>>{
    for (final o in config.registry.outputs) o.key: o.gateIds,
  };
  return ref.read(intelligenceComposerProvider).compose(
        screen: request.screen,
        results: results,
        flags: flags,
        disclosureLookup: config.disclosures.textFor,
        restrictions: config.restrictions,
        outputGateIds: outputGateIds,
        includeShadowDisabled: shouldRunShadow,
      );
});
