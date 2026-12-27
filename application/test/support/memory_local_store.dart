import 'package:shaktikram/core/auth/uuid.dart';
import 'package:shaktikram/core/db/export_log.dart';
import 'package:shaktikram/core/db/insight_cache.dart';
import 'package:shaktikram/core/db/local_store.dart';
import 'package:shaktikram/core/db/storage_stats.dart';
import 'package:shaktikram/core/db/store_logic.dart';
import 'package:shaktikram/core/db/sync_models.dart';

class _Rec {
  _Rec({
    this.serverRev,
    this.serverData,
    required this.data,
    this.dirty = false,
  });
  int? serverRev;
  Map<String, dynamic>? serverData;
  Map<String, dynamic> data;
  bool dirty;
}

/// Same rules as the SQLite store, in memory. For tests.
class MemoryLocalStore implements LocalStore {
  final Map<String, _Rec> _records = {};
  final List<OutboxOp> _outbox = [];
  final Map<String, Map<String, Object?>> _live = {};
  int _seq = 0;
  int _lastRev = 0;
  DateTime? _lastSync;

  String _key(String entity, String id) => '$entity/$id';

  @override
  Future<Map<String, dynamic>?> get(String entity, String id) async =>
      _records[_key(entity, id)]?.data;

  @override
  Future<Map<String, dynamic>?> serverCopy(String entity, String id) async {
    final s = _records[_key(entity, id)]?.serverData;
    return s == null ? null : Map<String, dynamic>.from(s);
  }

