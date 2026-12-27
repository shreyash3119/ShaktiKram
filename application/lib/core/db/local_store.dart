import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'export_log.dart';
import 'insight_cache.dart';
import 'storage_stats.dart';
import 'sync_models.dart';

/// The columns of the `live_workout` table that can be written.
const liveWorkoutColumns = {
  'current_exercise_id',
  'paused_at',
  'rest_end_at',
  'rest_total_s',
  'draft_kg',
  'draft_reps',
  'draft_warmup',
  'note',
};

/// The phone's copy of the data and the queue of changes waiting to be sent.
///
/// Screens read records from here (architecture rule 4) and write through [saveLocal], which stores the change
/// and queues it in one step (rule 2). Only the sync engine calls the other write methods.
abstract class LocalStore {
  // ---- Reading ----

  /// One record (the full server-shaped row, with local edits applied), or null.
  Future<Map<String, dynamic>?> get(String entity, String id);

  /// The server's last confirmed copy of one record, or null if not yet confirmed.
  Future<Map<String, dynamic>?> serverCopy(String entity, String id);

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

  /// What the server last confirmed for the records of [entity] linked to [refId] by [field], deleted ones included.
  /// A change not yet sent can still release or hold a value there (a position, say), so choosing a free one needs this.
  Future<List<Map<String, dynamic>>> serverCopiesByRef(String entity, String field, String refId);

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

  /// The saved screen state of a running workout (see `migrationV6`), or null. Local only, never synced.
  Future<Map<String, Object?>?> liveWorkout(String sessionId);

  /// Saves the given columns (see [liveWorkoutColumns]) for a running workout, keeping the others as they were. A value
  /// of null clears that column.
  Future<void> saveLiveWorkout(String sessionId, Map<String, Object?> values, {DateTime? now});

  Future<void> clearLiveWorkout(String sessionId);

  /// Forgets every cached insight (they are copies; the server still has the originals).
  Future<void> clearInsights();

  /// Files saved by report exports and backups on this phone (local only, never synced). Newest first.
  Future<ExportLogEntry> addExportLog(ExportLogEntry entry);
  Future<List<ExportLogEntry>> exportLog({int limit = 100});
  Future<void> removeExportLog(int id);

  // ---- Status ----

  Future<int> pendingCount();

  /// Changes the server refused or that lost a conflict and still need the owner (settled ones, and ones being
  /// retried by a pending replacement, are not included). Oldest first.
  Future<List<OutboxOp>> issues();
  Future<int> issueCount();
  Future<IssueCounts> issueCounts();

  /// Pending changes that are not sent for now because an earlier change to the same record, or a record they point
  /// to, needs attention. Nothing is lost; they go out once that is settled.
  Future<List<OutboxOp>> heldOps();

  /// Everything this phone knows about one issue. Read only.
  Future<IssueDetail?> issueDetail(String opId);

  /// Retries a refused change as a replacement: a new operation (new id) with the same record, linked to the refused
  /// one, created together with the local overlay in one step. The refused one stays as history and is settled only
  /// when the server accepts the replacement. [payload] is a corrected version of the original. Throws
  /// [StateError] with a plain sentence when this is not safe (already retried, nothing corrected for an invalid
  /// value, a missing link, ...).
  Future<OutboxOp> resubmitIssue(String opId, {Map<String, dynamic>? payload, DateTime? now, String? newOpId});

  /// Creates replacements for changes refused only because a record they point to was missing, once that record is
  /// known (on the server or queued before them). Bounded by [maxReferenceRetries]. Returns how many were made.
  Future<int> autoRecoverIssues({DateTime? now});

  /// Rebuilds records that unsent or refused changes still point at but the phone no longer holds, from the saved
  /// history of their changes (see [orphanRepairs]). Returns how many were rebuilt. Safe to call at any time.
  Future<int> rebuildMissingRecords({DateTime? now});

  /// Settles an issue by dropping the local change: the record goes back to the server's copy (or is removed from
  /// this phone when the server never had it). Later changes to the same record that were held are settled with it, but only when this is the oldest unsettled change of the record: a refused later edit never takes an earlier unsent create with it.
  /// The original payloads stay on the phone as history. [resolution] is `server_version` or `discarded`.
  Future<void> discardIssue(String opId, {String resolution = 'discarded', DateTime? now});

  /// Removes a refused or conflicting operation for good (kept for older callers; the app uses [discardIssue]).
  Future<void> dismissIssue(String opId);

  /// When the last sync finished with nothing pending and nothing needing attention.
  Future<DateTime?> lastFullSyncAt();
  Future<void> setLastFullSyncAt(DateTime time);

  /// Saves a copy of the whole phone database (records and outbox) and returns the file path, or null when this
  /// store cannot.
  Future<String?> backupDatabase();

  /// Size and content facts for the Storage page. Read-only. Null on a store that is not a file (tests).
  Future<DatabaseStats?> databaseStats();

  /// Gives unused space inside the database file back to the phone. Checks the database first and the record and
  /// change counts afterwards; changes no data. Skipped (with a reason) when it would not help or the check fails.
  Future<CompactResult> compactDatabase();
}

/// Replaced in `main.dart` (and in tests).
final localStoreProvider = Provider<LocalStore>((ref) {
  throw UnimplementedError('localStoreProvider must be overridden');
});
