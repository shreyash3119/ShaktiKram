import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/backend/backend_error.dart';
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/sync/sync_engine.dart';

import 'support/fakes.dart';
import 'support/memory_local_store.dart';

OutboxOp _create(
  String id, {
  String entity = 'body_measurements',
  Map<String, dynamic>? payload,
}) => OutboxOp(
  opId: 'op-$id',
  entity: entity,
  action: 'upsert',
  recordId: id,
  clientUpdatedAt: DateTime.utc(2026, 11, 8, 7),
  payload: payload ?? {'id': id, 'measurement_type': 'weight', 'value': 78.0},
);

OutboxOp _edit(String id, String opId, double value) => OutboxOp(
  opId: opId,
  entity: 'body_measurements',
  action: 'upsert',
  recordId: id,
  clientUpdatedAt: DateTime.utc(2026, 11, 8, 8),
  payload: {'id': id, 'value': value},
);

void main() {
  _dependencyTests();
  late MemoryLocalStore store;
  late FakeGateway gateway;
  late SyncEngine engine;

  setUp(() {
    store = MemoryLocalStore();
    gateway = FakeGateway();
    engine = SyncEngine(
      store: store,
      gateway: gateway,
      deviceId: () => 'device-1',
    );
  });

  test('a saved change shows locally at once and is queued', () async {
    await store.saveLocal(_create('a'));
    expect((await store.get('body_measurements', 'a'))!['value'], 78.0);
    expect(await store.pendingCount(), 1);
    final op = (await store.pendingOps()).single;
    expect(op.seq, 1);
    expect(op.baseRev, isNull);
    expect(op.toWire()['op_id'], 'op-a');
    expect(op.toWire().containsKey('base_rev'), isFalse);
  });

  test(
    'applied: the queue empties and the record keeps its revision',
    () async {
      await store.saveLocal(_create('a'));
      gateway.onApply =
          (op) => OpResult(opId: op.opId, result: 'applied', rev: 7);
      final report = await engine.syncOnce();
      expect(report.outcome, SyncOutcome.ok);
      expect(report.pushed, 1);
      expect(await store.pendingCount(), 0);
      expect(await store.lastSyncAt(), isNotNull);
      await store.saveLocal(_edit('a', 'op-a2', 79.0));
      expect((await store.pendingOps()).single.baseRev, 7);
    },
  );

  test(
    'two queued edits of one record: the second takes the first one\'s new revision',
    () async {
      await store.saveLocal(_create('a'));
      await store.saveLocal(_edit('a', 'op-a2', 79.0));
      gateway.onApply =
          (op) => OpResult(
            opId: op.opId,
            result: 'applied',
            rev: op.opId == 'op-a' ? 3 : 4,
          );
      await engine.syncOnce();
      expect(await store.pendingCount(), 0);
      expect((await store.get('body_measurements', 'a'))!['value'], 79.0);
    },
  );

  test('a replay of an operation that was applied counts as applied', () async {
    await store.saveLocal(_create('a'));
    gateway.onApply =
        (op) => OpResult(
          opId: op.opId,
          result: 'duplicate',
          originalResult: 'applied',
          rev: 4,
        );
    await engine.syncOnce();
    expect(await store.pendingCount(), 0);
    expect(await store.issueCount(), 0);
  });

  test('a replay of an operation that was rejected stays rejected', () async {
    await store.saveLocal(_create('a'));
    gateway.onApply =
        (op) => OpResult(
          opId: op.opId,
          result: 'duplicate',
          originalResult: 'rejected',
          errorCode: 'validation_failed',
        );
    await engine.syncOnce();
    expect(await store.pendingCount(), 0);
    expect((await store.issues()).single.errorCode, 'validation_failed');
  });

  test(
    'a duplicate that changed nothing is not success: it is kept as an issue',
    () async {
      await store.applyPulled([
        const PulledRow(
          entity: 'body_measurements',
          rev: 5,
          record: {'id': 'a', 'value': 80.0},
        ),
      ], 5);
      await store.saveLocal(_edit('a', 'op-a2', 70.0));
      gateway.onApply =
          (op) => OpResult(opId: op.opId, result: 'duplicate', rev: 5);
      await engine.syncOnce();
      final issue = (await store.issues()).single;
      expect(issue.errorCode, 'duplicate_ignored');
      expect(issue.state, OpState.rejected);
      expect((await store.get('body_measurements', 'a'))!['value'], 70.0);
    },
  );

  test(
    'create then edit before the first sync: the edit goes out after the create, with its revision',
    () async {
      await store.saveLocal(_create('a'));
      await store.saveLocal(_edit('a', 'op-a2', 79.0));
      gateway.onApply =
          (op) => OpResult(
            opId: op.opId,
            result: 'applied',
            rev: op.opId == 'op-a' ? 3 : 4,
          );
      await engine.syncOnce();
      expect(gateway.sentBatches.length, 2);
      expect(gateway.sentBatches[0].map((o) => o.opId), ['op-a']);
      expect(gateway.sentBatches[1].single.opId, 'op-a2');
      expect(gateway.sentBatches[1].single.baseRev, 3);
      expect(await store.pendingCount(), 0);
    },
  );

  test('an edit is held while the create before it is refused', () async {
    await store.saveLocal(_create('a'));
    await store.saveLocal(_edit('a', 'op-a2', 79.0));
    gateway.onApply =
        (op) => OpResult(
          opId: op.opId,
          result: 'rejected',
          errorCode: 'reference_missing',
        );
    await engine.syncOnce();
    expect(gateway.sentBatches.expand((b) => b).map((o) => o.opId), ['op-a']);
    // The create is refused (an issue); the edit is held behind it, not lost.
    expect(await store.pendingCount(), 1);
    expect((await store.heldOps()).single.opId, 'op-a2');
    expect(await store.issueCount(), 1);
  });

  test('operations of different records go out together', () async {
    await store.saveLocal(_create('a'));
    await store.saveLocal(_create('b'));
    await engine.syncOnce();
    expect(gateway.sentBatches.length, 1);
    expect(gateway.sentBatches.single, hasLength(2));
  });

  test(
    'rejected: kept as an issue and the never-synced record stays on the phone',
    () async {
      await store.saveLocal(_create('a'));
      gateway.onApply =
          (op) => OpResult(
            opId: op.opId,
            result: 'rejected',
            errorCode: 'validation_failed',
            message: 'bad value',
          );
      await engine.syncOnce();
      expect(await store.pendingCount(), 0);
      expect(await store.issueCount(), 1);
      expect((await store.issues()).single.errorCode, 'validation_failed');
      expect(await store.get('body_measurements', 'a'), isNotNull);
      await store.dismissIssue('op-a');
      expect(await store.issueCount(), 0);
    },
  );

  test('conflict: the local change stays visible and the server copy is cached beside it', () async {
    await store.applyPulled([
      const PulledRow(
        entity: 'body_measurements',
        rev: 5,
        record: {'id': 'a', 'value': 80.0},
      ),
    ], 5);
    await store.saveLocal(_edit('a', 'op-a2', 70.0));
    expect((await store.get('body_measurements', 'a'))!['value'], 70.0);
    gateway.onApply =
        (op) => OpResult(
          opId: op.opId,
          result: 'conflict',
          errorCode: 'conflict_stale_rev',
        );
    await engine.syncOnce();
    expect((await store.get('body_measurements', 'a'))!['value'], 70.0);
    expect((await store.issueDetail('op-a2'))!.cachedServer!['value'], 80.0);
    expect((await store.issues()).single.state, OpState.conflict);
  });

  test(
    'reference_missing: never resent with the same id; replacements are made by the app, five attempts in all',
    () async {
      await store.saveLocal(_create('a'));
      gateway.onApply =
          (op) => OpResult(
            opId: op.opId,
            result: 'rejected',
            errorCode: 'reference_missing',
          );
      for (var i = 0; i < 8; i++) {
        await engine.syncOnce();
      }
      final sent = gateway.sentBatches.expand((b) => b).map((o) => o.opId).toList();
      expect(sent.length, 5);
      expect(sent.toSet().length, 5, reason: 'every attempt has its own operation id');
      expect(await store.pendingCount(), 0);
      expect(await store.issueCount(), 1);
    },
  );

  test('a retried operation is not sent twice in one round', () async {
    await store.saveLocal(_create('a'));
    gateway.onApply =
        (op) => OpResult(
          opId: op.opId,
          result: 'rejected',
          errorCode: 'reference_missing',
        );
    await engine.syncOnce();
    expect(gateway.sentBatches.length, 1);
  });

  test('offline: changes stay queued and nothing is lost', () async {
    await store.saveLocal(_create('a'));
    gateway.applyError = const BackendError.unreachable();
    final report = await engine.syncOnce();
    expect(report.outcome, SyncOutcome.offline);
    expect(await store.pendingCount(), 1);
    expect(await store.lastSyncAt(), isNull);
  });

  test('device_revoked is reported', () async {
    await store.saveLocal(_create('a'));
    gateway.applyError = const BackendError('device_revoked', 'removed');
    expect((await engine.syncOnce()).outcome, SyncOutcome.revoked);
  });

  test('other server errors keep the queue and report an error', () async {
    await store.saveLocal(_create('a'));
    gateway.applyError = const BackendError('internal_error', 'oops');
    final report = await engine.syncOnce();
    expect(report.outcome, SyncOutcome.error);
    expect(await store.pendingCount(), 1);
  });

  test('pull walks every page and stores the cursor', () async {
    gateway.pullPages.addAll([
      const PullPage(
        rows: [
          PulledRow(
            entity: 'body_measurements',
            rev: 2,
            record: {'id': 'x', 'value': 1.0},
          ),
          PulledRow(
            entity: 'body_measurements',
            rev: 3,
            record: {'id': 'y', 'value': 2.0},
          ),
        ],
        nextRev: 3,
        hasMore: true,
      ),
      const PullPage(
        rows: [
          PulledRow(
            entity: 'body_measurements',
            rev: 4,
            record: {'id': 'z', 'value': 3.0},
          ),
        ],
        nextRev: 4,
        hasMore: false,
      ),
    ]);
    final report = await engine.syncOnce();
    expect(report.pulled, 3);
    expect(gateway.pullSince, [0, 3]);
    expect(await store.lastRev(), 4);
    expect(await store.recordCount(), 3);
  });

  test(
    'pull does not overwrite an unsent local edit, and ignores older revisions',
    () async {
      await store.applyPulled([
        const PulledRow(
          entity: 'body_measurements',
          rev: 5,
          record: {'id': 'a', 'value': 80.0},
        ),
      ], 5);
      await store.saveLocal(_edit('a', 'op-a2', 70.0));
      await store.applyPulled([
        const PulledRow(
          entity: 'body_measurements',
          rev: 6,
          record: {'id': 'a', 'value': 81.0},
        ),
      ], 6);
      expect((await store.get('body_measurements', 'a'))!['value'], 70.0);
      await store.applyPulled([
        const PulledRow(
          entity: 'body_measurements',
          rev: 2,
          record: {'id': 'a', 'value': 1.0},
        ),
      ], 6);
      expect((await store.get('body_measurements', 'a'))!['value'], 70.0);
    },
  );

  test('a soft-deleted record is hidden from lists', () async {
    await store.applyPulled([
      const PulledRow(
        entity: 'body_measurements',
        rev: 2,
        record: {'id': 'a', 'value': 1.0, 'deleted_at': '2026-11-08T00:00:00Z'},
      ),
      const PulledRow(
        entity: 'body_measurements',
        rev: 3,
        record: {'id': 'b', 'value': 2.0},
      ),
    ], 3);
    expect((await store.list('body_measurements')).map((r) => r['id']), ['b']);
    expect(
      await store.list('body_measurements', includeDeleted: true),
      hasLength(2),
    );
  });

  test(
    'an unreadable server answer is a sync problem, not a crash, and keeps the queue',
    () async {
      await store.saveLocal(_create('a'));
      gateway.onApply = (op) => throw StateError('bad answer');
      final report = await engine.syncOnce();
      expect(report.outcome, SyncOutcome.error);
      expect(await store.pendingCount(), 1);
      gateway.onApply =
          (op) => OpResult(opId: op.opId, result: 'applied', rev: 2);
      expect((await engine.syncOnce()).outcome, SyncOutcome.ok);
      expect(await store.pendingCount(), 0);
    },
  );

  test(
    'a device the server does not know is reported so it can be registered again',
    () async {
      await store.saveLocal(_create('a'));
      gateway.applyError = const BackendError(
        'unauthorized',
        'device is not registered',
      );
      final report = await engine.syncOnce();
      expect(report.outcome, SyncOutcome.notRegistered);
      expect(await store.pendingCount(), 1);
    },
  );

  test(
    'a refused sign-in is reported as such, keeps the queue, and is not a re-registration',
    () async {
      await store.saveLocal(_create('a'));
      gateway.applyError = const BackendError('unauthorized', 'JWT expired');
      final report = await engine.syncOnce();
      expect(report.outcome, SyncOutcome.authRequired);
      expect(report.message, contains('expired'));
      expect(report.message, contains('safe on this phone'));
      expect(await store.pendingCount(), 1);
    },
  );

  test(
    'first download: every page is stored, and progress is reported page by page',
    () async {
      gateway.pullPages.addAll([
        const PullPage(
          rows: [
            PulledRow(entity: 'muscles', rev: 1, record: {'id': 'm1'}),
            PulledRow(entity: 'exercises', rev: 2, record: {'id': 'e1'}),
          ],
          nextRev: 2,
          hasMore: true,
        ),
        const PullPage(
          rows: [
            PulledRow(entity: 'goals', rev: 3, record: {'id': 'g1'}),
          ],
          nextRev: 3,
          hasMore: false,
        ),
      ]);
      final progress = <int>[];
      final report = await engine.syncOnce(onProgress: progress.add);
      expect(report.outcome, SyncOutcome.ok);
      expect(progress, [2, 3]);
      expect(await store.get('muscles', 'm1'), isNotNull);
      expect(await store.get('exercises', 'e1'), isNotNull);
      expect(await store.get('goals', 'g1'), isNotNull);
    },
  );

  test(
    'first download interrupted halfway: finished pages are kept and the next sync continues after them',
    () async {
      gateway.pullPages.addAll([
        const PullPage(
          rows: [
            PulledRow(entity: 'muscles', rev: 1, record: {'id': 'm1'}),
          ],
          nextRev: 1,
          hasMore: true,
        ),
        const PullPage(
          rows: [
            PulledRow(entity: 'goals', rev: 2, record: {'id': 'g1'}),
          ],
          nextRev: 2,
          hasMore: false,
        ),
      ]);
      gateway.failPullAtCall = 2;
      expect((await engine.syncOnce()).outcome, SyncOutcome.offline);
      expect(await store.lastRev(), 1);
      expect(await store.get('muscles', 'm1'), isNotNull);
      expect(await store.get('goals', 'g1'), isNull);

      gateway.failPullAtCall = null;
      expect((await engine.syncOnce()).outcome, SyncOutcome.ok);
      expect(gateway.pullSince, [0, 1]);
      expect(await store.get('goals', 'g1'), isNotNull);
      expect(await store.lastRev(), 2);
    },
  );

  test('a pull with nothing new leaves the cursor where it was', () async {
    await store.applyPulled([
      const PulledRow(entity: 'goals', rev: 9, record: {'id': 'g1'}),
    ], 9);
    gateway.pullPages.add(const PullPage(rows: [], nextRev: 9, hasMore: false));
    await engine.syncOnce();
    expect(await store.lastRev(), 9);
    expect(gateway.pullSince, [9]);
  });

  test('a change to a record the server never confirmed is sent as the whole row', () async {
    await store.saveLocal(
      _create('a', payload: {'id': 'a', 'measurement_type': 'weight', 'value': 78.0, 'occurred_at': 't1'}),
    );
    // The create is refused with a retryable error, then a partial edit arrives: it must not go out alone.
    gateway.onApply = (op) => OpResult(opId: op.opId, result: 'rejected', errorCode: 'internal_error');
    await engine.syncOnce();
    await store.saveLocal(_edit('a', 'op-a2', 79.0));
    // The replacement of the refused create carries the whole row, including the edit made after it.
    gateway.onApply = (op) => OpResult(opId: op.opId, result: 'applied', rev: 3);
    final issue = (await store.issues()).single;
    await store.resubmitIssue(issue.opId);
    gateway.sentBatches.clear();
    await engine.syncOnce();
    final all = gateway.sentBatches.expand((b) => b).toList();
    expect(all.first.payload['measurement_type'], 'weight');
    expect(all.first.payload['occurred_at'], 't1');
    expect(all.first.payload['value'], 79.0);
  });

  test('a change to a confirmed record stays as small as it was', () async {
    await store.saveLocal(_create('a'));
    gateway.onApply = (op) => OpResult(opId: op.opId, result: 'applied', rev: 7);
    await engine.syncOnce();
    await store.saveLocal(_edit('a', 'op-a2', 79.0));
    gateway.sentBatches.clear();
    await engine.syncOnce();
    expect(gateway.sentBatches.expand((b) => b).single.payload, {'id': 'a', 'value': 79.0});
  });

  test('deleting a record the server does not have counts as done', () async {
    await store.applyPulled([
      const PulledRow(entity: 'body_measurements', rev: 4, record: {'id': 'a', 'value': 1.0}),
    ], 4);
    await store.saveLocal(
      OutboxOp(
        opId: 'op-del',
        entity: 'body_measurements',
        action: 'delete',
        recordId: 'a',
        clientUpdatedAt: DateTime.utc(2026, 11, 8, 9),
      ),
    );
    gateway.onApply = (op) => OpResult(
      opId: op.opId,
      result: 'rejected',
      errorCode: 'not_found',
      message: 'not_found: body_measurements a does not exist',
    );
    await engine.syncOnce();
    expect(await store.pendingCount(), 0);
    expect(await store.issueCount(), 0);
  });

  test('a refused delete for another reason is still shown', () async {
    await store.saveLocal(_create('a'));
    gateway.onApply = (op) => OpResult(opId: op.opId, result: 'applied', rev: 2);
    await engine.syncOnce();
    await store.saveLocal(
      OutboxOp(
        opId: 'op-del',
        entity: 'body_measurements',
        action: 'delete',
        recordId: 'a',
        clientUpdatedAt: DateTime.utc(2026, 11, 8, 9),
      ),
    );
    gateway.onApply = (op) => OpResult(opId: op.opId, result: 'rejected', errorCode: 'validation_failed');
    await engine.syncOnce();
    expect(await store.issueCount(), 1);
  });

  test('without a device id the round reports an error', () async {
    final noDevice = SyncEngine(
      store: store,
      gateway: gateway,
      deviceId: () => null,
    );
    expect((await noDevice.syncOnce()).outcome, SyncOutcome.error);
  });
}