  @override
  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String? localDate,
    bool includeDeleted = false,
    int? limit,
  }) async {
    final out = <Map<String, dynamic>>[];
    _records.forEach((key, rec) {
      if (!key.startsWith('$entity/')) return;
      if (!includeDeleted && isDeleted(rec.data)) return;
      if (localDate != null && localDateOf(rec.data) != localDate) return;
      out.add(rec.data);
    });
    out.sort(compareNewestFirst);
    return limit == null || out.length <= limit ? out : out.sublist(0, limit);
  }

  @override
  Future<List<Map<String, dynamic>>> serverCopiesByRef(String entity, String field, String refId) async => [
    for (final e in _records.entries)
      if (e.key.startsWith('$entity/') && e.value.serverData != null && (e.value.data[field] == refId || e.value.serverData![field] == refId))
        e.value.serverData!,
  ];

  @override
  Future<List<Map<String, dynamic>>> listByRef(
    String entity,
    String field,
    String refId, {
    bool includeDeleted = false,
  }) async {
    final out = <Map<String, dynamic>>[];
    _records.forEach((key, rec) {
      if (!key.startsWith('$entity/')) return;
      if (!includeDeleted && isDeleted(rec.data)) return;
      if (rec.data[field] == refId) out.add(rec.data);
    });
    out.sort(compareNewestFirst);
    return out;
  }

  @override
  Future<int> recordCount() async =>
      _records.values.where((r) => !isDeleted(r.data)).length;

  @override
  Future<void> clearSyncedData() async {
    if (_outbox.any((o) => o.state == OpState.pending || isActiveIssue(o, _outbox))) {
      throw StateError('Changes are still waiting to sync. Nothing was cleared.');
    }
    _records.clear();
    _lastRev = 0;
    _lastSync = null;
  }

  @override
  Future<OutboxOp> saveLocal(OutboxOp op) async {
    final id = op.recordId;
    final existing = id == null ? null : _records[_key(op.entity, id)];
    final baseRev = op.baseRev ?? existing?.serverRev;
    final stored = op.copyWith(seq: ++_seq, baseRev: baseRev);
    _outbox.add(stored);
    if (id != null && op.action == 'new_version') {
      final entityId = op.payload['entity_id'];
      final siblings = <Map<String, dynamic>>[
        if (entityId is String)
          for (final e in _records.entries)
            if (e.key.startsWith('${op.entity}/') &&
                !isDeleted(e.value.data) &&
                e.key != _key(op.entity, id) &&
                e.value.data['entity_id'] == entityId)
              e.value.data,
      ];
      _records[_key(op.entity, id)] = _Rec(
        serverRev: null,
        serverData: null,
        data: overlayNewVersion(siblings, id, op.payload, op.clientUpdatedAt),
        dirty: true,
      );
    }
    if (id != null && op.action != 'new_version') {
      final next =
          op.action == 'delete'
              ? (existing == null
                  ? null
                  : overlayDelete(existing.data, op.clientUpdatedAt))
              : overlayUpsert(existing?.data, id, op.payload);
      if (next != null) {
        _records[_key(op.entity, id)] = _Rec(
          serverRev: existing?.serverRev,
          serverData: existing?.serverData,
          data: next,
          dirty: true,
        );
      }
    }
    return stored;
  }

  @override
  Future<List<OutboxOp>> saveLocalAll(List<OutboxOp> ops) async => [
    for (final op in ops) await saveLocal(op),
  ];

  PendingSplit _split() {
    bool serverHas(OutboxOp i) =>
        i.recordId != null && _records[_key(i.entity, i.recordId!)]?.serverRev != null;
    final serverIds = {
      for (final e in _records.entries)
        if (e.value.serverRev != null) e.key.substring(e.key.indexOf('/') + 1),
    };
    final setKeys = <String, String>{};
    for (final o in _outbox) {
      if (o.state != OpState.pending || o.entity != 'sets' || o.action != 'delete' || o.recordId == null) continue;
      final r = _records['sets/${o.recordId}'];
      final k = r == null ? null : setNumberKey(r.data);
      if (k != null) setKeys[o.recordId!] = k;
    }
    return splitPendingOps(_outbox, issueRecordOnServer: serverHas, onServer: serverIds.contains, setKeys: setKeys);
  }

  @override
  Future<List<OutboxOp>> pendingOps({int afterSeq = 0, int limit = 100}) async =>
      (_split().ready.where((o) => o.seq! > afterSeq).toList()..sort((a, b) => a.seq!.compareTo(b.seq!)))
          .take(limit)
          .toList();

  @override
  Future<List<OutboxOp>> heldOps() async => _split().held;

  void _resolveChain(String startOpId, String resolution, DateTime now) {
    String? cursor = startOpId;
    var guard = 0;
    while (cursor != null && guard++ < 100) {
      final i = _outbox.indexWhere((o) => o.opId == cursor);
      if (i < 0) break;
      final o = _outbox[i];
      if (o.resolvedAt == null) _outbox[i] = _withResolution(o, now, resolution);
      cursor = o.replacesOpId;
    }
  }

  OutboxOp _withResolution(OutboxOp o, DateTime at, String resolution, {OpState? state, String? code}) =>
      OutboxOp(
        seq: o.seq,
        opId: o.opId,
        entity: o.entity,
        action: o.action,
        recordId: o.recordId,
        baseRev: o.baseRev,
        clientUpdatedAt: o.clientUpdatedAt,
        reason: o.reason,
        payload: o.payload,
        state: state ?? o.state,
        attempts: o.attempts,
        errorCode: code ?? o.errorCode,
        message: o.message,
        replacesOpId: o.replacesOpId,
        resolvedAt: at,
        resolution: resolution,
      );

  @override
  Future<void> recordResult(OutboxOp op, OpResult result) async {
    final index = _outbox.indexWhere((o) => o.opId == op.opId);
    if (index < 0) return;
    final outcome = result.outcome;
    final id = op.recordId;
    void keepLocal() {
      if (id != null) _records[_key(op.entity, id)]?.dirty = true;
    }

    if (outcome == 'applied') {
      _outbox.removeAt(index);
      final rev = result.rev;
      if (id != null && rev != null) {
        for (var i = 0; i < _outbox.length; i++) {
          final o = _outbox[i];
          if (o.entity == op.entity &&
              o.recordId == id &&
              o.state == OpState.pending &&
              (o.baseRev == null || o.baseRev! < rev)) {
            _outbox[i] = o.copyWith(baseRev: rev);
          }
        }
        final rec = _records[_key(op.entity, id)];
        if (rec != null && (rec.serverRev ?? 0) < rev) rec.serverRev = rev;
      }
      if (op.replacesOpId != null) {
        _resolveChain(op.replacesOpId!, 'applied', DateTime.now());
      }
      if (id != null) {
        final left = _outbox.any(
          (o) =>
              o.entity == op.entity &&
              o.recordId == id &&
              (o.state == OpState.pending || isActiveIssue(o, _outbox)),
        );
        if (!left) _records[_key(op.entity, id)]?.dirty = false;
      }
    } else if (outcome == 'conflict') {
      _outbox[index] = _outbox[index].copyWith(
        state: OpState.conflict,
        errorCode: result.issueCode ?? 'conflict_stale_rev',
        message: result.issueMessage,
      );
      keepLocal();
    } else {
      _outbox[index] = _outbox[index].copyWith(
        state: OpState.rejected,
        attempts: op.attempts + 1,
        errorCode: result.issueCode,
        message: result.issueMessage,
      );
      keepLocal();
    }
  }

  @override
  Future<void> applyPulled(List<PulledRow> rows, int nextRev) async {
    for (final row in rows) {
      final id = row.record['id'] as String?;
      if (id == null) continue;
      final existing = _records[_key(row.entity, id)];
      if (existing?.serverRev != null && row.rev < existing!.serverRev!) {
        continue;
      }
      final dirty = existing?.dirty ?? false;
      final mergedData =
          dirty && existing != null
              ? existing.data
              : existing != null
              ? mergePulledLocalOnlyFields(row.entity, row.record, existing.data)
              : Map<String, dynamic>.from(row.record);
      _records[_key(row.entity, id)] = _Rec(
        serverRev: row.rev,
        serverData: Map<String, dynamic>.from(row.record),
        data: mergedData,
        dirty: dirty,
      );
    }
    _lastRev = nextRev;
  }

  @override
  Future<int> lastRev() async => _lastRev;

  @override
  Future<DateTime?> lastSyncAt() async => _lastSync;

  @override
  Future<void> setLastSyncAt(DateTime time) async => _lastSync = time;

  final Map<String, CachedInsight> _insights = {};

  @override
  Future<CachedInsight?> readInsight(String key) async => _insights[key];

  @override
  Future<void> writeInsight(
    String key,
    String payload,
    DateTime fetchedAt,
  ) async =>
      _insights[key] = CachedInsight(
        key: key,
        payload: payload,
        fetchedAt: fetchedAt.toUtc(),
      );

  @override
  Future<void> clearInsights() async => _insights.clear();

  final List<ExportLogEntry> _exportLog = [];
  int _exportLogId = 0;

  @override
  Future<ExportLogEntry> addExportLog(ExportLogEntry entry) async {
    final saved = entry.withId(++_exportLogId);
    _exportLog.add(saved);
    return saved;
  }

  @override
  Future<List<ExportLogEntry>> exportLog({int limit = 100}) async {
    final sorted = [..._exportLog]..sort((a, b) {
      final c = b.createdAt.compareTo(a.createdAt);
      return c != 0 ? c : (b.id ?? 0).compareTo(a.id ?? 0);
    });
    return sorted.take(limit).toList();
  }

  @override
  Future<void> removeExportLog(int id) async =>
      _exportLog.removeWhere((e) => e.id == id);

  @override
  Future<int> pendingCount() async =>
      _outbox.where((o) => o.state == OpState.pending).length;

  @override
  Future<List<OutboxOp>> issues() async =>
      _outbox.where((o) => isActiveIssue(o, _outbox)).toList();

  @override
  Future<int> issueCount() async => (await issues()).length;

  @override
  Future<IssueCounts> issueCounts() async {
    final active = _outbox.where((o) => isActiveIssue(o, _outbox)).toList();
    final split = _split();
    return IssueCounts(
      pending: split.ready.length + split.waiting.length,
      held: split.held.length,
      rejected: active.where((o) => o.state == OpState.rejected).length,
      conflict: active.where((o) => o.state == OpState.conflict).length,
    );
  }

  List<String> _missingRefs(OutboxOp op) {
    final issues = _outbox.where((o) => isActiveIssue(o, _outbox) && o.opId != op.opId);
    final out = <String>[];
    for (final ref in refsOf(op).toSet()) {
      final onServer = _records.entries.any((e) => e.key.endsWith('/$ref') && e.value.serverRev != null);
      final queued = _outbox.any((o) => o.state == OpState.pending && o.recordId == ref);
      final blocked = issues.any((o) => o.recordId == ref);
      if (!onServer && !(queued && !blocked)) out.add(ref);
    }
    return out;
  }

  @override
  Future<IssueDetail?> issueDetail(String opId) async {
    final byId = {for (final o in _outbox) o.opId: o};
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
    final rec = id == null ? null : _records[_key(op.entity, id)];
    return IssueDetail(
      op: op,
      history: history,
      local: rec?.data,
      cachedServer: rec?.serverData,
      cachedServerRev: rec?.serverRev,
      laterOps: [
        for (final o in _outbox)
          if (o.state == OpState.pending &&
              id != null &&
              ((o.entity == op.entity && o.recordId == id) || refsOf(o).contains(id)))
            o,
      ],
      missingRefs: _missingRefs(op),
    );
  }

  Future<OutboxOp> _replace(OutboxOp orig, {Map<String, dynamic>? payload, DateTime? now, String? newOpId}) async {
    final id = orig.recordId;
    final prevRec = id == null ? null : _records[_key(orig.entity, id)];
    final prevData = prevRec == null ? null : Map<String, dynamic>.from(prevRec.data);
    final stored = await saveLocal(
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
    if (id != null) {
      final later = _outbox
          .where((o) =>
              o.state == OpState.pending &&
              o.entity == orig.entity &&
              o.recordId == id &&
              o.seq! > orig.seq! &&
              o.seq! < stored.seq!)
          .toList();
      if (later.isNotEmpty && payload == null && prevData != null) {
        // Keep newer pending edits intact in the local row instead of
        // reverting them to the older refused operation's payload.
        _records[_key(orig.entity, id)]?.data = prevData;
      }
      for (final o in later) {
        final i = _outbox.indexWhere((x) => x.opId == o.opId);
        _outbox[i] = o.copyWith(seq: ++_seq);
      }
      // The SQLite store reads the outbox in sequence order after resequencing.
      _outbox.sort((a, b) => a.seq!.compareTo(b.seq!));
    }
    return stored;
  }

  @override
  Future<OutboxOp> resubmitIssue(String opId, {Map<String, dynamic>? payload, DateTime? now, String? newOpId}) async {
    final byId = {for (final o in _outbox) o.opId: o};
    final orig = byId[opId];
    if (orig == null) throw StateError('That issue no longer exists.');
    if (_outbox.any((o) => o.replacesOpId == opId)) throw StateError('This change is already being retried.');
    if (orig.state == OpState.pending || orig.resolvedAt != null) throw StateError('This issue is already settled.');
    final id = orig.recordId;
    final rec = id == null ? null : _records[_key(orig.entity, id)];
    final problem = resubmitProblem(
      orig,
      corrected: payload,
      depth: chainDepth(orig, byId),
      serverCopyKnown: rec?.serverRev != null,
      missingRefs: _missingRefs(orig),
    );
    if (problem != null) throw StateError(problem);
    return _replace(orig, payload: payload, now: now, newOpId: newOpId);
  }

  @override
  Future<Map<String, Object?>?> liveWorkout(String sessionId) async {
    final row = _live[sessionId];
    return row == null ? null : Map<String, Object?>.from(row);
  }

  @override
  Future<void> saveLiveWorkout(String sessionId, Map<String, Object?> values, {DateTime? now}) async {
    final row = _live.putIfAbsent(sessionId, () => {'session_id': sessionId});
    for (final e in values.entries) {
      if (liveWorkoutColumns.contains(e.key)) row[e.key] = e.value;
    }
    row['updated_at'] = (now ?? DateTime.now()).toUtc().toIso8601String();
  }

  @override
  Future<void> clearLiveWorkout(String sessionId) async => _live.remove(sessionId);

  @override
  Future<int> autoRecoverIssues({DateTime? now}) async {
    var made = 0;
    final when = now ?? DateTime.now();
    for (final o in _outbox
        .where(
          (o) =>
              isActiveIssue(o, _outbox) &&
              (issueKind(o) == IssueKind.reference || issueKind(o) == IssueKind.serverBehind || issueKind(o) == IssueKind.ordering),
        )
        .toList()) {
      if (!isActiveIssue(o, _outbox)) continue;
      final byId = {for (final x in _outbox) x.opId: x};
      if (issueKind(o) == IssueKind.serverBehind) {
        if (!serverBehindDue(o, chainDepth(o, byId), when)) continue;
      } else if (issueKind(o) == IssueKind.ordering) {
        if (chainDepth(o, byId) + 1 >= maxReferenceRetries) continue;
      } else {
        if (chainDepth(o, byId) + 1 >= maxReferenceRetries) continue;
        if (_missingRefs(o).isNotEmpty) continue;
      }
      await _replace(o, now: now);
      made++;
    }
    return made;
  }

  @override
  Future<int> rebuildMissingRecords({DateTime? now}) async {
    var made = 0;
    for (var round = 0; round < 8; round++) {
      final held = {for (final r in _records.values) r.data['id'] as String?};
      final fresh = orphanRepairs(
        List.of(_outbox),
        (id) => held.contains(id),
        newOpId: newUuidV4,
        now: now ?? DateTime.now(),
      );
      if (fresh.isEmpty) break;
      for (final op in fresh) {
        await saveLocal(op);
        made++;
      }
    }
    return made;
  }

  @override
  Future<void> discardIssue(String opId, {String resolution = 'discarded', DateTime? now}) async {
    final orig = _outbox.where((o) => o.opId == opId).firstOrNull;
    if (orig == null || !isActiveIssue(orig, _outbox)) throw StateError('This issue is already settled.');
    final at = now ?? DateTime.now();
    final whole = discardsWholeRecord(orig, List.of(_outbox));
    _resolveChain(opId, resolution, at);
    final id = orig.recordId;
    if (id == null || !whole) return;
    for (var i = 0; i < _outbox.length; i++) {
      final o = _outbox[i];
      if (o.entity == orig.entity && o.recordId == id && o.state == OpState.pending) {
        _outbox[i] = _withResolution(o, at, 'discarded_with_parent', state: OpState.rejected, code: 'discarded_with_parent');
      }
    }
    final waiting = _outbox.any(
      (o) => o.entity == orig.entity && o.recordId == id && (o.state == OpState.pending || isActiveIssue(o, _outbox)),
    );
    if (waiting) return;
    final rec = _records[_key(orig.entity, id)];
    if (rec == null) return;
    if (rec.serverData == null) {
      _records.remove(_key(orig.entity, id));
    } else {
      rec.data = Map<String, dynamic>.from(rec.serverData!);
      rec.dirty = false;
    }
  }

  @override
  Future<void> dismissIssue(String opId) async =>
      _outbox.removeWhere((o) => o.opId == opId && o.state != OpState.pending);

  DateTime? _lastFull;

  @override
  Future<DateTime?> lastFullSyncAt() async => _lastFull;

  @override
  Future<void> setLastFullSyncAt(DateTime time) async => _lastFull = time;

  @override
  Future<String?> backupDatabase() async => null;

  @override
  Future<DatabaseStats?> databaseStats() async => null;

  @override
  Future<CompactResult> compactDatabase() async => const CompactResult(ran: false, message: 'Not a file database.');
}
