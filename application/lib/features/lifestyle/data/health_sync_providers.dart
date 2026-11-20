import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'health_import_marks.dart';
import 'health_import_service.dart';
import 'health_records_source.dart';
import 'lifestyle_providers.dart';
import 'step_source.dart';

final healthImportServiceProvider = Provider<HealthImportService>((ref) {
  return HealthImportService(
    source: ref.read(healthRecordsSourceProvider),
    lifestyle: ref.read(lifestyleServiceProvider),
    repository: ref.read(lifestyleRepositoryProvider),
    marks: ref.read(importMarksProvider),
  );
});

enum HealthSyncPhase { checking, unsupported, notInstalled, needsAccess, ready, syncing, error }

class HealthSyncState {
  const HealthSyncState({this.phase = HealthSyncPhase.checking, this.message, this.lastResult, this.revision = 0});

  final HealthSyncPhase phase;
  final String? message;
  final HealthImportResult? lastResult;

  /// Changes after every sync so screens re-read the "last synced" times.
  final int revision;

  HealthSyncState copyWith({HealthSyncPhase? phase, String? message, bool clearMessage = false, HealthImportResult? lastResult, int? revision}) =>
      HealthSyncState(phase: phase ?? this.phase, message: clearMessage ? null : (message ?? this.message), lastResult: lastResult ?? this.lastResult, revision: revision ?? this.revision);
}

/// Sleep and workout sync from Health Connect. Same rules as steps: permission is only asked from [connect], which a
/// button calls; [syncIfReady] never shows a prompt.
class HealthSyncController extends Notifier<HealthSyncState> {
  bool _busy = false;

  @override
  HealthSyncState build() => const HealthSyncState();

  static HealthSyncPhase _phase(StepSourceStatus s) => switch (s) {
        StepSourceStatus.unsupported => HealthSyncPhase.unsupported,
        StepSourceStatus.notInstalled => HealthSyncPhase.notInstalled,
        StepSourceStatus.needsAccess => HealthSyncPhase.needsAccess,
        StepSourceStatus.ready => HealthSyncPhase.ready,
      };

  Future<void> check() async {
    if (_busy) return;
    try {
      state = state.copyWith(phase: _phase(await ref.read(healthRecordsSourceProvider).status()), clearMessage: true);
    } catch (_) {
      state = state.copyWith(phase: HealthSyncPhase.error, message: 'Could not check Health Connect.');
    }
  }

  Future<void> connect() async {
    if (_busy) return;
    final source = ref.read(healthRecordsSourceProvider);
    try {
      if (state.phase == HealthSyncPhase.notInstalled) {
        await source.openInstallPage();
        return;
      }
      final granted = await source.requestAccess();
      await check();
      if (granted && state.phase == HealthSyncPhase.ready) await sync();
    } catch (_) {
      state = state.copyWith(phase: HealthSyncPhase.error, message: 'Could not connect to Health Connect.');
    }
  }

  Future<void> sync() async {
    if (_busy) return;
    _busy = true;
    state = state.copyWith(phase: HealthSyncPhase.syncing, clearMessage: true);
    try {
      final r = await ref.read(healthImportServiceProvider).importRecent();
      state = state.copyWith(phase: HealthSyncPhase.ready, lastResult: r, revision: state.revision + 1);
    } catch (_) {
      state = state.copyWith(phase: HealthSyncPhase.error, message: 'Reading Health Connect failed. Your saved data is unchanged.');
    } finally {
      _busy = false;
    }
  }

  Future<void> syncIfReady() async {
    if (_busy) return;
    try {
      final status = await ref.read(healthRecordsSourceProvider).status();
      if (status != StepSourceStatus.ready) {
        state = state.copyWith(phase: _phase(status));
        return;
      }
    } catch (_) {
      return;
    }
    unawaited(sync());
  }
}

final healthSyncProvider = NotifierProvider<HealthSyncController, HealthSyncState>(HealthSyncController.new);

/// Saved sleep records that came from Health Connect on this phone.
final healthSleepIdsProvider = Provider<Set<String>>((ref) {
  ref.watch(healthSyncProvider.select((s) => s.revision));
  ref.watch(recentSleepProvider);
  return ref.read(importMarksProvider).read(HealthImportService.sleepKind).values.where((v) => v != '-').toSet();
});

/// When [kind] (`sleep` or `cardio`) last synced.
final healthLastSyncProvider = Provider.family<DateTime?, String>((ref, kind) {
  ref.watch(healthSyncProvider.select((s) => s.revision));
  return ref.read(importMarksProvider).lastSync(kind);
});
