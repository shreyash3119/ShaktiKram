import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../backend/backend_gateway.dart';
import '../config/app_config.dart';
import '../config/server_settings.dart' show startedSupabaseUrlProvider;
import '../db/local_store.dart';
import 'server_capabilities.dart';
import 'sync_engine.dart';

/// What the small sync indicator shows (decision F4).
///
/// `attention` means the connection works and nothing is waiting to be sent, but some changes were refused or lost a
/// conflict and need the owner. It is not a connection failure.
enum SyncPhase { synced, syncing, pending, offline, attention, error }

class SyncStatus {
  const SyncStatus(
    this.phase, {
    this.pendingCount = 0,
    this.issueCount = 0,
    this.heldCount = 0,
    this.conflictCount = 0,
    this.lastSyncAt,
    this.lastFullSyncAt,
    this.message,
    this.pulledCount = 0,
  });

  final SyncPhase phase;

  /// Local changes not yet accepted by the server.
  final int pendingCount;

  /// Changes the server refused or that lost a conflict.
  final int issueCount;

  /// Pending changes kept back behind an issue (part of [pendingCount]).
  final int heldCount;

  /// Part of [issueCount] that lost a conflict (the rest were refused).
  final int conflictCount;

  /// When the last sync cycle finished (connection worked and the pull completed).
  final DateTime? lastSyncAt;

  /// When the last sync finished with nothing waiting and nothing needing attention.
  final DateTime? lastFullSyncAt;

  /// Rows received so far in the sync that is running (shown during the first download).
  final int pulledCount;

  /// The last problem, in plain words.
  final String? message;

  SyncStatus copyWith({
    SyncPhase? phase,
    int? pendingCount,
    int? issueCount,
    int? heldCount,
    int? conflictCount,
    DateTime? lastSyncAt,
    DateTime? lastFullSyncAt,
    String? message,
    bool clearMessage = false,
    int? pulledCount,
  }) {
    return SyncStatus(
      phase ?? this.phase,
      pendingCount: pendingCount ?? this.pendingCount,
      issueCount: issueCount ?? this.issueCount,
      heldCount: heldCount ?? this.heldCount,
      conflictCount: conflictCount ?? this.conflictCount,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastFullSyncAt: lastFullSyncAt ?? this.lastFullSyncAt,
      message: clearMessage ? null : (message ?? this.message),
      pulledCount: pulledCount ?? this.pulledCount,
    );
  }
}

/// Counts up each time local data changes (a save, or rows pulled from the server). Screens watch it to reload.
class DataRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

final dataRevisionProvider = NotifierProvider<DataRevisionNotifier, int>(
  DataRevisionNotifier.new,
);

/// Transport schema capability gate for outbound sync payloads.
/// Defaults strictly to [ServerCapabilities.legacy] unless the build opts in
/// via `--dart-define=SKX_SYNC_IT09_ADDITIVE=true` AND the active startup
/// Supabase URL matches `--dart-define=SKX_SYNC_IT09_ADDITIVE_URL=<origin>`.
/// Switching to an unverified server automatically falls back to legacy.
final serverCapabilitiesProvider = Provider<ServerCapabilities>((ref) {
  final activeUrl = ref.watch(startedSupabaseUrlProvider);
  return AppConfig.allowsIt09AdditiveSyncFor(activeUrl)
      ? ServerCapabilities.intelligenceAdditiveV1
      : ServerCapabilities.legacy;
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  return SyncEngine(
    store: ref.read(localStoreProvider),
    gateway: ref.read(backendGatewayProvider),
    deviceId: () => ref.read(sessionControllerProvider).deviceId,
    capabilities: ref.watch(serverCapabilitiesProvider),
  );
});

/// Owns the sync indicator and runs sync rounds. Never reads the local store until a sync or refresh is asked for.
class SyncStatusNotifier extends Notifier<SyncStatus> {
  bool _running = false;
  Future<void>? _current;
  bool _again = false;
  bool _alive = true;

  /// Consecutive rounds the server refused the sign-in, and the earliest time an automatic round may try again.
  /// One minute, doubling up to 30 minutes. A manual sync ignores it, and any success or new sign-in clears it.
  int _authFailures = 0;
  DateTime? _retryAfter;

  void resetBackoff() {
    _authFailures = 0;
    _retryAfter = null;
  }

