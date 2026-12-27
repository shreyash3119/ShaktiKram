import '../auth/uuid.dart';
import '../backend/backend_error.dart';
import '../backend/backend_gateway.dart';
import '../db/local_store.dart';
import '../db/store_logic.dart' show isDeleted;
import '../db/sync_models.dart';
import 'server_capabilities.dart';

enum SyncOutcome {
  /// Everything sent and pulled.
  ok,

  /// The server could not be reached. Changes stay queued.
  offline,

  /// The server says this device was removed.
  revoked,

  /// The server answered with an error. Changes stay queued.
  error,

  /// The server does not know this device. The app registers it again and tries once more.
  notRegistered,

  /// The server refused the sign-in even after renewing it. Changes stay queued; retrying quickly will not help.
  authRequired,

  /// A sync is already running.
  busy,
}

class SyncReport {
  const SyncReport(
    this.outcome, {
    this.pushed = 0,
    this.pulled = 0,
    this.message,
  });

  final SyncOutcome outcome;

  /// Operations the server answered for (applied, refused or in conflict).
  final int pushed;

  /// Rows received.
  final int pulled;
  final String? message;

  bool get changedData => pushed > 0 || pulled > 0;
}

/// One round of sync: send queued changes, then fetch what changed on the server.
/// Knows nothing about screens or Riverpod.
class SyncEngine {
  SyncEngine({
    required this.store,
    required this.gateway,
    required this.deviceId,
    this.pushBatch = 100,
    this.pullPage = 200,
    this.capabilities = ServerCapabilities.legacy,
  });

  final LocalStore store;
  final BackendGateway gateway;

  /// The id of this device, or null before registration.
  final String? Function() deviceId;
  final int pushBatch;
  final int pullPage;

  /// Transport-level schema compatibility gate. Defaults strictly to
  /// [ServerCapabilities.legacy] so unsupported additive fields stay local
  /// and are never sent to unmigrated servers.
  final ServerCapabilities capabilities;

  bool _busy = false;

  /// Server-side columns the phone never authors; never copied into a completed change.
  static const _serverOwned = {'rev', 'server_rev', 'created_at', 'updated_at', 'deleted_at', 'user_id'};

  /// [op] ready to send. An `upsert` without a base revision is for a record the server has not confirmed, so it
  /// carries the whole local row (the change on top), not only the fields it touched. Anything else is unchanged.
  Future<OutboxOp> _complete(OutboxOp op) async {
    final id = op.recordId;
    if (op.action != 'upsert' || op.baseRev != null || id == null) return op;
    final local = await store.get(op.entity, id);
    if (local == null) return op;
    final merged = op.replacesOpId != null
        ? <String, dynamic>{
            ...op.payload,
            for (final e in local.entries)
              if (!_serverOwned.contains(e.key)) e.key: e.value,
            'id': id,
          }
        : <String, dynamic>{
            for (final e in local.entries)
              if (!_serverOwned.contains(e.key)) e.key: e.value,
            ...op.payload,
            'id': id,
          };
    if (op.entity == 'schedule_entries' && local['session_id'] != null) {
      // A later finish may already be visible locally while its session still
      // depends on this create. Keep the link and its status on the operation
      // that authored them, including when retrying a refused partial create.
      final detail = await store.issueDetail(op.opId);
      for (final later in detail?.laterOps ?? const <OutboxOp>[]) {
        if (later.entity != op.entity ||
            later.recordId != id ||
            later.seq! <= op.seq! ||
            later.action != 'upsert') {
          continue;
        }
        for (final field in const ['session_id', 'status']) {
          if (!later.payload.containsKey(field)) continue;
          if (op.payload.containsKey(field)) {
            merged[field] = op.payload[field];
          } else {
            merged.remove(field);
          }
        }
      }
    }
    return op.copyWith(payload: merged);
  }

  /// When an additive IT-09 server capability is enabled, queues minimal upsert
  /// patches for clean local records whose server copy still omits those fields.
  /// Never runs under [ServerCapabilities.legacy] and never duplicates queued ops.
  Future<void> _queueUnsentAdditiveFields() async {
    final existingPending = await store.pendingOps(afterSeq: 0, limit: 10000);
    final existingIssues = await store.issues();
    final held = await store.heldOps();
    final busy = <String>{
      for (final o in existingPending)
        if (o.recordId != null) '${o.entity}/${o.recordId}',
      for (final o in existingIssues)
        if (o.recordId != null) '${o.entity}/${o.recordId}',
      for (final o in held)
        if (o.recordId != null) '${o.entity}/${o.recordId}',
    };
    final entities = <String>[
      if (capabilities.supportsTypeConfirmedAt) 'exercises',
      if (capabilities.supportsCheckinOccurredAt) 'daily_checkins',
    ];
    final now = DateTime.now().toUtc();
    for (final entity in entities) {
      final rows = await store.list(entity);
      for (final local in rows) {
        final id = local['id'] as String?;
        if (id == null || isDeleted(local)) continue;
        if (busy.contains('$entity/$id')) continue;
        final server = await store.serverCopy(entity, id);
        if (server == null || isDeleted(server)) continue;
        final patch = capabilities.unsentAdditivePatch(entity, local, server);
        if (patch.isEmpty) continue;
        await store.saveLocal(
          OutboxOp(
            opId: newUuidV4(),
            entity: entity,
            action: 'upsert',
            recordId: id,
            clientUpdatedAt: now,
            reason: 'Sync newly supported fields',
            payload: <String, dynamic>{'id': id, ...patch},
          ),
        );
        busy.add('$entity/$id');
      }
    }
  }

