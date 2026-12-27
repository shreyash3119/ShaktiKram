import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shaktikram/core/backend/backend_gateway.dart';
import 'package:shaktikram/core/db/sqflite_local_store.dart';
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/sync/server_capabilities.dart';
import 'package:shaktikram/core/sync/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeGateway implements BackendGateway {
  final List<OutboxOp> sent = <OutboxOp>[];
  List<PulledRow> pullRows = const <PulledRow>[];
  OpResult Function(OutboxOp op)? onApply;
  int _rev = 0;

  @override
  Future<List<OpResult>> applyOperations({
    required String deviceId,
    required String requestId,
    required List<OutboxOp> operations,
  }) async {
    sent.addAll(operations);
    return <OpResult>[
      for (final op in operations)
        onApply != null
            ? onApply!(op)
            : OpResult(opId: op.opId, result: 'applied', rev: ++_rev),
    ];
  }

  @override
  Future<PullPage> pullChanges({
    required String deviceId,
    required int sinceRev,
    int limit = 200,
  }) async {
    final rows = pullRows;
    pullRows = const <PulledRow>[];
    final nextRev = rows.fold<int>(
      sinceRev,
      (m, r) => r.rev > m ? r.rev : m,
    );
    return PullPage(rows: rows, nextRev: nextRev, hasMore: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<(Directory, String)> newTempDb() async {
    final dir = await Directory.systemTemp.createTemp('skx_sqlite_it09_');
    addTearDown(() async {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });
    return (dir, p.join(dir.path, 'isolated_it09.db'));
  }

  test(
    'V2 disk-backed SQLite restart preserves all 5 IT-09 fields, nulls, preferences, and pending ops',
    () async {
      final (_, dbPath) = await newTempDb();
      final now = DateTime.utc(2026, 12, 24, 9, 30);

      var store = await SqfliteLocalStore.open(path: dbPath);

      // 1. profile_versions.preferences.sex (explicit value + unrelated prefs preserved)
      await store.saveLocal(
        OutboxOp(
          opId: 'op-prof-1',
          entity: 'profile_versions',
          action: 'new_version',
          recordId: 'pv-1',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'entity_id': 'profile-owner',
            'height_cm': 174.0,
            'preferences': <String, dynamic>{
              'theme': 'dark',
              'units': 'metric',
              'sex': 'M',
            },
          },
        ),
      );
      // Optional sex remains null without imputation on another version.
      await store.saveLocal(
        OutboxOp(
          opId: 'op-prof-null',
          entity: 'profile_versions',
          action: 'new_version',
          recordId: 'pv-null',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'entity_id': 'profile-optional',
            'height_cm': 170.0,
            'preferences': <String, dynamic>{'theme': 'light'},
          },
        ),
      );

      // 2. Standalone waist measurement (cm)
      await store.saveLocal(
        OutboxOp(
          opId: 'op-waist-1',
          entity: 'body_measurements',
          action: 'upsert',
          recordId: 'bm-waist-1',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'bm-waist-1',
            'measurement_type': 'waist',
            'value': 82.5,
            'unit': 'cm',
            'local_date': '2026-12-24',
            'occurred_at': now.toIso8601String(),
            'tz_offset_minutes': 330,
            'source': 'manual',
          },
        ),
      );

      // 3. exercises.type_confirmed_at (explicit vs historical null)
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ex-conf',
          entity: 'exercises',
          action: 'upsert',
          recordId: 'ex-confirmed',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ex-confirmed',
            'name': 'Back Squat',
            'exercise_type': 'weighted',
            'type_confirmed_at': '2026-12-24T09:30:00.000Z',
          },
        ),
      );
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ex-hist',
          entity: 'exercises',
          action: 'upsert',
          recordId: 'ex-historical',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ex-historical',
            'name': 'Legacy Lift',
            'exercise_type': 'weighted',
          },
        ),
      );

      // 4 & 5. daily_checkins.occurred_at + tz_offset_minutes (paired vs historical null)
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ci-paired',
          entity: 'daily_checkins',
          action: 'upsert',
          recordId: 'ci-paired',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ci-paired',
            'local_date': '2026-12-24',
            'energy': 4,
            'sleep_quality': 4,
            'occurred_at': '2026-12-24T04:00:00.000Z',
            'tz_offset_minutes': 330,
          },
        ),
      );
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ci-hist',
          entity: 'daily_checkins',
          action: 'upsert',
          recordId: 'ci-historical',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ci-historical',
            'local_date': '2026-12-20',
            'energy': 3,
            'occurred_at': null,
            'tz_offset_minutes': null,
            'created_at': '2026-12-21T10:00:00.000Z',
          },
        ),
      );

      final pendingBefore = await store.pendingCount();
      expect(pendingBefore, 7);

      // Close and reopen the SAME disk-backed SQLite file.
      await store.close();
      expect(File(dbPath).existsSync(), isTrue);
      store = await SqfliteLocalStore.open(path: dbPath);
      addTearDown(store.close);

      // Verify all 5 IT-09 fields, unrelated fields, nulls, and pending state.
      final pv = (await store.get('profile_versions', 'pv-1'))!;
      final prefs = Map<String, dynamic>.from(pv['preferences'] as Map);
      expect(prefs['sex'], 'M');
      expect(prefs['theme'], 'dark');
      expect(prefs['units'], 'metric');
      expect(pv['height_cm'], 174.0);

      final pvNull = (await store.get('profile_versions', 'pv-null'))!;
      final prefsNull = Map<String, dynamic>.from(pvNull['preferences'] as Map);
      expect(prefsNull.containsKey('sex'), isFalse);
      expect(prefsNull['theme'], 'light');

      final waist = (await store.get('body_measurements', 'bm-waist-1'))!;
      expect(waist['measurement_type'], 'waist');
      expect(waist['value'], 82.5);
      expect(waist['unit'], 'cm');
      expect(waist['local_date'], '2026-12-24');

      final exConf = (await store.get('exercises', 'ex-confirmed'))!;
      expect(exConf['name'], 'Back Squat');
      expect(exConf['type_confirmed_at'], '2026-12-24T09:30:00.000Z');

      final exHist = (await store.get('exercises', 'ex-historical'))!;
      expect(exHist['type_confirmed_at'], isNull);

      final ciPaired = (await store.get('daily_checkins', 'ci-paired'))!;
      expect(ciPaired['occurred_at'], '2026-12-24T04:00:00.000Z');
      expect(ciPaired['tz_offset_minutes'], 330);
      expect(ciPaired['local_date'], '2026-12-24');
      expect(ciPaired['energy'], 4);

      final ciHist = (await store.get('daily_checkins', 'ci-historical'))!;
      expect(ciHist['occurred_at'], isNull);
      expect(ciHist['tz_offset_minutes'], isNull);
      expect(ciHist['created_at'], '2026-12-21T10:00:00.000Z');

      expect(await store.pendingCount(), pendingBefore);
    },
  );

  test(
    'V3 SQLite sync lifecycle: legacy strip, pull preserve, restart, future capability sync, null/delete, retry preserve',
    () async {
      final (_, dbPath) = await newTempDb();
      final gw = _FakeGateway();
      final now = DateTime.utc(2026, 12, 24, 10, 0);

      var store = await SqfliteLocalStore.open(path: dbPath);
      var legacyEngine = SyncEngine(
        store: store,
        gateway: gw,
        deviceId: () => 'dev-sql-1',
        capabilities: ServerCapabilities.legacy,
      );

      // 1. Save records with valid IT-09 fields.
      await store.saveLocal(
        OutboxOp(
          opId: 'op-ex-1',
          entity: 'exercises',
          action: 'upsert',
          recordId: 'ex-1',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Bench Press',
            'exercise_type': 'weighted',
            'type_confirmed_at': '2026-12-24T10:00:00.000Z',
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
            'energy': 5,
            'occurred_at': '2026-12-24T10:00:00.000Z',
            'tz_offset_minutes': 330,
          },
        ),
      );

      // 2-7. Legacy sync strips unsupported keys, acks supported payload,
      // and clean pulls omitting unsupported keys preserve local-only values.
      gw.pullRows = const <PulledRow>[
        PulledRow(
          entity: 'exercises',
          rev: 1,
          record: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Bench Press',
            'exercise_type': 'weighted',
          },
        ),
        PulledRow(
          entity: 'daily_checkins',
          rev: 2,
          record: <String, dynamic>{
            'id': 'ci-1',
            'local_date': '2026-12-24',
            'energy': 5,
          },
        ),
      ];
      expect((await legacyEngine.syncOnce()).outcome, SyncOutcome.ok);
      expect(await store.pendingCount(), 0);

      final sentExLegacy = gw.sent.singleWhere((o) => o.entity == 'exercises');
      final sentCiLegacy =
          gw.sent.singleWhere((o) => o.entity == 'daily_checkins');
      expect(sentExLegacy.payload.containsKey('type_confirmed_at'), isFalse);
      expect(sentCiLegacy.payload.containsKey('occurred_at'), isFalse);
      expect(sentCiLegacy.payload.containsKey('tz_offset_minutes'), isFalse);

      expect(
        (await store.get('exercises', 'ex-1'))?['type_confirmed_at'],
        '2026-12-24T10:00:00.000Z',
      );
      expect(
        (await store.get('daily_checkins', 'ci-1'))?['occurred_at'],
        '2026-12-24T10:00:00.000Z',
      );
      expect(
        (await store.get('daily_checkins', 'ci-1'))?['tz_offset_minutes'],
        330,
      );

      // Legacy re-sync must produce zero ops (no endless retry loop).
      gw.sent.clear();
      expect((await legacyEngine.syncOnce()).outcome, SyncOutcome.ok);
      expect(gw.sent, isEmpty);

      // 8. Close and reopen disk-backed SQLite DB.
      await store.close();
      store = await SqfliteLocalStore.open(path: dbPath);
      addTearDown(store.close);
      expect(
        (await store.get('exercises', 'ex-1'))?['type_confirmed_at'],
        '2026-12-24T10:00:00.000Z',
      );
      expect(
        (await store.serverCopy('exercises', 'ex-1'))?.containsKey(
          'type_confirmed_at',
        ),
        isFalse,
      );

      // 9-11. Simulated future server capability transmits minimal patches.
      final futureEngine = SyncEngine(
        store: store,
        gateway: gw,
        deviceId: () => 'dev-sql-1',
        capabilities: const ServerCapabilities(
          supportsTypeConfirmedAt: true,
          supportsCheckinOccurredAt: true,
        ),
      );
      gw.pullRows = const <PulledRow>[
        PulledRow(
          entity: 'exercises',
          rev: 3,
          record: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Bench Press',
            'exercise_type': 'weighted',
            'type_confirmed_at': '2026-12-24T10:00:00.000Z',
          },
        ),
        PulledRow(
          entity: 'daily_checkins',
          rev: 4,
          record: <String, dynamic>{
            'id': 'ci-1',
            'local_date': '2026-12-24',
            'energy': 5,
            'occurred_at': '2026-12-24T10:00:00.000Z',
            'tz_offset_minutes': 330,
          },
        ),
      ];
      expect((await futureEngine.syncOnce()).outcome, SyncOutcome.ok);
      final sentExFuture = gw.sent.singleWhere((o) => o.entity == 'exercises');
      final sentCiFuture =
          gw.sent.singleWhere((o) => o.entity == 'daily_checkins');
      expect(sentExFuture.payload, <String, dynamic>{
        'id': 'ex-1',
        'type_confirmed_at': '2026-12-24T10:00:00.000Z',
      });
      expect(sentCiFuture.payload, <String, dynamic>{
        'id': 'ci-1',
        'occurred_at': '2026-12-24T10:00:00.000Z',
        'tz_offset_minutes': 330,
      });

      // 12. Subsequent sync converges with zero ops.
      gw.sent.clear();
      expect((await futureEngine.syncOnce()).outcome, SyncOutcome.ok);
      expect(gw.sent, isEmpty);

      // High-risk case A: explicit server null wins over local value.
      await store.applyPulled(const <PulledRow>[
        PulledRow(
          entity: 'exercises',
          rev: 5,
          record: <String, dynamic>{
            'id': 'ex-1',
            'name': 'Bench Press',
            'exercise_type': 'weighted',
            'type_confirmed_at': null,
          },
        ),
      ], 5);
      expect(
        (await store.get('exercises', 'ex-1'))?['type_confirmed_at'],
        isNull,
      );

      // High-risk case B: server deletion wins over local-only fields.
      await store.applyPulled(const <PulledRow>[
        PulledRow(
          entity: 'daily_checkins',
          rev: 6,
          record: <String, dynamic>{
            'id': 'ci-1',
            'deleted_at': '2026-12-25T00:00:00.000Z',
          },
        ),
      ], 6);
      final deleted = (await store.get('daily_checkins', 'ci-1'))!;
      expect(deleted['deleted_at'], '2026-12-25T00:00:00.000Z');
      expect(deleted.containsKey('occurred_at'), isFalse);
      expect(deleted.containsKey('tz_offset_minutes'), isFalse);

      // High-risk case C: retry of older refused create preserves newer pending edit.
      final retryEngine = SyncEngine(
        store: store,
        gateway: gw,
        deviceId: () => 'dev-sql-1',
        capabilities: ServerCapabilities.legacy,
      );
      await store.saveLocal(
        OutboxOp(
          opId: 'op-bm-create',
          entity: 'body_measurements',
          action: 'upsert',
          recordId: 'bm-retry',
          clientUpdatedAt: now,
          payload: <String, dynamic>{
            'id': 'bm-retry',
            'measurement_type': 'weight',
            'value': 78.0,
            'occurred_at': '2026-12-24T08:00:00.000Z',
          },
        ),
      );
      gw.onApply =
          (op) => OpResult(
            opId: op.opId,
            result: 'rejected',
            errorCode: 'internal_error',
          );
      await retryEngine.syncOnce();
      await store.saveLocal(
        OutboxOp(
          opId: 'op-bm-edit',
          entity: 'body_measurements',
          action: 'upsert',
          recordId: 'bm-retry',
          clientUpdatedAt: now.add(const Duration(minutes: 1)),
          payload: <String, dynamic>{'id': 'bm-retry', 'value': 79.0},
        ),
      );
      final issue = (await store.issues()).single;
      await store.resubmitIssue(issue.opId);
      expect(
        (await store.get('body_measurements', 'bm-retry'))?['value'],
        79.0,
      );
      gw.sent.clear();
      gw.onApply = (op) => OpResult(opId: op.opId, result: 'applied', rev: 10);
      await retryEngine.syncOnce();
      expect(gw.sent.first.payload['value'], 79.0);
      expect(gw.sent.first.payload['measurement_type'], 'weight');
    },
  );
}