  @override
  SyncStatus build() {
    _alive = true;
    ref.onDispose(() => _alive = false);
    return const SyncStatus(SyncPhase.synced);
  }

  /// Re-reads the counts after a local save and shows "pending" if something is waiting.
  Future<void> refresh() async {
    final store = ref.read(localStoreProvider);
    final counts = await store.issueCounts();
    final pending = counts.pending + counts.held;
    final issues = counts.issues;
    final last = await store.lastSyncAt();
    final lastFull = await store.lastFullSyncAt();
    if (!_alive) return;
    ref.read(dataRevisionProvider.notifier).bump();
    if (_running) return;
    state = state.copyWith(
      phase:
          pending > 0
              ? (state.phase == SyncPhase.offline
                  ? SyncPhase.offline
                  : SyncPhase.pending)
              : _idlePhase(issues),
      pendingCount: pending,
      issueCount: issues,
      heldCount: counts.held,
      conflictCount: counts.conflict,
      lastSyncAt: last,
      lastFullSyncAt: lastFull,
    );
  }

  SyncPhase _idlePhase(int issues) =>
      issues > 0 ? SyncPhase.attention : SyncPhase.synced;

  /// Runs a sync round now. A call made during a round makes it run once more afterwards, and the returned future
  /// completes when all of it is done.
  ///
  /// Automatic callers (the timer, saving a record) leave [force] false and are skipped while the sign-in is being
  /// refused and the back-off has not passed; the Sync now button passes true.
  Future<void> syncNow({bool force = false}) {
    final wait = _retryAfter;
    if (!force && wait != null && DateTime.now().isBefore(wait)) return Future.value();
    final running = _current;
    if (running != null) {
      _again = true;
      return running;
    }
    return _current = _syncLoop().whenComplete(() => _current = null);
  }

  Future<void> _syncLoop() async {
    _running = true;
    var reRegistered = false;
    try {
      do {
        _again = false;
        if (!_alive) return;
        state = state.copyWith(
          phase: SyncPhase.syncing,
          clearMessage: true,
          pulledCount: 0,
        );
        final report = await ref
            .read(syncEngineProvider)
            .syncOnce(
              onProgress: (n) {
                if (_alive) state = state.copyWith(pulledCount: n);
              },
            );
        if (!_alive) return;
        final store = ref.read(localStoreProvider);
        final counts = await store.issueCounts();
        final pending = counts.pending + counts.held;
        final issues = counts.issues;
        final last = await store.lastSyncAt();
        final lastFull = await store.lastFullSyncAt();
        if (!_alive) return;
        if (report.outcome == SyncOutcome.authRequired) {
          _authFailures++;
          final minutes = 1 << (_authFailures - 1).clamp(0, 5); // 1, 2, 4, 8, 16, 32
          _retryAfter = DateTime.now().add(Duration(minutes: minutes > 30 ? 30 : minutes));
        } else if (report.outcome == SyncOutcome.ok) {
          resetBackoff();
        }
        if (report.changedData) ref.read(dataRevisionProvider.notifier).bump();
        final phase = switch (report.outcome) {
          SyncOutcome.ok || SyncOutcome.busy =>
            pending > 0 ? SyncPhase.pending : _idlePhase(issues),
          SyncOutcome.offline => SyncPhase.offline,
          SyncOutcome.authRequired ||
          SyncOutcome.error ||
          SyncOutcome.revoked ||
          SyncOutcome.notRegistered => SyncPhase.error,
        };
        state = SyncStatus(
          phase,
          pendingCount: pending,
          issueCount: issues,
          heldCount: counts.held,
          conflictCount: counts.conflict,
          lastSyncAt: last,
          lastFullSyncAt: lastFull,
          message: report.message,
        );
        if (report.outcome == SyncOutcome.notRegistered && !reRegistered) {
          reRegistered = true;
          final registered =
              await ref
                  .read(sessionControllerProvider.notifier)
                  .reRegisterDevice();
          if (!_alive) return;
          if (registered) _again = true;
        }
        if (report.outcome == SyncOutcome.revoked) {
          ref.read(sessionControllerProvider.notifier).markRevoked();
          return;
        }
      } while (_again);
    } finally {
      _running = false;
    }
  }
}

final syncStatusProvider = NotifierProvider<SyncStatusNotifier, SyncStatus>(
  SyncStatusNotifier.new,
);
