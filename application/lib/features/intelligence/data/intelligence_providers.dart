import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/local_store.dart';
import '../../../core/sync/sync_status.dart';
import '../engine/common/analytic_result.dart';
import '../engine/common/causal_window.dart';
import '../engine/common/local_date.dart';
import '../engine/config/intelligence_config.dart';
import '../engine/m1_strength/m1_formulas.dart';
import 'intelligence_cache.dart';
import 'intelligence_repository.dart';

/// Offline-first repository and cache providers.
final intelligenceRepositoryProvider = Provider<IntelligenceRepository>(
  (ref) => IntelligenceRepository(ref.read(localStoreProvider)),
);

final intelligenceCacheProvider = Provider<IntelligenceCache>(
  (ref) => IntelligenceCache(ref.read(localStoreProvider)),
);

final intelligenceConfigProvider = FutureProvider<IntelligenceConfig>(
  (ref) => ref.watch(intelligenceRepositoryProvider).loadConfig(),
);

/// Watches [dataRevisionProvider] so any local create/edit/delete/pull/merge
/// invalidates the snapshot lazily when next observed.
final intelligenceSnapshotProvider = FutureProvider<IntelligenceSnapshot>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(intelligenceRepositoryProvider).loadSnapshot();
});

AsOf _asOfFromUtc(DateTime instantUtc) {
  final local = instantUtc.toLocal();
  return AsOf(
    instantUtc: instantUtc.toUtc(),
    localDate: LocalDate(local.year, local.month, local.day),
  );
}

/// Returns a minute-stable UTC `asOf` instant that is never in the future
/// relative to [nowUtc], so `.toLocal()` always matches the caller's actual
/// local calendar date (preventing tomorrow-date leakage in UTC+ zones like IST).
DateTime currentIntelligenceAsOfUtc([DateTime? nowUtc]) {
  final now = (nowUtc ?? DateTime.now()).toUtc();
  return DateTime.utc(now.year, now.month, now.day, now.hour, now.minute);
}

/// Request key for M1 exercise analytics (formula must be supplied explicitly).
typedef M1ExerciseQuery = ({
  String exerciseId,
  E1rmFormula formula,
  DateTime asOfUtc,
});

final intelligenceM1ResultsProvider =
    FutureProvider.family<List<AnalyticResult>, M1ExerciseQuery>((ref, query) {
  ref.watch(dataRevisionProvider);
  return ref.watch(intelligenceRepositoryProvider).evaluateM1ForExercise(
        exerciseId: query.exerciseId,
        formula: query.formula,
        asOf: _asOfFromUtc(query.asOfUtc),
      );
});

final intelligenceM4ResultsProvider =
    FutureProvider.family<List<AnalyticResult>, DateTime>((ref, asOfUtc) {
  ref.watch(dataRevisionProvider);
  return ref.watch(intelligenceRepositoryProvider).evaluateM4(
        asOf: _asOfFromUtc(asOfUtc),
      );
});

final intelligenceM3ResultsProvider =
    FutureProvider.family<List<AnalyticResult>, DateTime>((ref, asOfUtc) {
  ref.watch(dataRevisionProvider);
  return ref.watch(intelligenceRepositoryProvider).evaluateM3(
        asOf: _asOfFromUtc(asOfUtc),
      );
});

final intelligenceM2ResultsProvider =
    FutureProvider.family<List<AnalyticResult>, DateTime>((ref, asOfUtc) {
  ref.watch(dataRevisionProvider);
  return ref.watch(intelligenceRepositoryProvider).evaluateM2(
        asOf: _asOfFromUtc(asOfUtc),
      );
});
