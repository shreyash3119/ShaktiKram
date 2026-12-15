import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/db/store_logic.dart';
import 'package:shaktikram/core/db/sync_models.dart';

import 'support/memory_local_store.dart';
import 'support/store_contract.dart';

OutboxOp _op(
  int seq,
  String entity,
  String id,
  Map<String, dynamic> payload, {
  String action = 'upsert',
  OpState state = OpState.pending,
  String? resolution,
  String? error,
}) => OutboxOp(
  seq: seq,
  opId: 'op-$seq',
  entity: entity,
  action: action,
  recordId: id,
  clientUpdatedAt: DateTime.utc(2026, 12, 12, 10, seq),
  payload: payload,
  state: state,
  resolvedAt: resolution == null ? null : DateTime.utc(2026, 12, 12, 23),
  resolution: resolution,
  errorCode: error,
);

void main() {
  group('orphanRepairs', () {
    // What the phone held on 12 Dec: the session's create and its notes edit were dropped by one discard, while the
    // exercises and sets under it were still queued.
    List<OutboxOp> history() => [
      _op(1, 'workout_sessions', uid(1), {'id': uid(1), 'occurred_at': 't1', 'name': 'Back + Abs', 'status': 'in_progress'},
          state: OpState.rejected, resolution: 'discarded_with_parent', error: 'discarded_with_parent'),
      _op(2, 'workout_sessions', uid(1), {'id': uid(1), 'notes': 'bar weight'},
          state: OpState.rejected, resolution: 'discarded', error: 'validation_failed'),
      _op(3, 'workout_sessions', uid(1), {'id': uid(1), 'status': 'completed'},
          state: OpState.rejected, resolution: 'discarded_with_parent', error: 'discarded_with_parent'),
      _op(4, 'session_exercises', uid(2), {'id': uid(2), 'session_id': uid(1), 'position': 1},
          state: OpState.rejected, error: 'reference_missing'),
      _op(5, 'sets', uid(3), {'id': uid(3), 'session_exercise_id': uid(2), 'set_number': 1}),
      _op(6, 'session_exercises', uid(4), {'id': uid(4), 'session_id': uid(1), 'position': 2},
          state: OpState.rejected, resolution: 'discarded_with_parent', error: 'discarded_with_parent'),
    ];

    test('rebuilds the lost session from all of its saved changes, and the exercise dropped with it', () {
      var n = 0;
      final fixes = orphanRepairs(
        history(),
        (id) => id == uid(2) || id == uid(3),
        newOpId: () => 'new-${++n}',
        now: DateTime.utc(2026, 12, 13),
      );
      expect(fixes, hasLength(2));
      expect(fixes.map((f) => f.recordId), containsAll([uid(1), uid(4)]));
      final f = fixes.firstWhere((f) => f.recordId == uid(1));
      expect(f.entity, 'workout_sessions');
      expect(f.recordId, uid(1));
      expect(f.payload['occurred_at'], 't1');
      expect(f.payload['notes'], 'bar weight');
      expect(f.payload['status'], 'completed');
    });

    test('leaves a record alone when it is still held', () {
      final fixes = orphanRepairs(history(), (_) => true, newOpId: () => 'x', now: DateTime.utc(2026, 12, 13));
      expect(fixes, isEmpty);
    });

    test('leaves a record the owner discarded on purpose, and one whose last change was a delete', () {
      final dropped = history();
      dropped[0] = _op(1, 'workout_sessions', uid(1), {'id': uid(1), 'occurred_at': 't1'},
          state: OpState.rejected, resolution: 'discarded', error: 'validation_failed');
      expect(
        orphanRepairs(dropped, (id) => id != uid(1), newOpId: () => 'x', now: DateTime.utc(2026, 12, 13)),
        isEmpty,
      );
      final deleted = [..._withoutFirstThree(), _op(9, 'workout_sessions', uid(1), {}, action: 'delete', state: OpState.rejected, resolution: 'discarded')];
      expect(
        orphanRepairs(deleted, (id) => id != uid(1), newOpId: () => 'x', now: DateTime.utc(2026, 12, 13)),
        isEmpty,
      );
    });
  });

  group('discardsWholeRecord', () {
    test('is true for the oldest unsettled change and false for a later edit of a record with an unsent create', () {
      final all = [
        _op(1, 'workout_sessions', uid(1), {'id': uid(1), 'occurred_at': 't'}),
        _op(2, 'workout_sessions', uid(1), {'id': uid(1), 'notes': 'n'}, state: OpState.rejected, error: 'validation_failed'),
      ];
      expect(discardsWholeRecord(all[1], all), isFalse);
      expect(discardsWholeRecord(all[0], all), isTrue);
    });
  });

  group('order inside one record', () {
    test('a refused later edit does not hold back the earlier create', () {
      final all = [
        _op(1, 'workout_sessions', uid(1), {'id': uid(1), 'occurred_at': 't'}),
        _op(2, 'workout_sessions', uid(1), {'id': uid(1), 'notes': 'n'}, state: OpState.rejected, error: 'validation_failed'),
      ];
      final split = splitPendingOps(all, issueRecordOnServer: (_) => false, onServer: (_) => false);
      expect(split.ready.map((o) => o.opId), ['op-1']);
      expect(split.held, isEmpty);
    });

    test('a later edit waits while the create before it waits for a record it points to', () {
      final all = [
        _op(1, 'schedule_entries', uid(5), {'id': uid(5)}),
        _op(2, 'workout_sessions', uid(1), {'id': uid(1), 'schedule_entry_id': uid(5)}),
        _op(3, 'workout_sessions', uid(1), {'id': uid(1), 'notes': 'n'}),
      ];
      final split = splitPendingOps(all, issueRecordOnServer: (_) => false, onServer: (_) => false);
      expect(split.ready.map((o) => o.opId), ['op-1']);
      expect(split.waiting.map((o) => o.opId), ['op-2', 'op-3']);
    });

    test('a later edit is held while the create before it is held', () {
      final all = [
        _op(1, 'schedule_entries', uid(5), {'id': uid(5)}, state: OpState.rejected, error: 'validation_failed'),
        _op(2, 'workout_sessions', uid(1), {'id': uid(1), 'schedule_entry_id': uid(5)}),
        _op(3, 'workout_sessions', uid(1), {'id': uid(1), 'notes': 'n'}),
      ];
      final split = splitPendingOps(all, issueRecordOnServer: (_) => false, onServer: (_) => false);
      expect(split.ready, isEmpty);
      expect(split.held.map((o) => o.opId), ['op-2', 'op-3']);
    });
  });

  group('server behind', () {
    OutboxOp refused(String msg, {String code = 'validation_failed'}) =>
        _op(1, 'split_versions', uid(1), {'id': uid(1)}, state: OpState.rejected, error: code).copyWith(message: msg);

    test('only a refusal for an unknown column counts', () {
      expect(issueKind(refused('validation_failed: unknown or protected field(s): missed_policy')), IssueKind.serverBehind);
      expect(issueKind(refused('validation_failed: name must not be blank')), IssueKind.invalid);
      expect(issueKind(refused('x', code: 'reference_missing')), IssueKind.reference);
    });

    test('the wait doubles from 20 minutes and stops at 12 hours', () {
      expect(serverBehindWait(0), const Duration(minutes: 20));
      expect(serverBehindWait(1), const Duration(minutes: 40));
      expect(serverBehindWait(5), const Duration(minutes: 640));
      expect(serverBehindWait(6), const Duration(hours: 12));
      expect(serverBehindWait(50), const Duration(hours: 12));
    });

    test('the owner can retry it by hand, and discard it', () {
      final actions = issueActions(refused('validation_failed: unknown or protected field(s): a'), serverCopyKnown: false);
      expect(actions, [IssueAction.resubmit, IssueAction.discard]);
    });
  });

  group('set number reuse', () {
    Map<String, dynamic> set(String id, int n) => {'id': id, 'session_exercise_id': uid(9), 'set_type': 'working', 'set_number': n, 'reps': 8};
    final key = '${uid(9)}|working|3';

    test('the refusal is its own kind and is retried by hand or by itself', () {
      final op = _op(3, 'sets', uid(2), set(uid(2), 3), state: OpState.rejected, error: 'validation_failed')
          .copyWith(message: 'duplicate key value violates unique constraint "uq_sets_number"');
      expect(issueKind(op), IssueKind.ordering);
      expect(issueActions(op, serverCopyKnown: false), [IssueAction.resubmit, IssueAction.discard]);
      expect(resubmitProblem(op, depth: 0, serverCopyKnown: false, missingRefs: const []), isNull);
      // Another refusal on another table keeps its old kind.
      final other = _op(3, 'split_versions', uid(2), {'id': uid(2)}, state: OpState.rejected, error: 'validation_failed')
          .copyWith(message: 'duplicate key value violates unique constraint "uq_sets_number"');
      expect(issueKind(other), IssueKind.invalid);
    });

    test('a new set waits while the delete of the set that had its number is itself waiting', () {
      // The old set 3 was created and deleted while offline, and a new set 3 was logged after that.
      final ops = [
        _op(1, 'sets', uid(1), set(uid(1), 3)),
        _op(2, 'sets', uid(1), {}, action: 'delete'),
        _op(3, 'sets', uid(2), set(uid(2), 3)),
      ];
      bool no(OutboxOp _) => false;
      final before = splitPendingOps(ops, issueRecordOnServer: no, onServer: (_) => false);
      expect(before.ready.map((o) => o.seq), [1, 3], reason: 'what used to happen: the new set went in the same pass as the old one');
      final after = splitPendingOps(ops, issueRecordOnServer: no, onServer: (_) => false, setKeys: {uid(1): key});
      expect(after.ready.map((o) => o.seq), [1]);
      expect(after.waiting.map((o) => o.seq), [2, 3]);
    });

    test('nothing is held back when the delete can go first', () {
      // The old set is already on the server, so its delete is ready and precedes the new set in the same pass.
      final ops = [
        _op(2, 'sets', uid(1), {}, action: 'delete'),
        _op(3, 'sets', uid(2), set(uid(2), 3)),
      ];
      final out = splitPendingOps(ops, issueRecordOnServer: (_) => false, onServer: (id) => id == uid(1), setKeys: {uid(1): key});
      expect(out.ready.map((o) => o.seq), [2, 3]);
      expect(out.waiting, isEmpty);
    });

    test('a set with another number or another exercise is not held', () {
      final ops = [
        _op(1, 'sets', uid(1), set(uid(1), 3)),
        _op(2, 'sets', uid(1), {}, action: 'delete'),
        _op(3, 'sets', uid(2), set(uid(2), 4)),
      ];
      final out = splitPendingOps(ops, issueRecordOnServer: (_) => false, onServer: (_) => false, setKeys: {uid(1): key});
      expect(out.ready.map((o) => o.seq), [1, 3]);
    });
  });

  test('the in-memory store rebuilds nothing when nothing is lost', () async {
    final store = MemoryLocalStore();
    await store.saveLocal(_op(1, 'sessions', uid(1), {'id': uid(1)}).copyWith(state: OpState.pending));
    expect(await store.rebuildMissingRecords(), 0);
  });
}

List<OutboxOp> _withoutFirstThree() => [
  _op(4, 'session_exercises', uid(2), {'id': uid(2), 'session_id': uid(1)}),
  _op(5, 'workout_sessions', uid(1), {'id': uid(1), 'occurred_at': 't'}, state: OpState.rejected, resolution: 'discarded_with_parent'),
];