  /// [onProgress] is told how many rows this round has received so far (useful for the first, large pull).
  Future<SyncReport> syncOnce({void Function(int pulled)? onProgress}) async {
    if (_busy) return const SyncReport(SyncOutcome.busy);
    _busy = true;
    var pushed = 0;
    var pulled = 0;
    try {
      final device = deviceId();
      if (device == null) {
        return const SyncReport(
          SyncOutcome.error,
          message: 'This device is not registered yet.',
        );
      }

      // 1. Push. Each pass sends at most one operation per record, so an edit never goes out in the same request
      // as the create it depends on (the edit needs the revision the create gets). The next pass is built after the
      // answers are stored, so the edit then carries the right base revision. An operation already tried in this
      // round (kept for retry) is not sent again until the next round.
      // A change refused only because a record it points to was missing gets a fresh replacement once that record
      // is known (never the same operation id again: the server would repeat its first answer).
      // A record lost from the phone while changes still point at it is rebuilt from its saved history first.
      await store.rebuildMissingRecords();
      await store.autoRecoverIssues();
      if (capabilities.hasAnyAdditiveSupport) {
        await _queueUnsentAdditiveFields();
      }
      final tried = <String>{};
      while (true) {
        final queued = await store.pendingOps(
          afterSeq: 0,
          limit: pushBatch * 20,
        );
        final batch = <OutboxOp>[];
        final records = <String>{};
        for (final op in queued) {
          final id = op.recordId;
          // The oldest queued operation of a record holds back the later ones, even while it waits for a retry.
          if (id != null && !records.add('${op.entity}/$id')) continue;
          if (tried.contains(op.opId)) continue;
          batch.add(op);
          if (batch.length >= pushBatch) break;
        }
        if (batch.isEmpty) break;
        tried.addAll(batch.map((o) => o.opId));
        // A change to a record the server has never confirmed is sent as the whole row: if its create is missing or
        // was refused, a partial change would be inserted by the server as a new row with columns missing.
        // Gate additive IT-09 fields on the wire copy ONLY so local records keep them intact.
        final wire = [
          for (final op in batch)
            await _complete(op).then(
              (full) => full.action == 'delete'
                  ? full
                  : full.copyWith(
                      payload: capabilities.gatePayload(
                        full.entity,
                        full.payload,
                      ),
                    ),
            ),
        ];
        final results = await gateway.applyOperations(
          deviceId: device,
          requestId: newUuidV4(),
          operations: wire,
        );
        final byId = {for (final r in results) r.opId: r};
        for (final op in batch) {
          final result = byId[op.opId];
          if (result == null) {
            continue;
          } // No answer: stays queued for the next round.
          // Deleting a record the server does not have leaves nothing to delete: the wish is already met.
          final gone = op.action == 'delete' && result.outcome == 'rejected' && result.errorCode == 'not_found';
          await store.recordResult(
            op,
            gone ? OpResult(opId: op.opId, result: 'applied') : result,
          );
          pushed++;
        }
      }

      // 2. Pull.
      var since = await store.lastRev();
      while (true) {
        final page = await gateway.pullChanges(
          deviceId: device,
          sinceRev: since,
          limit: pullPage,
        );
        if (page.nextRev <= since && page.rows.isEmpty) break;
        pulled += page.rows.length;
        await store.applyPulled(
          page.rows,
          page.nextRev > since ? page.nextRev : since,
        );
        onProgress?.call(pulled);
        if (!page.hasMore || page.nextRev <= since) break;
        since = page.nextRev;
      }

      final finished = DateTime.now().toUtc();
      await store.setLastSyncAt(finished);
      // A pull alone proves the connection, not that every change was accepted.
      if (await store.pendingCount() == 0 && await store.issueCount() == 0) {
        await store.setLastFullSyncAt(finished);
      }
      return SyncReport(SyncOutcome.ok, pushed: pushed, pulled: pulled);
    } on BackendError catch (e) {
      if (e.isDeviceRevoked) {
        return SyncReport(
          SyncOutcome.revoked,
          pushed: pushed,
          pulled: pulled,
          message: e.userMessage,
        );
      }
      if (e.isDeviceNotRegistered) {
        return SyncReport(
          SyncOutcome.notRegistered,
          pushed: pushed,
          pulled: pulled,
          message: e.userMessage,
        );
      }
      if (e.isUnreachable) {
        return SyncReport(SyncOutcome.offline, pushed: pushed, pulled: pulled);
      }
      if (e.isAuthRejected) {
        return SyncReport(
          SyncOutcome.authRequired,
          pushed: pushed,
          pulled: pulled,
          message: '${e.authCause} Your data is safe on this phone.',
        );
      }
      return SyncReport(
        SyncOutcome.error,
        pushed: pushed,
        pulled: pulled,
        message: e.userMessage,
      );
    } catch (_) {
      // An answer the app could not read, or a storage problem. Changes stay queued; the owner sees a sync problem.
      return SyncReport(
        SyncOutcome.error,
        pushed: pushed,
        pulled: pulled,
        message:
            'Sync stopped unexpectedly. Your changes are still saved on this phone.',
      );
    } finally {
      _busy = false;
    }
  }
}
