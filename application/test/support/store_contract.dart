import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/db/local_store.dart';
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/db/store_logic.dart';
String uid(int n) =>
    '00000000-0000-4000-8000-${n.toRadixString(16).padLeft(12, '0')}';

PulledRow pulled(String entity, int rev, Map<String, dynamic> record) =>
    PulledRow(entity: entity, rev: rev, record: record);

OutboxOp op(
  String opId,
  String entity,
  String id,
  Map<String, dynamic> payload, {
  String action = 'upsert',
}) => OutboxOp(
  opId: opId,
  entity: entity,
  action: action,
  recordId: id,
  clientUpdatedAt: DateTime.utc(2026, 11, 10, 9),
  payload: payload,
);

/// The rules every [LocalStore] must follow. Run against the in-memory store in `flutter test` and against SQLite on a
/// phone in `integration_test`.
void runStoreContract(String name, Future<LocalStore> Function() create) {
  group('LocalStore contract: $name', () {
    late LocalStore store;
    setUp(() async => store = await create());

    test('pulled records can be read back, by id and as a list', () async {
      await store.applyPulled([
        pulled('exercises', 2, {'id': uid(1), 'name': 'Bench Press'}),
        pulled('exercises', 3, {'id': uid(2), 'name': 'Squat'}),
        pulled('muscles', 4, {'id': uid(3), 'name': 'Chest'}),
      ], 4);
      expect((await store.get('exercises', uid(1)))!['name'], 'Bench Press');
      expect(await store.get('exercises', uid(3)), isNull);
      expect(await store.list('exercises'), hasLength(2));
      expect(await store.list('muscles'), hasLength(1));
      expect(await store.recordCount(), 3);
      expect(await store.lastRev(), 4);
    });

    test(
      'lists are newest first, can be limited and can be cut to one day',
      () async {
        await store.applyPulled([
          pulled('body_measurements', 2, {
            'id': uid(1),
            'occurred_at': '2026-11-08T07:00:00Z',
            'local_date': '2026-11-08',
            'value': 1,
          }),
          pulled('body_measurements', 3, {
            'id': uid(2),
            'occurred_at': '2026-11-10T07:00:00Z',
            'local_date': '2026-11-10',
            'value': 3,
          }),
          pulled('body_measurements', 4, {
            'id': uid(3),
            'occurred_at': '2026-11-09T07:00:00Z',
            'local_date': '2026-11-09',
            'value': 2,
          }),
        ], 4);
        expect((await store.list('body_measurements')).map((r) => r['value']), [
          3,
          2,
          1,
        ]);
        expect(
          (await store.list(
            'body_measurements',
            limit: 2,
          )).map((r) => r['value']),
          [3, 2],
        );
        expect(
          (await store.list(
            'body_measurements',
            localDate: '2026-11-09',
          )).map((r) => r['value']),
          [2],
        );
      },
    );

    test('soft-deleted records are hidden unless asked for', () async {
      await store.applyPulled([
        pulled('goals', 2, {
          'id': uid(1),
          'deleted_at': '2026-11-09T00:00:00Z',
        }),
        pulled('goals', 3, {'id': uid(2)}),
      ], 3);
      expect((await store.list('goals')).map((r) => r['id']), [uid(2)]);
      expect(await store.list('goals', includeDeleted: true), hasLength(2));
      expect(await store.recordCount(), 1);
    });

    test('records are found by the records they link to', () async {
      await store.applyPulled([
        pulled('sets', 2, {
          'id': uid(1),
          'session_exercise_id': uid(100),
          'occurred_at': '2026-11-10T07:00:00Z',
        }),
        pulled('sets', 3, {
          'id': uid(2),
          'session_exercise_id': uid(100),
          'occurred_at': '2026-11-10T07:05:00Z',
        }),
        pulled('sets', 4, {
          'id': uid(3),
          'session_exercise_id': uid(101),
          'occurred_at': '2026-11-10T07:10:00Z',
        }),
      ], 4);
      final found = await store.listByRef(
        'sets',
        'session_exercise_id',
        uid(100),
      );
      expect(found.map((r) => r['id']), [uid(2), uid(1)]);
      expect(
        await store.listByRef('sets', 'session_exercise_id', uid(999)),
        isEmpty,
      );
      expect(await store.listByRef('sets', 'session_id', uid(100)), isEmpty);
    });

    test(
      'a record that moves to another parent is found under the new one only',
      () async {
        await store.applyPulled([
          pulled('session_exercises', 2, {
            'id': uid(1),
            'session_id': uid(100),
          }),
        ], 2);
        await store.applyPulled([
          pulled('session_exercises', 5, {
            'id': uid(1),
            'session_id': uid(101),
          }),
        ], 5);
        expect(
          await store.listByRef('session_exercises', 'session_id', uid(100)),
          isEmpty,
        );
        expect(
          await store.listByRef('session_exercises', 'session_id', uid(101)),
          hasLength(1),
        );
      },
    );

    test(
      'deleted children are hidden from link lookups unless asked for',
      () async {
        await store.applyPulled([
          pulled('sets', 2, {
            'id': uid(1),
            'session_exercise_id': uid(100),
            'deleted_at': '2026-11-10T00:00:00Z',
          }),
          pulled('sets', 3, {'id': uid(2), 'session_exercise_id': uid(100)}),
        ], 3);
        expect(
          await store.listByRef('sets', 'session_exercise_id', uid(100)),
          hasLength(1),
        );
        expect(
          await store.listByRef(
            'sets',
            'session_exercise_id',
            uid(100),
            includeDeleted: true,
          ),
          hasLength(2),
        );
      },
    );

    test(
      'a local save shows at once, is queued with the last known revision, and keeps its order number',
      () async {
        await store.applyPulled([
          pulled('goals', 7, {'id': uid(1), 'title': 'Cut'}),
        ], 7);
        final saved = await store.saveLocal(
          op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'Cut to 75'}),
        );
        expect(saved.baseRev, 7);
        expect(saved.seq, isNotNull);
        expect((await store.get('goals', uid(1)))!['title'], 'Cut to 75');
        expect(await store.pendingCount(), 1);
        final second = await store.saveLocal(
          op('op-2', 'goals', uid(2), {'id': uid(2), 'title': 'New'}),
        );
        expect(second.seq! > saved.seq!, isTrue);
        expect(second.baseRev, isNull);
        expect((await store.pendingOps()).map((o) => o.opId), ['op-1', 'op-2']);
        expect(
          (await store.pendingOps(afterSeq: saved.seq!)).map((o) => o.opId),
          ['op-2'],
        );
      },
    );

    test(
      'several changes saved together are all stored and queued in order, each seeing the one before',
      () async {
        final saved = await store.saveLocalAll([
          op('op-1', 'goals', uid(1), {
            'id': uid(1),
            'title': 'A',
            'type': 'weight',
          }),
          op('op-2', 'goals', uid(1), {'id': uid(1), 'title': 'B'}),
          op('op-3', 'goals', uid(2), {'id': uid(2), 'title': 'C'}),
        ]);
        expect(
          saved.map((o) => o.seq).toList(),
          [1, 2, 3].map((n) => saved.first.seq! + n - 1).toList(),
        );
        expect((await store.pendingOps()).map((o) => o.opId), [
          'op-1',
          'op-2',
          'op-3',
        ]);
        final merged = (await store.get('goals', uid(1)))!;
        expect((merged['title'], merged['type']), ('B', 'weight'));
        expect(await store.get('goals', uid(2)), isNotNull);
      },
    );

    test(
      'a pull does not overwrite an unsent local edit, and ignores older revisions',
      () async {
        await store.applyPulled([
          pulled('goals', 5, {'id': uid(1), 'title': 'Server'}),
        ], 5);
        await store.saveLocal(
          op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'Mine'}),
        );
        await store.applyPulled([
          pulled('goals', 6, {'id': uid(1), 'title': 'Server 2'}),
        ], 6);
        expect((await store.get('goals', uid(1)))!['title'], 'Mine');
        await store.applyPulled([
          pulled('goals', 2, {'id': uid(1), 'title': 'Old'}),
        ], 6);
        expect((await store.get('goals', uid(1)))!['title'], 'Mine');
      },
    );

    test(
      'applied: the change leaves the queue and the next edit uses the new revision',
      () async {
        final saved = await store.saveLocal(
          op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'A'}),
        );
        await store.recordResult(
          saved,
          const OpResult(opId: 'op-1', result: 'applied', rev: 9),
        );
        expect(await store.pendingCount(), 0);
        final next = await store.saveLocal(
          op('op-2', 'goals', uid(1), {'id': uid(1), 'title': 'B'}),
        );
        expect(next.baseRev, 9);
      },
    );

    test(
      'a pending second edit takes the revision the first one received',
      () async {
        final first = await store.saveLocal(
          op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'A'}),
        );
        await store.saveLocal(
          op('op-2', 'goals', uid(1), {'id': uid(1), 'title': 'B'}),
        );
        await store.recordResult(
          first,
          const OpResult(opId: 'op-1', result: 'applied', rev: 4),
        );
        expect((await store.pendingOps()).single.baseRev, 4);
      },
    );

    test(
      'rejected: kept as an issue, and the record stays on the phone as entered (never silently reverted)',
      () async {
        final created = await store.saveLocal(
          op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'A'}),
        );
        await store.recordResult(
          created,
          const OpResult(
            opId: 'op-1',
            result: 'rejected',
            errorCode: 'validation_failed',
            message: 'no',
          ),
        );
        expect((await store.get('goals', uid(1)))!['title'], 'A');
        expect(await store.issueCount(), 1);
        expect((await store.issues()).single.state, OpState.rejected);
        expect((await store.issues()).single.payload['title'], 'A');

        await store.applyPulled([
          pulled('goals', 5, {'id': uid(2), 'title': 'Server'}),
        ], 5);
        final edit = await store.saveLocal(
          op('op-2', 'goals', uid(2), {'id': uid(2), 'title': 'Mine'}),
        );
        await store.recordResult(
          edit,
          const OpResult(
            opId: 'op-2',
            result: 'rejected',
            errorCode: 'validation_failed',
          ),
        );
        // The local intent stays visible; the server's copy is kept next to it.
        expect((await store.get('goals', uid(2)))!['title'], 'Mine');
        final detail = (await store.issueDetail('op-2'))!;
        expect(detail.cachedServer!['title'], 'Server');
        expect(detail.cachedServerRev, 5);

        await store.dismissIssue('op-1');
        expect(await store.issueCount(), 1);
      },
    );

    test('a pull never overwrites a record that has an unresolved issue, but updates the server copy', () async {
      await store.applyPulled([pulled('goals', 5, {'id': uid(1), 'title': 'S1'})], 5);
      final edit = await store.saveLocal(op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'Mine'}));
      await store.recordResult(
        edit,
        const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'validation_failed'),
      );
      await store.applyPulled([pulled('goals', 9, {'id': uid(1), 'title': 'S2'})], 9);
      expect((await store.get('goals', uid(1)))!['title'], 'Mine');
      final d = (await store.issueDetail('op-1'))!;
      expect((d.cachedServer!['title'], d.cachedServerRev), ('S2', 9));
    });

    test(
      'conflict: the local change is kept as an issue and the server copy is cached beside it',
      () async {
        await store.applyPulled([
          pulled('goals', 5, {'id': uid(1), 'title': 'Server'}),
        ], 5);
        final edit = await store.saveLocal(
          op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'Mine'}),
        );
        await store.recordResult(
          edit,
          const OpResult(
            opId: 'op-1',
            result: 'conflict',
            errorCode: 'conflict_stale_rev',
          ),
        );
        expect((await store.get('goals', uid(1)))!['title'], 'Mine');
        expect((await store.issueDetail('op-1'))!.cachedServer!['title'], 'Server');
        expect((await store.issues()).single.state, OpState.conflict);
        expect((await store.issueCounts()).conflict, 1);
      },
    );

    test('reference_missing is refused at once and never sent again with the same operation id', () async {
      final created = await store.saveLocal(op('op-1', 'goals', uid(1), {'id': uid(1)}));
      await store.recordResult(
        created,
        const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'reference_missing'),
      );
      expect(await store.pendingOps(), isEmpty);
      expect(await store.issueCount(), 1);
      expect((await store.issues()).single.errorCode, 'reference_missing');
    });

    test('a replay of a refusal keeps the message stored the first time', () async {
      final created = await store.saveLocal(op('op-1', 'goals', uid(1), {'id': uid(1)}));
      await store.recordResult(
        created,
        const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'validation_failed', message: 'first reason'),
      );
      await store.recordResult(
        created,
        const OpResult(opId: 'op-1', result: 'duplicate', originalResult: 'rejected', errorCode: 'validation_failed'),
      );
      expect((await store.issues()).single.message, 'first reason');
    });

    group('recovering an issue', () {
      Future<OutboxOp> refused(String opId, String id, String code, {Map<String, dynamic>? payload, String entity = 'goals'}) async {
        final o = await store.saveLocal(op(opId, entity, id, payload ?? {'id': id, 'title': 'A'}));
        await store.recordResult(o, OpResult(opId: opId, result: 'rejected', errorCode: code, message: 'm'));
        return o;
      }

      test('a retry is a new operation linked to the refused one, which stays as history until accepted', () async {
        await refused('op-1', uid(1), 'internal_error');
        final replacement = await store.resubmitIssue('op-1', newOpId: 'op-2');
        expect((replacement.opId, replacement.replacesOpId), ('op-2', 'op-1'));
        // While the retry is pending the original is not counted twice.
        expect(await store.issueCount(), 0);
        expect((await store.pendingOps()).single.opId, 'op-2');
        await store.recordResult(replacement, const OpResult(opId: 'op-2', result: 'applied', rev: 3));
        expect(await store.issueCount(), 0);
        expect(await store.pendingCount(), 0);
        expect((await store.get('goals', uid(1)))!['title'], 'A');
      });

      test('a second retry of the same issue is refused (no duplicate replacements)', () async {
        await refused('op-1', uid(1), 'internal_error');
        await store.resubmitIssue('op-1', newOpId: 'op-2');
        await expectLater(store.resubmitIssue('op-1', newOpId: 'op-3'), throwsStateError);
        expect(await store.pendingCount(), 1);
      });

      test('a failed retry keeps the original, and the newest attempt is the one shown', () async {
        await refused('op-1', uid(1), 'internal_error');
        final r = await store.resubmitIssue('op-1', newOpId: 'op-2');
        await store.recordResult(r, const OpResult(opId: 'op-2', result: 'rejected', errorCode: 'internal_error'));
        final shown = (await store.issues()).single;
        expect((shown.opId, shown.replacesOpId), ('op-2', 'op-1'));
        expect((await store.issueDetail('op-2'))!.history.single.opId, 'op-1');
        // Settling the newest attempt settles the chain.
        await store.discardIssue('op-2');
        expect(await store.issueCount(), 0);
        expect((await store.issueDetail('op-1'))!.op.resolvedAt, isNotNull);
      });

      test('an invalid value is not resent unchanged; a corrected one is', () async {
        await refused('op-1', uid(1), 'validation_failed');
        await expectLater(store.resubmitIssue('op-1'), throwsStateError);
        await expectLater(store.resubmitIssue('op-1', payload: {'id': uid(1), 'title': 7}), throwsStateError);
        await expectLater(store.resubmitIssue('op-1', payload: {'id': uid(1), 'extra': 'x'}), throwsStateError);
        final r = await store.resubmitIssue('op-1', payload: {'id': uid(1), 'title': 'Fixed'}, newOpId: 'op-2');
        expect(r.payload['title'], 'Fixed');
        expect((await store.get('goals', uid(1)))!['title'], 'Fixed');
      });

      test('keep my version after a conflict uses the newest server revision', () async {
        await store.applyPulled([pulled('goals', 5, {'id': uid(1), 'title': 'S'})], 5);
        final e = await store.saveLocal(op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'Mine'}));
        await store.recordResult(e, const OpResult(opId: 'op-1', result: 'conflict', errorCode: 'conflict_stale_rev'));
        await store.applyPulled([pulled('goals', 9, {'id': uid(1), 'title': 'S2'})], 9);
        final r = await store.resubmitIssue('op-1', newOpId: 'op-2');
        expect(r.baseRev, 9);
        expect((await store.get('goals', uid(1)))!['title'], 'Mine');
      });

      test('keep server version restores the server copy and settles the issue', () async {
        await store.applyPulled([pulled('goals', 5, {'id': uid(1), 'title': 'S'})], 5);
        final e = await store.saveLocal(op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'Mine'}));
        await store.recordResult(e, const OpResult(opId: 'op-1', result: 'conflict', errorCode: 'conflict_stale_rev'));
        await store.discardIssue('op-1', resolution: 'server_version');
        expect((await store.get('goals', uid(1)))!['title'], 'S');
        expect(await store.issueCount(), 0);
        expect((await store.issueDetail('op-1'))!.op.resolution, 'server_version');
      });

      test('discarding a create the server never had removes it, with later changes to it', () async {
        await refused('op-1', uid(1), 'validation_failed');
        await store.saveLocal(op('op-2', 'goals', uid(1), {'id': uid(1), 'title': 'Edited'}));
        await store.discardIssue('op-1');
        expect(await store.get('goals', uid(1)), isNull);
        expect(await store.pendingCount(), 0);
        expect(await store.issueCount(), 0);
        // The payloads are still there as history.
        expect((await store.issueDetail('op-2'))!.op.payload['title'], 'Edited');
      });

      test('settled history does not block clearing the synced copy', () async {
        await refused('op-1', uid(1), 'validation_failed');
        await store.discardIssue('op-1');
        await store.clearSyncedData();
        expect(await store.recordCount(), 0);
      });
    });

    group('lost creates', () {
      test('discarding a refused later edit leaves the earlier unsent create and the record in place', () async {
        await store.saveLocal(op('op-1', 'sessions', uid(1), {'id': uid(1), 'name': 'Back', 'occurred_at': 't'}));
        final edit = await store.saveLocal(op('op-2', 'sessions', uid(1), {'id': uid(1), 'notes': 'n'}));
        await store.recordResult(edit, const OpResult(opId: 'op-2', result: 'rejected', errorCode: 'validation_failed'));
        await store.discardIssue('op-2');
        expect(await store.get('sessions', uid(1)), isNotNull);
        final left = await store.pendingOps();
        expect(left.map((o) => o.opId), contains('op-1'));
      });

      test('discarding the oldest change of a record still drops the record the server never had', () async {
        final c = await store.saveLocal(op('op-1', 'sessions', uid(1), {'id': uid(1), 'name': 'Back'}));
        await store.recordResult(c, const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'validation_failed'));
        await store.discardIssue('op-1');
        expect(await store.get('sessions', uid(1)), isNull);
      });

      test('a later edit does not go out while the create before it waits for its parent', () async {
        await store.saveLocal(op('op-0', 'schedule', uid(5), {'id': uid(5)}));
        await store.saveLocal(op('op-1', 'sessions', uid(1), {'id': uid(1), 'schedule_id': uid(5)}));
        await store.saveLocal(op('op-2', 'sessions', uid(1), {'id': uid(1), 'notes': 'n'}));
        expect((await store.pendingOps()).map((o) => o.opId), ['op-0']);
      });
    });

    group('dependencies', () {
      test('later changes to a record are held behind its refused change, and go out after it is settled', () async {
        final c = await store.saveLocal(op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'A'}));
        await store.saveLocal(op('op-2', 'goals', uid(1), {'id': uid(1), 'title': 'B'}));
        await store.saveLocal(op('op-3', 'goals', uid(2), {'id': uid(2), 'title': 'Other'}));
        await store.recordResult(c, const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'internal_error'));
        expect((await store.pendingOps()).map((o) => o.opId), ['op-3']);
        expect((await store.heldOps()).map((o) => o.opId), ['op-2']);
        final counts = await store.issueCounts();
        expect((counts.pending, counts.held, counts.rejected), (1, 1, 1));
      });

      test('a retry goes out before the later edits of the same record', () async {
        final c = await store.saveLocal(op('op-1', 'goals', uid(1), {'id': uid(1), 'title': 'A'}));
        await store.saveLocal(op('op-2', 'goals', uid(1), {'id': uid(1), 'title': 'B'}));
        await store.recordResult(c, const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'internal_error'));
        await store.resubmitIssue('op-1', newOpId: 'op-3');
        expect((await store.pendingOps()).map((o) => o.opId), ['op-3', 'op-2']);
      });

      test('a child that points at a refused parent (not on the server) is held, unrelated changes are not', () async {
        final parent = await store.saveLocal(op('op-1', 'sessions', uid(1), {'id': uid(1)}));
        await store.saveLocal(op('op-2', 'sets', uid(2), {'id': uid(2), 'session_id': uid(1)}));
        await store.saveLocal(op('op-3', 'sets', uid(3), {'id': uid(3), 'session_id': uid(9)}));
        await store.recordResult(parent, const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'validation_failed'));
        expect((await store.heldOps()).map((o) => o.opId), ['op-2']);
        expect((await store.pendingOps()).map((o) => o.opId), ['op-3']);
      });

      test('reference_missing is recovered by itself once the record it points to is known, at most five times', () async {
        await store.applyPulled([pulled('sessions', 4, {'id': uid(1)})], 4);
        var cur = await store.saveLocal(op('op-0', 'sets', uid(2), {'id': uid(2), 'session_id': uid(1)}));
        var made = 0;
        for (var i = 0; i < 8; i++) {
          await store.recordResult(cur, OpResult(opId: cur.opId, result: 'rejected', errorCode: 'reference_missing'));
          final n = await store.autoRecoverIssues();
          made += n;
          final next = await store.pendingOps();
          if (next.isEmpty) break;
          cur = next.single;
        }
        expect(made, 4); // five attempts in all, then it stays as an issue
        expect(await store.issueCount(), 1);
        expect(await store.autoRecoverIssues(), 0);
      });

      test('reference_missing is not recovered while the record it points to is missing', () async {
        final cur = await store.saveLocal(op('op-0', 'sets', uid(2), {'id': uid(2), 'session_id': uid(7)}));
        await store.recordResult(cur, const OpResult(opId: 'op-0', result: 'rejected', errorCode: 'reference_missing'));
        expect(await store.autoRecoverIssues(), 0);
        await expectLater(store.resubmitIssue('op-0'), throwsStateError);
      });

      test('the saved state of a running workout merges, clears a value with null, ignores unknown columns and is removed', () async {
        expect(await store.liveWorkout('s1'), isNull);
        await store.saveLiveWorkout('s1', {'current_exercise_id': 'e1', 'rest_end_at': '2026-12-14T10:00:00.000Z', 'nope': 'x'});
        await store.saveLiveWorkout('s1', {'draft_reps': '5'});
        final row = (await store.liveWorkout('s1'))!;
        expect(row['current_exercise_id'], 'e1');
        expect(row['draft_reps'], '5');
        expect(row.containsKey('nope'), isFalse);
        await store.saveLiveWorkout('s1', {'rest_end_at': null});
        final cleared = (await store.liveWorkout('s1'))!;
        expect(cleared['rest_end_at'], isNull);
        expect(cleared['current_exercise_id'], 'e1');
        // Screen state only: it never becomes a change to send, and another workout's state is separate.
        expect(await store.pendingOps(), isEmpty);
        await store.saveLiveWorkout('s2', {'draft_kg': '60'});
        await store.clearLiveWorkout('s1');
        expect(await store.liveWorkout('s1'), isNull);
        expect((await store.liveWorkout('s2'))!['draft_kg'], '60');
      });

      test('the server copy of linked records is kept apart from local edits', () async {
        final se = {'id': uid(1), 'session_id': uid(9), 'exercise_id': uid(2), 'position': 2, 'status': 'added'};
        await store.applyPulled([pulled('session_exercises', 5, se)], 5);
        await store.saveLocal(op('op-p', 'session_exercises', uid(1), {'position': 7}));
        expect((await store.listByRef('session_exercises', 'session_id', uid(9))).single['position'], 7);
        final server = await store.serverCopiesByRef('session_exercises', 'session_id', uid(9));
        expect(server.single['position'], 2, reason: 'the server still has the old position until the change is sent');
        expect(await store.serverCopiesByRef('session_exercises', 'session_id', uid(8)), isEmpty);
      });

      test('a set that took the number of a just-deleted set is not sent before that delete, and a refused one is retried', () async {
        final key = {'session_exercise_id': uid(9), 'set_type': 'working', 'set_number': 3};
        final a = await store.saveLocal(op('op-1', 'sets', uid(1), {'id': uid(1), ...key, 'reps': 5}));
        await store.saveLocal(op('op-2', 'sets', uid(1), {}, action: 'delete'));
        final b = await store.saveLocal(op('op-3', 'sets', uid(2), {'id': uid(2), ...key, 'reps': 8}));
        // Only the create of the old set goes first; its delete and the new set follow in a later pass, in that order.
        expect((await store.pendingOps()).map((o) => o.opId), ['op-1']);
        await store.recordResult(a, const OpResult(opId: 'op-1', result: 'applied', rev: 10));
        expect((await store.pendingOps()).map((o) => o.opId), ['op-2', 'op-3']);

        // If the server still refuses the new set for its number, it is sent again by itself (a few times).
        await store.recordResult(b, const OpResult(opId: 'op-3', result: 'rejected', errorCode: 'validation_failed', message: 'duplicate key value violates unique constraint "uq_sets_number"'));
        expect(issueKind((await store.issues()).single), IssueKind.ordering);
        expect(await store.autoRecoverIssues(), 1);
        final retry = (await store.pendingOps()).firstWhere((o) => o.replacesOpId == 'op-3');
        expect(retry.payload['set_number'], 3);
        expect(await store.issueCount(), 0);
      });

      test('a change the server refused for a missing column is retried by itself, later and later, with the same data', () async {
        const why = 'validation_failed: unknown or protected field(s): missed_policy, always_off_sunday';
        final v = {'id': uid(1), 'name': 'Apex', 'missed_policy': 'ask', 'always_off_sunday': true};
        final c = await store.saveLocal(op('op-1', 'split_versions', uid(1), v, action: 'new_version'));
        await store.saveLocal(op('op-2', 'split_days', uid(2), {'id': uid(2), 'split_version_id': uid(1)}));
        await store.recordResult(c, const OpResult(opId: 'op-1', result: 'rejected', errorCode: 'validation_failed', message: why));
        expect(issueKind((await store.issues()).single), IssueKind.serverBehind);
        expect((await store.heldOps()).map((o) => o.opId), ['op-2']);

        final t0 = DateTime.utc(2026, 12, 14, 12);
        expect(await store.autoRecoverIssues(now: t0), 1);
        final retry = (await store.pendingOps()).first;
        expect(retry.replacesOpId, 'op-1');
        expect(retry.action, 'new_version');
        expect(retry.payload, v);
        expect(await store.heldOps(), isEmpty);

        // Refused again (the server is still not updated): it waits 40 minutes, not for the next sync.
        await store.recordResult(retry, OpResult(opId: retry.opId, result: 'rejected', errorCode: 'validation_failed', message: why));
        expect(await store.autoRecoverIssues(now: t0.add(const Duration(minutes: 10))), 0);
        expect(await store.autoRecoverIssues(now: t0.add(const Duration(minutes: 41))), 1);
        expect(await store.issueCount(), 0);
      });
    });

    test('the last fully successful sync time is kept separately', () async {
      expect(await store.lastFullSyncAt(), isNull);
      final t = DateTime.utc(2026, 12, 9, 6);
      await store.setLastFullSyncAt(t);
      expect((await store.lastFullSyncAt())!.toUtc(), t);
    });

    test('the pull cursor and last sync time are kept', () async {
      expect(await store.lastRev(), 0);
      expect(await store.lastSyncAt(), isNull);
      await store.applyPulled([
        pulled('goals', 12, {'id': uid(1)}),
      ], 12);
      final when = DateTime.utc(2026, 11, 10, 9, 30);
      await store.setLastSyncAt(when);
      expect(await store.lastRev(), 12);
      expect((await store.lastSyncAt())!.toUtc(), when);
    });

    test(
      'a new version of a versioned record is shown at once as the next version, and goes away if the owner discards the refusal',
      () async {
        await store.applyPulled([
          pulled('personal_targets', 2, {
            'id': uid(1),
            'entity_id': uid(9),
            'version': 1,
            'protein_g': 150,
            'effective_from': '2026-11-01T00:00:00Z',
            'effective_to': null,
          }),
        ], 2);
        final first = await store.saveLocal(
          op('op-1', 'personal_targets', uid(2), {
            'entity_id': uid(9),
            'protein_g': 160,
          }, action: 'new_version'),
        );
        final second = await store.saveLocal(
          op('op-2', 'personal_targets', uid(3), {
            'entity_id': uid(9),
            'protein_g': 170,
          }, action: 'new_version'),
        );

        final shown = (await store.listByRef(
          'personal_targets',
          'entity_id',
          uid(9),
        ))..sort(
          (a, b) => (a['version'] as int).compareTo(b['version'] as int),
        );
        expect(shown.map((r) => (r['version'], r['protein_g'])), [
          (1, 150),
          (2, 160),
          (3, 170),
        ]);
        expect(shown.last['previous_version_id'], uid(2));
        expect(shown.last['effective_to'], isNull);

        await store.recordResult(
          second,
          const OpResult(
            opId: 'op-2',
            result: 'rejected',
            errorCode: 'validation_failed',
          ),
        );
        // A refused version stays visible as entered until the owner settles it.
        expect(await store.get('personal_targets', uid(3)), isNotNull);
        await store.discardIssue('op-2');
        expect(await store.get('personal_targets', uid(3)), isNull);
        await store.recordResult(
          first,
          const OpResult(opId: 'op-1', result: 'applied', rev: 5),
        );
        expect((await store.get('personal_targets', uid(2)))!['version'], 2);
      },
    );

    test(
      'a cached insight is kept, replaced by key, and cleared without touching records',
      () async {
        expect(await store.readInsight('daily_briefing:2026-11-10'), isNull);
        final first = DateTime.utc(2026, 11, 10, 8);
        await store.writeInsight(
          'daily_briefing:2026-11-10',
          '{"plan":1}',
          first,
        );
        await store.writeInsight('view:v_goal_progress', '[]', first);
        final read = (await store.readInsight('daily_briefing:2026-11-10'))!;
        expect((read.payload, read.fetchedAt.toUtc()), ('{"plan":1}', first));

        await store.writeInsight(
          'daily_briefing:2026-11-10',
          '{"plan":2}',
          first.add(const Duration(hours: 1)),
        );
        expect(
          (await store.readInsight('daily_briefing:2026-11-10'))!.payload,
          '{"plan":2}',
        );

        await store.saveLocal(
          op('op-9', 'meals', uid(5), {
            'title': 'Oats',
            'category': 'breakfast',
          }),
        );
        await store.clearInsights();
        expect(await store.readInsight('view:v_goal_progress'), isNull);
        expect(await store.get('meals', uid(5)), isNotNull);
        expect(await store.pendingCount(), 1);
      },
    );
  });
}
