import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'export_log.dart';
import 'insight_cache.dart';
import 'sync_models.dart';

/// The phone's copy of the data and the queue of changes waiting to be sent.
///
/// Screens read records from here (architecture rule 4) and write through [saveLocal], which stores the change
/// and queues it in one step (rule 2). Only the sync engine calls the other write methods.
abstract class LocalStore {
  // ---- Reading ----

  /// One record (the full server-shaped row, with local edits applied), or null.
  Future<Map<String, dynamic>?> get(String entity, String id);

  /// Records of one table, without soft-deleted rows unless asked. [localDate] is `YYYY-MM-DD`.
  /// Newest first by `occurred_at` when present, otherwise by id.
  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String? localDate,
    bool includeDeleted = false,
    int? limit,
  });

  /// Records of [entity] whose link field [field] (for example `session_id`) points at [refId].
  /// Newest first by `occurred_at`, then by id. Callers sort further when they need another order.
  Future<List<Map<String, dynamic>>> listByRef(
    String entity,
    String field,
    String refId, {
    bool includeDeleted = false,
  });

  Future<int> recordCount();

  /// Empties this phone's copy of the synced data so the next sync downloads it again. Refuses (throws [StateError])
  /// while any change is waiting to be sent or was refused, so unsynced work can never be lost this way.
  Future<void> clearSyncedData();

  // ---- Writing from the app ----

  /// Applies the change to the local copy and queues it for the server, together.
  /// Fills `baseRev` from the record's last known server revision. Returns the stored operation.
  Future<OutboxOp> saveLocal(OutboxOp op);

  /// Several changes as one step: all are stored and queued, or none. Later changes see the earlier ones.
  Future<List<OutboxOp>> saveLocalAll(List<OutboxOp> ops);

  // ---- Sync engine ----

  /// Pending operations with `seq` greater than [afterSeq], oldest first.
  Future<List<OutboxOp>> pendingOps({int afterSeq = 0, int limit = 100});

  /// Records the server's answer for [op].
  Future<void> recordResult(OutboxOp op, OpResult result);

  /// Stores pulled rows and moves the pull cursor to [nextRev], together.
  Future<void> applyPulled(List<PulledRow> rows, int nextRev);

  Future<int> lastRev();
  Future<DateTime?> lastSyncAt();
  Future<void> setLastSyncAt(DateTime time);

  // ---- Cached server insights (not synced) ----

  /// The last answer saved under [key], or null.
  Future<CachedInsight?> readInsight(String key);

  /// Saves (or replaces) the answer for [key].
  Future<void> writeInsight(String key, String payload, DateTime fetchedAt);

  /// Forgets every cached insight (they are copies; the server still has the originals).
  Future<void> clearInsights();

  /// Files saved by report exports and backups on this phone (local only, never synced). Newest first.
  Future<ExportLogEntry> addExportLog(ExportLogEntry entry);
  Future<List<ExportLogEntry>> exportLog({int limit = 100});
  Future<void> removeExportLog(int id);

  // ---- Status ----

  Future<int> pendingCount();

  /// Operations the server refused or that lost a conflict.
  Future<List<OutboxOp>> issues();
  Future<int> issueCount();

  /// Removes a refused or conflicting operation from the list once the owner has seen it.
  Future<void> dismissIssue(String opId);
}

/// Replaced in `main.dart` (and in tests).
final localStoreProvider = Provider<LocalStore>((ref) {
  throw UnimplementedError('localStoreProvider must be overridden');
});
