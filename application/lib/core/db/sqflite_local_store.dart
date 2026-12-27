import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../auth/uuid.dart';
import 'export_log.dart';
import 'insight_cache.dart';
import 'local_store.dart';
import 'schema.dart';
import 'storage_stats.dart';
import 'store_logic.dart';
import 'sync_models.dart';

/// [LocalStore] on SQLite (sqflite). One generic table holds every synced record as JSON.
class SqfliteLocalStore implements LocalStore {
  SqfliteLocalStore._(this._db);

  final Database _db;

  static Future<SqfliteLocalStore> open({String? path}) async {
    final target = path ?? p.join(await getDatabasesPath(), 'shaktikram.db');
    final db = await openDatabase(
      target,
      version: databaseVersion,
      onCreate: (db, version) async {
        for (final statement in [
          ...schemaV1,
          ...migrationV2,
          ...migrationV3,
          ...migrationV4,
          ...migrationV5,
          ...migrationV6,
        ]) {
          await db.execute(statement);
        }
      },
      onUpgrade: _upgrade,
    );
    return SqfliteLocalStore._(db);
  }

  /// Moves an existing database to [databaseVersion] one step at a time. Never deletes records.
  static Future<void> _upgrade(Database db, int from, int to) async {
    if (from < 2) {
      for (final statement in migrationV2) {
        await db.execute(statement);
      }
      // Fill the new columns for the records already on the phone.
      final rows = await db.query('records', columns: ['entity', 'id', 'data']);
      final batch = db.batch();
      for (final row in rows) {
        final data = Map<String, dynamic>.from(
          jsonDecode(row['data'] as String) as Map,
        );
        batch.update(
          'records',
          {'occurred_at': occurredAtOf(data)},
          where: 'entity = ? AND id = ?',
          whereArgs: [row['entity'], row['id']],
        );
        for (final ref in extractRefs(data).entries) {
          batch.insert('record_refs', {
            'entity': row['entity'],
            'id': row['id'],
            'field': ref.key,
            'ref': ref.value,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await batch.commit(noResult: true);
    }
    if (from < 3) {
      for (final statement in migrationV3) {
        await db.execute(statement);
      }
    }
    if (from < 4) {
      for (final statement in migrationV4) {
        await db.execute(statement);
      }
    }
    // Only adds columns and indexes. sqflite runs this inside one transaction, so an interrupted start leaves the
    // old version in place and the next start runs it again.
    if (from < 5) {
      for (final statement in migrationV5) {
        await db.execute(statement);
      }
    }
    // Adds one new table; nothing existing is touched.
    if (from < 6) {
      for (final statement in migrationV6) {
        await db.execute(statement);
      }
    }
  }

  Future<void> close() => _db.close();

  // ---- helpers ----

  Map<String, dynamic> _decode(Object? json) =>
      Map<String, dynamic>.from(jsonDecode(json as String) as Map);

  OutboxOp _op(Map<String, Object?> r) => OutboxOp(
    seq: r['seq'] as int,
    opId: r['op_id'] as String,
    entity: r['entity'] as String,
    action: r['action'] as String,
    recordId: r['record_id'] as String?,
    baseRev: r['base_rev'] as int?,
    clientUpdatedAt: DateTime.parse(r['client_updated_at'] as String),
    reason: r['reason'] as String?,
    payload: _decode(r['payload']),
    state: OpState.values.firstWhere((s) => s.name == r['state']),
    attempts: r['attempts'] as int,
    errorCode: r['error_code'] as String?,
    message: r['message'] as String?,
    replacesOpId: r['replaces_op_id'] as String?,
    resolvedAt:
        r['resolved_at'] == null
            ? null
            : DateTime.parse(r['resolved_at'] as String),
    resolution: r['resolution'] as String?,
  );

  Future<Map<String, Object?>?> _row(
    DatabaseExecutor db,
    String entity,
    String id,
  ) async {
    final rows = await db.query(
      'records',
      where: 'entity = ? AND id = ?',
      whereArgs: [entity, id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> _putRecord(
    DatabaseExecutor db,
    String entity,
    String id, {
    required int? serverRev,
    required String? serverData,
    required Map<String, dynamic> data,
    required bool dirty,
  }) async {
    await db.insert('records', {
      'entity': entity,
      'id': id,
      'server_rev': serverRev,
      'server_data': serverData,
      'data': jsonEncode(data),
      'dirty': dirty ? 1 : 0,
      'deleted': isDeleted(data) ? 1 : 0,
      'local_date': localDateOf(data),
      'occurred_at': occurredAtOf(data),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await db.delete(
      'record_refs',
      where: 'entity = ? AND id = ?',
      whereArgs: [entity, id],
    );
    for (final ref in extractRefs(data).entries) {
      await db.insert('record_refs', {
        'entity': entity,
        'id': id,
        'field': ref.key,
        'ref': ref.value,
      });
    }
  }

  // ---- reading ----

  @override
  Future<Map<String, dynamic>?> get(String entity, String id) async {
    final row = await _row(_db, entity, id);
    return row == null ? null : _decode(row['data']);
  }

  @override
  Future<Map<String, dynamic>?> serverCopy(String entity, String id) async {
    final row = await _row(_db, entity, id);
    final raw = row?['server_data'];
    return raw is String ? _decode(raw) : null;
  }

  @override
  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String? localDate,
    bool includeDeleted = false,
    int? limit,
  }) async {
    final where = StringBuffer('entity = ?');
    final args = <Object?>[entity];
    if (!includeDeleted) where.write(' AND deleted = 0');
    if (localDate != null) {
      where.write(' AND local_date = ?');
      args.add(localDate);
    }
    final rows = await _db.query(
      'records',
      columns: ['data'],
      where: where.toString(),
      whereArgs: args,
      orderBy: "COALESCE(occurred_at, '') DESC, id DESC",
      limit: limit,
    );
    return [for (final r in rows) _decode(r['data'])];
  }

  @override
  Future<List<Map<String, dynamic>>> listByRef(
    String entity,
    String field,
    String refId, {
    bool includeDeleted = false,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT r.data AS data FROM record_refs f '
      'JOIN records r ON r.entity = f.entity AND r.id = f.id '
      'WHERE f.entity = ? AND f.field = ? AND f.ref = ?${includeDeleted ? '' : ' AND r.deleted = 0'} '
      "ORDER BY COALESCE(r.occurred_at, '') DESC, r.id DESC",
      [entity, field, refId],
    );
    return [for (final r in rows) _decode(r['data'])];
  }

  @override
  Future<List<Map<String, dynamic>>> serverCopiesByRef(String entity, String field, String refId) async {
    final rows = await _db.rawQuery(
      'SELECT r.server_data AS data FROM record_refs f '
      'JOIN records r ON r.entity = f.entity AND r.id = f.id '
      'WHERE f.entity = ? AND f.field = ? AND f.ref = ? AND r.server_data IS NOT NULL',
      [entity, field, refId],
    );
    return [for (final r in rows) _decode(r['data'])];
  }

  @override
  Future<int> recordCount() async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS c FROM records WHERE deleted = 0',
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  @override
  Future<void> clearSyncedData() async {
    await _db.transaction((txn) async {
      // Settled history does not count; anything pending or needing attention does.
      final all = await _allOps(txn);
      final waiting = all.where(
        (o) => o.state == OpState.pending || isActiveIssue(o, all),
      );
      if (waiting.isNotEmpty) {
        throw StateError('Changes are still waiting to sync. Nothing was cleared.');
      }
      await txn.delete('records');
      await txn.delete('record_refs');
      await txn.delete('sync_state');
      await txn.delete('insight_cache');
    });
  }

  // ---- writing from the app ----

  @override
  Future<OutboxOp> saveLocal(OutboxOp op) async =>
      (await saveLocalAll([op])).single;

  @override
  Future<List<OutboxOp>> saveLocalAll(List<OutboxOp> ops) {
    return _db.transaction(
      (txn) async => [for (final op in ops) await _saveIn(txn, op)],
    );
  }

  Future<OutboxOp> _saveIn(DatabaseExecutor txn, OutboxOp op) async {
    {
      final id = op.recordId;
      final existing = id == null ? null : await _row(txn, op.entity, id);
      final baseRev = op.baseRev ?? (existing?['server_rev'] as int?);
      final seq = await txn.insert('outbox', {
        'op_id': op.opId,
        'entity': op.entity,
        'action': op.action,
        'record_id': id,
        'base_rev': baseRev,
        'client_updated_at': op.clientUpdatedAt.toUtc().toIso8601String(),
        'reason': op.reason,
        'payload': jsonEncode(op.payload),
        'state': OpState.pending.name,
        'replaces_op_id': op.replacesOpId,
      });

      if (id != null && op.action == 'new_version') {
        final entityId = op.payload['entity_id'];
        // The row itself (a retry of a refused version) is not an earlier version of itself.
        final siblings =
            entityId is String
                ? [
                  for (final s in await _versionsOf(txn, op.entity, entityId))
                    if (s['id'] != id) s,
                ]
                : <Map<String, dynamic>>[];
        await _putRecord(
          txn,
          op.entity,
          id,
          serverRev: null,
          serverData: null,
          data: overlayNewVersion(siblings, id, op.payload, op.clientUpdatedAt),
          dirty: true,
        );
      }
      if (id != null && op.action != 'new_version') {
        final current = existing == null ? null : _decode(existing['data']);
        final next =
            op.action == 'delete'
                ? (current == null
                    ? null
                    : overlayDelete(current, op.clientUpdatedAt))
                : overlayUpsert(current, id, op.payload);
        if (next != null) {
          await _putRecord(
            txn,
            op.entity,
            id,
            serverRev: existing?['server_rev'] as int?,
            serverData: existing?['server_data'] as String?,
            data: next,
            dirty: true,
          );
        }
      }
      return op.copyWith(seq: seq, baseRev: baseRev);
    }
  }

  Future<List<Map<String, dynamic>>> _versionsOf(
    DatabaseExecutor db,
    String entity,
    String entityId,
  ) async {
    final rows = await db.rawQuery(
      'SELECT r.data AS data FROM record_refs f JOIN records r ON r.entity = f.entity AND r.id = f.id '
      "WHERE f.entity = ? AND f.field = 'entity_id' AND f.ref = ? AND r.deleted = 0",
      [entity, entityId],
    );
    return [for (final r in rows) _decode(r['data'])];
  }

  // ---- sync engine ----

  Future<List<OutboxOp>> _allOps(DatabaseExecutor db) async {
    final rows = await db.query('outbox', orderBy: 'seq ASC');
    return rows.map(_op).toList();
  }

  /// Whether the server has (a copy of) the record an issue is about.
  Future<Set<String>> _issuesWithServerCopy(
    DatabaseExecutor db,
    List<OutboxOp> issues,
  ) async {
    final out = <String>{};
    for (final i in issues) {
      final id = i.recordId;
      if (id == null) continue;
      final row = await _row(db, i.entity, id);
      if (row != null && row['server_rev'] != null) out.add(i.opId);
    }
    return out;
  }

  /// Pending operations split into those that may be sent now, those that wait for a record they point to, and
  /// those held back behind an issue.
  Future<PendingSplit> _splitPending(DatabaseExecutor db) async {
    final all = await _allOps(db);
    final issues = all.where((o) => isActiveIssue(o, all)).toList();
    final withServer = await _issuesWithServerCopy(db, issues);
    final rows = await db.rawQuery(
      'SELECT id FROM records WHERE server_rev IS NOT NULL',
    );
    final serverIds = {for (final r in rows) r['id'] as String};
    // Number keys of the sets that have a delete queued (see splitPendingOps).
    final deleted = {
      for (final o in all)
        if (o.state == OpState.pending && o.entity == 'sets' && o.action == 'delete' && o.recordId != null) o.recordId!,
    };
    final setKeys = <String, String>{};
    for (final id in deleted) {
      final r = await db.query('records', columns: ['data'], where: 'entity = ? AND id = ?', whereArgs: ['sets', id], limit: 1);
      if (r.isEmpty) continue;
      final k = setNumberKey(jsonDecode(r.first['data'] as String) as Map<String, dynamic>);
      if (k != null) setKeys[id] = k;
    }
    return splitPendingOps(
      all,
      issueRecordOnServer: (i) => withServer.contains(i.opId),
      onServer: serverIds.contains,
      setKeys: setKeys,
    );
  }

  @override
  Future<List<OutboxOp>> pendingOps({int afterSeq = 0, int limit = 100}) async {
    final split = await _splitPending(_db);
    return split.ready.where((o) => o.seq! > afterSeq).take(limit).toList();
  }

  @override
  Future<List<OutboxOp>> heldOps() async => (await _splitPending(_db)).held;

  @override
  Future<void> recordResult(OutboxOp op, OpResult result) {
    return _db.transaction((txn) async {
      final outcome = result.outcome;
      final id = op.recordId;

      // A refused change keeps the local record exactly as the owner entered it (and marked as unsent), so it stays
      // visible and later pulls cannot overwrite it. The server's own copy is kept separately in `server_data`.
      Future<void> keepLocal() async {
        if (id == null) return;
        await txn.update(
          'records',
          {'dirty': 1},
          where: 'entity = ? AND id = ?',
          whereArgs: [op.entity, id],
        );
      }

      Future<void> clearDirtyIfDone() async {
        if (id == null) return;
        final all = await _allOps(txn);
        final waiting = all.any(
          (o) =>
              o.entity == op.entity &&
              o.recordId == id &&
              (o.state == OpState.pending || isActiveIssue(o, all)),
        );
        if (!waiting) {
          await txn.update(
            'records',
            {'dirty': 0},
            where: 'entity = ? AND id = ?',
            whereArgs: [op.entity, id],
          );
        }
      }

      if (outcome == 'applied') {
        await txn.delete('outbox', where: 'op_id = ?', whereArgs: [op.opId]);
        final rev = result.rev;
        if (id != null && rev != null) {
          await txn.update(
            'outbox',
            {'base_rev': rev},
            where:
                "entity = ? AND record_id = ? AND state = 'pending' AND (base_rev IS NULL OR base_rev < ?)",
            whereArgs: [op.entity, id, rev],
          );
          final row = await _row(txn, op.entity, id);
          if (row != null && ((row['server_rev'] as int?) ?? 0) < rev) {
            await txn.update(
              'records',
              {'server_rev': rev},
              where: 'entity = ? AND id = ?',
              whereArgs: [op.entity, id],
            );
          }
        }
        final replaced = op.replacesOpId;
        if (replaced != null) {
          await _resolveChain(txn, replaced, 'applied', DateTime.now());
        }
        await clearDirtyIfDone();
      } else if (outcome == 'conflict') {
        await txn.update(
          'outbox',
          {
            'state': OpState.conflict.name,
            'error_code': result.issueCode ?? 'conflict_stale_rev',
            if (result.issueMessage != null) 'message': result.issueMessage,
          },
          where: 'op_id = ?',
          whereArgs: [op.opId],
        );
        await keepLocal();
      } else {
        // Rejected, or an echo of an earlier answer. Never sent again with this id: the server would only repeat
        // its first answer. Whether to retry is decided by `resubmitIssue` / `autoRecoverIssues`.
        await txn.update(
          'outbox',
          {
            'state': OpState.rejected.name,
            'attempts': op.attempts + 1,
            'error_code': result.issueCode,
            // A replay of an earlier refusal carries no message; keep the one already stored.
            if (result.issueMessage != null) 'message': result.issueMessage,
          },
          where: 'op_id = ?',
          whereArgs: [op.opId],
        );
        await keepLocal();
      }
    });
  }

  /// Marks [startOpId] and every earlier attempt it replaced as settled. Rows stay as history.
  Future<void> _resolveChain(
    DatabaseExecutor db,
    String startOpId,
    String resolution,
    DateTime now,
  ) async {
    String? cursor = startOpId;
    var guard = 0;
    while (cursor != null && guard++ < 100) {
      final rows = await db.query(
        'outbox',
        where: 'op_id = ?',
        whereArgs: [cursor],
        limit: 1,
      );
      if (rows.isEmpty) break;
      await db.update(
        'outbox',
        {
          'resolved_at': now.toUtc().toIso8601String(),
          'resolution': resolution,
        },
        where: 'op_id = ? AND resolved_at IS NULL',
        whereArgs: [cursor],
      );
      cursor = rows.first['replaces_op_id'] as String?;
    }
  }

  @override
  Future<void> applyPulled(List<PulledRow> rows, int nextRev) {
    return _db.transaction((txn) async {
      for (final row in rows) {
        final id = row.record['id'] as String?;
        if (id == null) continue;
        final existing = await _row(txn, row.entity, id);
        final storedRev = existing?['server_rev'] as int?;
        if (storedRev != null && row.rev < storedRev) continue;
        final dirty = (existing?['dirty'] as int? ?? 0) == 1;
        Map<String, dynamic> mergedData;
        if (dirty && existing != null) {
          mergedData = _decode(existing['data']);
        } else if (existing != null) {
          // Preserve local-only additive IT-09 fields if the server schema
          // does not return those keys yet; server values (including explicit
          // null) and deletions always win.
          mergedData = mergePulledLocalOnlyFields(
            row.entity,
            row.record,
            _decode(existing['data']),
          );
        } else {
          mergedData = row.record;
        }
        await _putRecord(
          txn,
          row.entity,
          id,
          serverRev: row.rev,
          serverData: jsonEncode(row.record),
          data: mergedData,
          dirty: dirty,
        );
      }
      await txn.insert('sync_state', {
        'key': 'last_rev',
        'value': '$nextRev',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<String?> _state(String key) async {
    final rows = await _db.query(
      'sync_state',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  @override
  Future<int> lastRev() async =>
      int.tryParse(await _state('last_rev') ?? '') ?? 0;

  @override
  Future<DateTime?> lastSyncAt() async {
    final v = await _state('last_sync_at');
    return v == null ? null : DateTime.tryParse(v);
  }

  @override
  Future<void> setLastSyncAt(DateTime time) async {
    await _db.insert('sync_state', {
      'key': 'last_sync_at',
      'value': time.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---- cached server insights ----

  @override
  Future<CachedInsight?> readInsight(String key) async {
    final rows = await _db.query(
      'insight_cache',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return CachedInsight(
      key: key,
      payload: rows.first['payload'] as String,
      fetchedAt: DateTime.parse(rows.first['fetched_at'] as String),
    );
  }

  @override
  Future<void> writeInsight(
    String key,
    String payload,
    DateTime fetchedAt,
  ) async {
    await _db.insert('insight_cache', {
      'key': key,
      'payload': payload,
      'fetched_at': fetchedAt.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<Map<String, Object?>?> liveWorkout(String sessionId) async {
    final rows = await _db.query('live_workout', where: 'session_id = ?', whereArgs: [sessionId], limit: 1);
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.first);
  }

  @override
  Future<void> saveLiveWorkout(String sessionId, Map<String, Object?> values, {DateTime? now}) async {
    final clean = {
      for (final e in values.entries)
        if (liveWorkoutColumns.contains(e.key)) e.key: e.value,
      'updated_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    };
    await _db.transaction((txn) async {
      await txn.insert(
        'live_workout',
        {'session_id': sessionId, 'updated_at': clean['updated_at']},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await txn.update('live_workout', clean, where: 'session_id = ?', whereArgs: [sessionId]);
    });
  }

  @override
  Future<void> clearLiveWorkout(String sessionId) async {
    await _db.delete('live_workout', where: 'session_id = ?', whereArgs: [sessionId]);
  }

  @override
  Future<void> clearInsights() async {
    await _db.delete('insight_cache');
  }

  // ---- export log ----

  @override
  Future<ExportLogEntry> addExportLog(ExportLogEntry entry) async {
    final id = await _db.insert('export_log', {
      'kind': entry.kind.wire,
      'label': entry.label,
      'file_path': entry.path,
      'size_bytes': entry.sizeBytes,
      'created_at': entry.createdAt.toUtc().toIso8601String(),
      'detail': entry.detailJson(),
    });
    return entry.withId(id);
  }

  @override
  Future<List<ExportLogEntry>> exportLog({int limit = 100}) async {
    final rows = await _db.query(
      'export_log',
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    return [
      for (final r in rows)
        if (ExportKind.fromWire(r['kind'] as String?) != null)
          ExportLogEntry(
            id: r['id'] as int,
            kind: ExportKind.fromWire(r['kind'] as String?)!,
            label: r['label'] as String,
            path: r['file_path'] as String,
            sizeBytes: r['size_bytes'] as int,
            createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
            detail: ExportLogEntry.detailFromJson(r['detail']),
          ),
    ];
  }

  @override
  Future<void> removeExportLog(int id) async {
    await _db.delete('export_log', where: 'id = ?', whereArgs: [id]);
  }

  // ---- status ----

  @override
  Future<int> pendingCount() async {
    final rows = await _db.rawQuery(
      "SELECT COUNT(*) AS c FROM outbox WHERE state = 'pending'",
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  @override
  Future<List<OutboxOp>> issues() async {
    final all = await _allOps(_db);
    return all.where((o) => isActiveIssue(o, all)).toList();
  }

  @override
  Future<int> issueCount() async => (await issues()).length;

  @override
  Future<IssueCounts> issueCounts() async {
    final all = await _allOps(_db);
    final active = all.where((o) => isActiveIssue(o, all)).toList();
    final split = await _splitPending(_db);
    return IssueCounts(
      pending: split.ready.length + split.waiting.length,
      held: split.held.length,
      rejected: active.where((o) => o.state == OpState.rejected).length,
      conflict: active.where((o) => o.state == OpState.conflict).length,
    );
  }

  /// Records [op] points to that the server cannot have yet: unknown here, or refused and not on the server.
  Future<List<String>> _missingRefs(
    DatabaseExecutor db,
    OutboxOp op,
    List<OutboxOp> all,
  ) async {
    final issues = all.where(
      (o) => isActiveIssue(o, all) && o.opId != op.opId,
    );
    final out = <String>[];
    for (final ref in refsOf(op).toSet()) {
      final rows = await db.query(
        'records',
        columns: ['server_rev'],
        where: 'id = ?',
        whereArgs: [ref],
        limit: 1,
      );
      final onServer = rows.isNotEmpty && rows.first['server_rev'] != null;
      final queued = all.any(
        (o) => o.state == OpState.pending && o.recordId == ref,
      );
      final blocked = issues.any((o) => o.recordId == ref);
      if (!onServer && !(queued && !blocked)) out.add(ref);
    }
    return out;
  }

  @override
  Future<IssueDetail?> issueDetail(String opId) async {
    final all = await _allOps(_db);
    final byId = {for (final o in all) o.opId: o};
    final op = byId[opId];
    if (op == null) return null;
    final history = <OutboxOp>[];
    var cursor = op.replacesOpId;
    while (cursor != null && history.length < 100) {
      final prev = byId[cursor];
      if (prev == null) break;
      history.add(prev);
      cursor = prev.replacesOpId;
    }
    final id = op.recordId;
    final row = id == null ? null : await _row(_db, op.entity, id);
    final serverData = row?['server_data'] as String?;
    final later =
        all
            .where(
              (o) =>
                  o.state == OpState.pending &&
                  ((o.entity == op.entity && id != null && o.recordId == id) ||
                      (id != null && refsOf(o).contains(id))),
            )
            .toList();
    return IssueDetail(
      op: op,
      history: history,
      local: row == null ? null : _decode(row['data']),
      cachedServer: serverData == null ? null : _decode(serverData),
      cachedServerRev: row?['server_rev'] as int?,
      laterOps: later,
      missingRefs: await _missingRefs(_db, op, all),
    );
  }

  Future<OutboxOp> _replaceIn(
    DatabaseExecutor txn,
    OutboxOp orig, {
    Map<String, dynamic>? payload,
    DateTime? now,
    String? newOpId,
  }) async {
    final id = orig.recordId;
    final prevRow = id == null ? null : await _row(txn, orig.entity, id);
    final stored = await _saveIn(
      txn,
      OutboxOp(
        opId: newOpId ?? newUuidV4(),
        entity: orig.entity,
        action: orig.action,
        recordId: orig.recordId,
        clientUpdatedAt: now ?? DateTime.now(),
        reason: orig.reason,
        payload: payload ?? orig.payload,
        replacesOpId: orig.opId,
      ),
    );
    // Later changes to the same record must be sent after the replacement, not before it.
    if (id != null) {
      final later = await txn.query(
        'outbox',
        where: "entity = ? AND record_id = ? AND state = 'pending' AND seq > ? AND seq < ?",
        whereArgs: [orig.entity, id, orig.seq, stored.seq],
        orderBy: 'seq ASC',
      );
      if (later.isNotEmpty && payload == null && prevRow != null) {
        // Keep newer pending edits intact in the local row instead of
        // reverting them to the older refused operation's payload.
        await _putRecord(
          txn,
          orig.entity,
          id,
          serverRev: prevRow['server_rev'] as int?,
          serverData: prevRow['server_data'] as String?,
          data: _decode(prevRow['data']),
          dirty: true,
        );
      }
      for (final r in later) {
        final max = Sqflite.firstIntValue(
          await txn.rawQuery('SELECT MAX(seq) FROM outbox'),
        );
        await txn.update(
          'outbox',
          {'seq': (max ?? 0) + 1},
          where: 'op_id = ?',
          whereArgs: [r['op_id']],
        );
      }
    }
    return stored;
  }

  @override
  Future<OutboxOp> resubmitIssue(
    String opId, {
    Map<String, dynamic>? payload,
    DateTime? now,
    String? newOpId,
  }) {
    return _db.transaction((txn) async {
      final all = await _allOps(txn);
      final byId = {for (final o in all) o.opId: o};
      final orig = byId[opId];
      if (orig == null) throw StateError('That issue no longer exists.');
      if (all.any((o) => o.replacesOpId == opId)) {
        throw StateError('This change is already being retried.');
      }
      if (orig.state == OpState.pending || orig.resolvedAt != null) {
        throw StateError('This issue is already settled.');
      }
      final id = orig.recordId;
      final row = id == null ? null : await _row(txn, orig.entity, id);
      final problem = resubmitProblem(
        orig,
        corrected: payload,
        depth: chainDepth(orig, byId),
        serverCopyKnown: row != null && row['server_rev'] != null,
        missingRefs: await _missingRefs(txn, orig, all),
      );
      if (problem != null) throw StateError(problem);
      return _replaceIn(txn, orig, payload: payload, now: now, newOpId: newOpId);
    });
  }

  @override
  Future<int> autoRecoverIssues({DateTime? now}) {
    return _db.transaction((txn) async {
      var made = 0;
      var all = await _allOps(txn);
      final candidates = all.where(
        (o) =>
            isActiveIssue(o, all) &&
            (issueKind(o) == IssueKind.reference || issueKind(o) == IssueKind.serverBehind || issueKind(o) == IssueKind.ordering),
      );
      final when = now ?? DateTime.now();
      for (final o in candidates.toList()) {
        all = await _allOps(txn);
        final byId = {for (final x in all) x.opId: x};
        if (!isActiveIssue(o, all)) continue;
        if (issueKind(o) == IssueKind.serverBehind) {
          if (!serverBehindDue(o, chainDepth(o, byId), when)) continue;
        } else if (issueKind(o) == IssueKind.ordering) {
          if (chainDepth(o, byId) + 1 >= maxReferenceRetries) continue;
        } else {
          if (chainDepth(o, byId) + 1 >= maxReferenceRetries) continue;
          if ((await _missingRefs(txn, o, all)).isNotEmpty) continue;
        }
        await _replaceIn(txn, o, now: now);
        made++;
      }
      return made;
    });
  }

  @override
  Future<int> rebuildMissingRecords({DateTime? now}) {
    return _db.transaction((txn) async {
      var made = 0;
      for (var round = 0; round < 8; round++) {
        final all = await _allOps(txn);
        final rows = await txn.rawQuery('SELECT id FROM records');
        final held = {for (final r in rows) r['id'] as String};
        final fresh = orphanRepairs(
          all,
          held.contains,
          newOpId: newUuidV4,
          now: now ?? DateTime.now(),
        );
        if (fresh.isEmpty) break;
        for (final op in fresh) {
          await _saveIn(txn, op);
          made++;
        }
      }
      return made;
    });
  }

  @override
  Future<void> discardIssue(
    String opId, {
    String resolution = 'discarded',
    DateTime? now,
  }) {
    return _db.transaction((txn) async {
      final all = await _allOps(txn);
      final orig = all.where((o) => o.opId == opId).firstOrNull;
      if (orig == null || !isActiveIssue(orig, all)) {
        throw StateError('This issue is already settled.');
      }
      final at = (now ?? DateTime.now()).toUtc().toIso8601String();
      await _resolveChain(txn, opId, resolution, now ?? DateTime.now());
      final id = orig.recordId;
      if (id == null) return;
      // A later edit that was refused is dropped alone: the earlier, still unsent create of the record stays queued.
      if (!discardsWholeRecord(orig, all)) return;
      // Changes queued after it for the same record are dropped with it. Their payloads stay as history.
      await txn.update(
        'outbox',
        {
          'state': OpState.rejected.name,
          'resolved_at': at,
          'resolution': 'discarded_with_parent',
          'error_code': 'discarded_with_parent',
        },
        where: "entity = ? AND record_id = ? AND state = 'pending'",
        whereArgs: [orig.entity, id],
      );
      final fresh = await _allOps(txn);
      final stillWaiting = fresh.any(
        (o) =>
            o.entity == orig.entity &&
            o.recordId == id &&
            (o.state == OpState.pending || isActiveIssue(o, fresh)),
      );
      if (stillWaiting) return;
      final row = await _row(txn, orig.entity, id);
      if (row == null) return;
      final serverData = row['server_data'] as String?;
      if (serverData == null) {
        await txn.delete(
          'records',
          where: 'entity = ? AND id = ?',
          whereArgs: [orig.entity, id],
        );
        await txn.delete(
          'record_refs',
          where: 'entity = ? AND id = ?',
          whereArgs: [orig.entity, id],
        );
      } else {
        await _putRecord(
          txn,
          orig.entity,
          id,
          serverRev: row['server_rev'] as int?,
          serverData: serverData,
          data: _decode(serverData),
          dirty: false,
        );
      }
    });
  }

  @override
  Future<void> dismissIssue(String opId) async {
    await _db.delete(
      'outbox',
      where: "op_id = ? AND state != 'pending'",
      whereArgs: [opId],
    );
  }

  @override
  Future<DateTime?> lastFullSyncAt() async {
    final v = await _state('last_full_sync_at');
    return v == null ? null : DateTime.tryParse(v);
  }

  @override
  Future<void> setLastFullSyncAt(DateTime time) async {
    await _db.insert('sync_state', {
      'key': 'last_full_sync_at',
      'value': time.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<String?> backupDatabase() async {
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '').substring(0, 14);
    final target = p.join(dir.path, 'shaktikram-phone-database-$stamp.db');
    // Earlier copies were only ever meant for sharing; each is a full copy of the database, so do not let them pile up.
    await removeTemporaryBackupCopies(dir.path);
    final file = File(target);
    if (await file.exists()) await file.delete();
    // 1. VACUUM INTO writes one consistent file that already includes anything still in the write-ahead log.
    var made = false;
    try {
      await _db.execute("VACUUM INTO '${target.replaceAll("'", "''")}'");
      made = true;
    } catch (_) {
      // Older SQLite: fall back to flushing the log and copying the files (below).
    }
    if (!made) {
      try {
        await _db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      } catch (_) {}
      await File(_db.path).copy(target);
      final wal = File('${_db.path}-wal');
      if (await wal.exists() && await wal.length() > 0) {
        await wal.copy('$target-wal');
      }
    }
    // 2. Prove the copy: open it on its own, check its integrity and that it holds as many records and changes.
    Database? copy;
    try {
      copy = await openDatabase(target, readOnly: false, singleInstance: false);
      final check = await copy.rawQuery('PRAGMA integrity_check');
      final ok = check.length == 1 && check.first.values.first == 'ok';
      final rec = Sqflite.firstIntValue(await copy.rawQuery('SELECT COUNT(*) FROM records')) ?? -1;
      final ops = Sqflite.firstIntValue(await copy.rawQuery('SELECT COUNT(*) FROM outbox')) ?? -1;
      final liveRec = Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM records')) ?? -2;
      final liveOps = Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM outbox')) ?? -2;
      if (!ok || rec != liveRec || ops != liveOps) {
        throw StateError('The database copy did not match the live database.');
      }
    } finally {
      await copy?.close();
    }
    // The copy is complete on its own; a leftover -wal from the fallback has been merged by opening it.
    final leftover = File('$target-wal');
    if (await leftover.exists() && await leftover.length() == 0) await leftover.delete();
    return target;
  }

  static const _tables = ['records', 'outbox', 'record_refs', 'insight_cache', 'export_log', 'live_workout', 'sync_state'];

  @override
  Future<DatabaseStats?> databaseStats() async {
    final pageSize = Sqflite.firstIntValue(await _db.rawQuery('PRAGMA page_size')) ?? 4096;
    final pageCount = Sqflite.firstIntValue(await _db.rawQuery('PRAGMA page_count')) ?? 0;
    final free = Sqflite.firstIntValue(await _db.rawQuery('PRAGMA freelist_count')) ?? 0;
    final rows = <String, int>{};
    for (final t in _tables) {
      rows[t] = Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM $t')) ?? 0;
    }
    final settled =
        Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM outbox WHERE resolved_at IS NOT NULL')) ?? 0;
    final file = File(_db.path);
    final wal = File('${_db.path}-wal');
    return DatabaseStats(
      fileBytes: await file.exists() ? await file.length() : pageSize * pageCount,
      walBytes: await wal.exists() ? await wal.length() : 0,
      pageSize: pageSize,
      pageCount: pageCount,
      freePages: free,
      rows: rows,
      settledHistory: settled,
    );
  }

  Future<bool> _integrityOk() async {
    final check = await _db.rawQuery('PRAGMA integrity_check');
    return check.length == 1 && check.first.values.first == 'ok';
  }

  Future<(int, int)> _counts() async => (
    Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM records')) ?? -1,
    Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM outbox')) ?? -1,
  );

  @override
  Future<CompactResult> compactDatabase() async {
    final before = await databaseStats();
    if (before == null) return const CompactResult(ran: false, message: 'Nothing to compact.');
    try {
      if (!await _integrityOk()) {
        return CompactResult(
          ran: false,
          message: 'The database check reported a problem, so nothing was changed. Make a database copy from Backup first.',
          bytesBefore: before.totalBytes,
          bytesAfter: before.totalBytes,
        );
      }
      final counts = await _counts();
      // Fold the log into the main file first so the sizes are honest and a rewrite starts from one file.
      try {
        await _db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      } catch (_) {}
      if (!before.worthCompacting) {
        try {
          await _db.rawQuery('PRAGMA optimize');
        } catch (_) {}
        final now = await databaseStats();
        return CompactResult(
          ran: false,
          message: 'Already compact: only ${formatBytes(before.reclaimableBytes)} is unused inside the file.',
          bytesBefore: before.totalBytes,
          bytesAfter: now?.totalBytes ?? before.totalBytes,
        );
      }
      await _db.execute('VACUUM');
      try {
        await _db.rawQuery('PRAGMA optimize');
      } catch (_) {}
      final ok = await _integrityOk();
      final after = await _counts();
      if (!ok || after != counts) {
        return CompactResult(
          ran: true,
          message: 'Compacting finished but the check afterwards did not match. Restore from a backup copy before going on.',
          bytesBefore: before.totalBytes,
          bytesAfter: (await databaseStats())?.totalBytes ?? 0,
        );
      }
      final now = await databaseStats();
      return CompactResult(
        ran: true,
        message: 'Compacted. Your records and pending changes were counted before and after and match.',
        bytesBefore: before.totalBytes,
        bytesAfter: now?.totalBytes ?? before.totalBytes,
      );
    } catch (_) {
      // SQLite rolls a failed VACUUM back, so the database is as it was.
      return CompactResult(
        ran: false,
        message: 'Could not compact (probably not enough free space on the phone). Nothing was changed.',
        bytesBefore: before.totalBytes,
        bytesAfter: before.totalBytes,
      );
    }
  }
}

/// Deletes the full database copies made for sharing (`shaktikram-phone-database-*.db`, and a leftover `-wal`) from
/// [directory]. Only files with that exact name pattern are touched. Returns how many files were removed.
Future<int> removeTemporaryBackupCopies(String directory) async {
  var removed = 0;
  final dir = Directory(directory);
  if (!await dir.exists()) return 0;
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is! File) continue;
    if (!isTemporaryBackupCopy(p.basename(entity.path))) continue;
    try {
      await entity.delete();
      removed++;
    } catch (_) {}
  }
  return removed;
}

/// True for the file names `backupDatabase` writes (and its `-wal` / `-journal` leftovers).
bool isTemporaryBackupCopy(String name) {
  return RegExp(r'^shaktikram-phone-database-\d{14}\.db(-wal|-shm|-journal)?$').hasMatch(name);
}
