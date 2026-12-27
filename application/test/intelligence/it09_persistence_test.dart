import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/backend/backend_gateway.dart';
import 'package:shaktikram/core/db/store_logic.dart'
    show mergePulledLocalOnlyFields;
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/sync/server_capabilities.dart';
import 'package:shaktikram/core/sync/sync_engine.dart';

import '../support/memory_local_store.dart';

class _CapturingGateway implements BackendGateway {
  final List<OutboxOp> sent = <OutboxOp>[];
  List<PulledRow> pullRows = const <PulledRow>[];

  @override
  Future<List<OpResult>> applyOperations({
    required String deviceId,
    required String requestId,
    required List<OutboxOp> operations,
  }) async {
    sent.addAll(operations);
    return <OpResult>[
      for (final op in operations)
        OpResult(opId: op.opId, result: 'applied', rev: 1),
    ];
  }

  @override
  Future<PullPage> pullChanges({
    required String deviceId,
    required int sinceRev,
    int limit = 200,
  }) async =>
      PullPage(rows: pullRows, nextRev: sinceRev + 1, hasMore: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'SyncEngine strips unsupported IT-09 fields on wire while preserving them locally',
    () async {
      final store = MemoryLocalStore();
      final gw = _CapturingGateway();
      final engine = SyncEngine(
        store: store,
        gateway: gw,
        deviceId: () => 'dev-1',
        capabilities: ServerCapabilities.legacy,
      );

      final now = DateTime.utc(2026, 12, 24, 8, 30);
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ex',
          entity: 'exercises',
          action: 'upsert',
          recordId: 'ex-1',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Bench press',
            'exercise_type': 'weighted',
            'type_confirmed_at': now.toIso8601String(),
          },
        ),
      );
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ci',
          entity: 'daily_checkins',
          action: 'upsert',
          recordId: 'ci-1',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ci-1',
            'local_date': '2026-12-24',
            'energy': 4,
            'occurred_at': now.toIso8601String(),
            'tz_offset_minutes': 330,
          },
        ),
      );

      final report = await engine.syncOnce();
      expect(report.outcome, SyncOutcome.ok);
      expect(gw.sent, hasLength(2));

      final sentEx = gw.sent.singleWhere((o) => o.entity == 'exercises');
      final sentCi = gw.sent.singleWhere((o) => o.entity == 'daily_checkins');
      expect(sentEx.payload.containsKey('type_confirmed_at'), isFalse);
      expect(sentCi.payload.containsKey('occurred_at'), isFalse);
      expect(sentCi.payload.containsKey('tz_offset_minutes'), isFalse);

      // Local outbox payloads kept valid IT-09 values (not mutated before sending).
      expect(
        (await store.get('exercises', 'ex-1'))?['type_confirmed_at'],
        isNotNull,
      );
      expect(
        (await store.get('daily_checkins', 'ci-1'))?['occurred_at'],
        isNotNull,
      );
      expect(
        (await store.get('daily_checkins', 'ci-1'))?['tz_offset_minutes'],
        330,
      );
      expect(await store.pendingCount(), 0);
    },
  );

  test(
    'R4 lifecycle: legacy pull preserves local-only fields, server null/delete win, future capability syncs cleanly',
    () async {
      final store = MemoryLocalStore();
      final gw = _CapturingGateway();
      final legacyEngine = SyncEngine(
        store: store,
        gateway: gw,
        deviceId: () => 'dev-1',
        capabilities: ServerCapabilities.legacy,
      );
      final now = DateTime.utc(2026, 12, 24, 9, 0);

      // 1. Save records locally with additive IT-09 fields.
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ex-1',
          entity: 'exercises',
          action: 'upsert',
          recordId: 'ex-1',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Squat',
            'exercise_type': 'weighted',
            'type_confirmed_at': '2026-12-24T09:00:00.000Z',
          },
        ),
      );
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ci-1',
          entity: 'daily_checkins',
          action: 'upsert',
          recordId: 'ci-1',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ci-1',
            'local_date': '2026-12-24',
            'energy': 4,
            'occurred_at': '2026-12-24T09:00:00.000Z',
            'tz_offset_minutes': 330,
          },
        ),
      );

      // 2. Legacy sync strips additive keys; pull omits those keys.
      gw.pullRows = const <PulledRow>[
        PulledRow(
          entity: 'exercises',
          rev: 1,
          record: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Squat',
            'exercise_type': 'weighted',
          },
        ),
        PulledRow(
          entity: 'daily_checkins',
          rev: 1,
          record: <String, dynamic>{
            'id': 'ci-1',
            'local_date': '2026-12-24',
            'energy': 4,
          },
        ),
      ];
      expect((await legacyEngine.syncOnce()).outcome, SyncOutcome.ok);
      expect(await store.pendingCount(), 0);
      expect(
        (await store.get('exercises', 'ex-1'))?['type_confirmed_at'],
        '2026-12-24T09:00:00.000Z',
      );
      expect(
        (await store.get('daily_checkins', 'ci-1'))?['occurred_at'],
        '2026-12-24T09:00:00.000Z',
      );
      expect(
        (await store.get('daily_checkins', 'ci-1'))?['tz_offset_minutes'],
        330,
      );

      // 3. Re-sync under legacy produces zero outbound operations (no retry loop).
      gw.sent.clear();
      gw.pullRows = const <PulledRow>[];
      expect((await legacyEngine.syncOnce()).outcome, SyncOutcome.ok);
      expect(gw.sent, isEmpty);

      // 4. Simulated future capability flip queues & transmits minimal patches.
      final futureEngine = SyncEngine(
        store: store,
        gateway: gw,
        deviceId: () => 'dev-1',
        capabilities: const ServerCapabilities(
          supportsTypeConfirmedAt: true,
          supportsCheckinOccurredAt: true,
        ),
      );
      gw.pullRows = const <PulledRow>[
        PulledRow(
          entity: 'exercises',
          rev: 2,
          record: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Squat',
            'exercise_type': 'weighted',
            'type_confirmed_at': '2026-12-24T09:00:00.000Z',
          },
        ),
        PulledRow(
          entity: 'daily_checkins',
          rev: 2,
          record: <String, dynamic>{
            'id': 'ci-1',
            'local_date': '2026-12-24',
            'energy': 4,
            'occurred_at': '2026-12-24T09:00:00.000Z',
            'tz_offset_minutes': 330,
          },
        ),
      ];
      expect((await futureEngine.syncOnce()).outcome, SyncOutcome.ok);
      final sentEx = gw.sent.singleWhere((o) => o.entity == 'exercises');
      final sentCi = gw.sent.singleWhere((o) => o.entity == 'daily_checkins');
      expect(sentEx.payload, <String, dynamic>{
        'id': 'ex-1',
        'type_confirmed_at': '2026-12-24T09:00:00.000Z',
      });
      expect(sentCi.payload, <String, dynamic>{
        'id': 'ci-1',
        'occurred_at': '2026-12-24T09:00:00.000Z',
        'tz_offset_minutes': 330,
      });

      // 5. Subsequent sync under future capability is converged (zero ops sent).
      gw.sent.clear();
      gw.pullRows = const <PulledRow>[];
      expect((await futureEngine.syncOnce()).outcome, SyncOutcome.ok);
      expect(gw.sent, isEmpty);

      // 6. Explicit server null and server deletion both win over local values.
      final explicitNull = mergePulledLocalOnlyFields(
        'exercises',
        <String, dynamic>{'id': 'ex-1', 'type_confirmed_at': null},
        <String, dynamic>{
          'id': 'ex-1',
          'type_confirmed_at': '2026-12-24T09:00:00.000Z',
        },
      );
      expect(explicitNull.containsKey('type_confirmed_at'), isTrue);
      expect(explicitNull['type_confirmed_at'], isNull);

      final deletedRow = mergePulledLocalOnlyFields(
        'daily_checkins',
        <String, dynamic>{
          'id': 'ci-1',
          'deleted_at': '2026-12-25T00:00:00.000Z',
        },
        <String, dynamic>{
          'id': 'ci-1',
          'occurred_at': '2026-12-24T09:00:00.000Z',
          'tz_offset_minutes': 330,
        },
      );
      expect(deletedRow.containsKey('occurred_at'), isFalse);
      expect(deletedRow.containsKey('tz_offset_minutes'), isFalse);
    },
  );
}