// Added with the dependency-order change: a parent and its children are not sent together.
void _dependencyTests() {
  const sid = '00000000-0000-4000-8000-0000000000a1';
  const eid = '00000000-0000-4000-8000-0000000000b1';
  late MemoryLocalStore store;
  late FakeGateway gateway;
  late SyncEngine engine;

  OutboxOp op(String opId, String entity, String id, Map<String, dynamic> p) => OutboxOp(
    opId: opId,
    entity: entity,
    action: 'upsert',
    recordId: id,
    clientUpdatedAt: DateTime.utc(2026, 12, 1),
    payload: {'id': id, ...p},
  );

  setUp(() {
    store = MemoryLocalStore();
    gateway = FakeGateway();
    engine = SyncEngine(store: store, gateway: gateway, deviceId: () => 'device-1');
  });

  group('dependency order', () {
    const schedule = '00000000-0000-4000-8000-0000000000c1';
    const oldSet = '00000000-0000-4000-8000-0000000000d1';
    const liveSet = '00000000-0000-4000-8000-0000000000d2';
    const slot = {'session_exercise_id': eid, 'set_number': 1};

    test('offline workout sends each foreign key after its parent exists', () async {
      await store.saveLocalAll([
        op('plan', 'schedule_entries', schedule, {'local_date': '2026-12-01'}),
        op('start', 'workout_sessions', sid, {'schedule_entry_id': schedule, 'status': 'in_progress'}),
        op('exercise', 'session_exercises', eid, {'session_id': sid}),
        op('old', 'sets', oldSet, slot),
        OutboxOp(opId: 'delete', entity: 'sets', action: 'delete', recordId: oldSet, clientUpdatedAt: DateTime.utc(2026)),
        op('live', 'sets', liveSet, slot),
        op('finish', 'workout_sessions', sid, {'status': 'completed'}),
        op('link', 'schedule_entries', schedule, {'session_id': sid, 'status': 'completed'}),
      ]);
      // The server committed the plan, but the phone missed its answer.
      gateway.onApply = (o) => throw const BackendError.unreachable();
      expect((await engine.syncOnce()).outcome, SyncOutcome.offline);
      final firstAttempt = gateway.sentBatches.single.single.toWire();
      gateway.sentBatches.clear();
      var rev = 1;
      gateway.onApply = (o) => o.opId == 'plan'
          ? OpResult(opId: o.opId, result: 'duplicate', originalResult: 'applied', rev: 1)
          : OpResult(opId: o.opId, result: 'applied', rev: ++rev);
      expect((await engine.syncOnce()).pushed, 8);
      expect(gateway.sentBatches.map((b) => b.map((o) => o.opId)), [
        ['plan'], ['start'], ['finish', 'link'], ['exercise'], ['old'], ['delete', 'live'],
      ]);
      final sent = {for (final o in gateway.sentBatches.expand((b) => b)) o.opId: o};
      expect(sent['plan']!.toWire(), firstAttempt);
      expect(sent['plan']!.payload, {'id': schedule, 'local_date': '2026-12-01'});
      expect(sent['start']!.payload['schedule_entry_id'], schedule);
      expect(sent['link']!.baseRev, 1);
      expect(sent['link']!.payload, {'id': schedule, 'session_id': sid, 'status': 'completed'});
      expect(sent['finish']!.baseRev, 2);
      expect(sent['delete']!.baseRev, 6);
      expect((await store.list('sets')).map((r) => r['id']), [liveSet]);
      expect(await store.issueCount(), 0);
      expect((await engine.syncOnce()).pushed, 0);
      expect(rev, 8);
    });

    test('replacement of a deleted set releases its number before a live set reuses it', () async {
      await store.saveLocal(op('old', 'sets', oldSet, slot));
      gateway.onApply = (o) => OpResult(opId: o.opId, result: 'rejected', errorCode: 'internal_error');
      await engine.syncOnce();
      await store.saveLocalAll([
        OutboxOp(opId: 'delete', entity: 'sets', action: 'delete', recordId: oldSet, clientUpdatedAt: DateTime.utc(2026)),
        op('live', 'sets', liveSet, slot),
      ]);
      await store.resubmitIssue('old', newOpId: 'retry');
      gateway.sentBatches.clear();
      gateway.onApply = (o) => OpResult(opId: o.opId, result: 'applied', rev: 3);
      expect((await engine.syncOnce()).pushed, 3);
      expect(gateway.sentBatches.expand((b) => b).map((o) => o.opId), ['retry', 'delete', 'live']);
      expect((await store.list('sets')).map((r) => r['id']), [liveSet]);
      expect(await store.issueCount(), 0);
    });

    test('replacement create keeps its planned status and later edit keeps its revision', () async {
      await store.saveLocal(op('plan', 'schedule_entries', schedule, {'status': 'planned'}));
      gateway.onApply = (o) => OpResult(opId: o.opId, result: 'rejected', errorCode: 'internal_error');
      await engine.syncOnce();
      await store.saveLocalAll([
        op('start', 'workout_sessions', sid, {'schedule_entry_id': schedule}),
        op('link', 'schedule_entries', schedule, {'status': 'completed', 'session_id': sid, 'notes': 'latest'}),
      ]);
      await store.resubmitIssue('plan', newOpId: 'retry');
      gateway.sentBatches.clear();
      gateway.onApply = (o) => OpResult(opId: o.opId, result: 'applied', rev: 7);
      expect((await engine.syncOnce()).pushed, 3);
      final sent = gateway.sentBatches.expand((b) => b).toList();
      expect(sent.map((o) => o.opId), ['retry', 'start', 'link']);
      expect(sent.first.replacesOpId, 'plan');
      expect(sent.first.payload, {'id': schedule, 'status': 'planned', 'notes': 'latest'});
      expect(sent.last.baseRev, 7);
      expect((await store.get('schedule_entries', schedule))!['status'], 'completed');
      expect(await store.issueCount(), 0);
    });

    test('a child goes out in the pass after its parent, not with it', () async {
      await store.saveLocal(op('op-s', 'workout_sessions', sid, {}));
      await store.saveLocal(op('op-e', 'session_exercises', eid, {'session_id': sid}));
      await engine.syncOnce();
      expect(gateway.sentBatches.map((b) => b.map((o) => o.opId).toList()), [
        ['op-s'],
        ['op-e'],
      ]);
      expect(await store.pendingCount(), 0);
    });

    test('a refused parent is not followed by its child in the same request', () async {
      await store.saveLocal(op('op-s', 'workout_sessions', sid, {}));
      await store.saveLocal(op('op-e', 'session_exercises', eid, {'session_id': sid}));
      gateway.onApply = (o) => OpResult(opId: o.opId, result: 'rejected', errorCode: 'validation_failed');
      await engine.syncOnce();
      expect(gateway.sentBatches.expand((b) => b).map((o) => o.opId), ['op-s']);
      expect((await store.heldOps()).single.opId, 'op-e');
      final counts = await store.issueCounts();
      expect((counts.pending, counts.held, counts.rejected), (0, 1, 1));
    });
  });
}
