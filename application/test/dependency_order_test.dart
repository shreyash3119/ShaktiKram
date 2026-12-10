import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/db/store_logic.dart';
import 'package:shaktikram/core/db/sync_models.dart';

import 'support/memory_local_store.dart';

const _session = '00000000-0000-4000-8000-0000000000a1';
const _exercise = '00000000-0000-4000-8000-0000000000b1';
const _set = '00000000-0000-4000-8000-0000000000c1';
const _entry = '00000000-0000-4000-8000-0000000000d1';

OutboxOp _op(
  String opId,
  String entity,
  String recordId,
  Map<String, dynamic> payload, {
  int seq = 0,
  OpState state = OpState.pending,
  String? errorCode,
  String? replaces,
}) => OutboxOp(
  seq: seq,
  opId: opId,
  entity: entity,
  action: 'upsert',
  recordId: recordId,
  clientUpdatedAt: DateTime.utc(2026, 12, 1),
  payload: {'id': recordId, ...payload},
  state: state,
  errorCode: errorCode,
  replacesOpId: replaces,
);

PendingSplit _split(List<OutboxOp> all, {Set<String> onServer = const {}}) =>
    splitPendingOps(
      all,
      issueRecordOnServer: (i) => onServer.contains(i.recordId),
      onServer: onServer.contains,
    );

void main() {
  group('a change waits for the record it points to', () {
    test('children are not sent in the same pass as their parent', () {
      final all = [
        _op('s', 'workout_sessions', _session, {}, seq: 1),
        _op('e', 'session_exercises', _exercise, {'session_id': _session}, seq: 2),
        _op('t', 'sets', _set, {'session_exercise_id': _exercise}, seq: 3),
      ];
      final s = _split(all);
      expect(s.ready.map((o) => o.opId), ['s']);
      expect(s.waiting.map((o) => o.opId), ['e', 't']);
      expect(s.held, isEmpty);
      expect(s.total, 3);
    });

    test('once the parent is on the server the child is ready', () {
      final all = [
        _op('e', 'session_exercises', _exercise, {'session_id': _session}, seq: 2),
      ];
      expect(_split(all, onServer: {_session}).ready.single.opId, 'e');
    });

    test('a replacement parent queued after its children still goes first', () {
      final all = [
        _op('s1', 'workout_sessions', _session, {}, seq: 1, state: OpState.rejected, errorCode: 'reference_missing'),
        _op('e', 'session_exercises', _exercise, {'session_id': _session}, seq: 2),
        _op('s2', 'workout_sessions', _session, {}, seq: 3, replaces: 's1'),
      ];
      final s = _split(all);
      expect(s.ready.map((o) => o.opId), ['s2']);
      expect(s.waiting.map((o) => o.opId), ['e']);
    });

    test('a loop never stalls the queue: the oldest change is released', () {
      final all = [
        _op('a', 'schedule_entries', _entry, {'session_id': _session}, seq: 1),
        _op('b', 'workout_sessions', _session, {'schedule_entry_id': _entry}, seq: 2),
      ];
      final s = _split(all);
      expect(s.ready.map((o) => o.opId), ['a']);
      expect(s.waiting.map((o) => o.opId), ['b']);
    });

    test('a later edit of the same record does not wait for itself', () {
      final all = [
        _op('a', 'schedule_entries', _entry, {}, seq: 1),
        _op('b', 'workout_sessions', _session, {'schedule_entry_id': _entry}, seq: 2),
        _op('c', 'schedule_entries', _entry, {'session_id': _session}, seq: 3),
      ];
      final s = _split(all, onServer: {_entry});
      // The entry is on the server after its create is accepted, so the session can go; the edit waits for the session.
      expect(s.ready.map((o) => o.opId), ['a', 'b']);
      expect(s.waiting.map((o) => o.opId), ['c']);
    });
  });

  group('a hold is carried to everything that depends on it', () {
    test('children and grandchildren of a refused parent are held, not waiting', () {
      final all = [
        _op('s', 'workout_sessions', _session, {}, seq: 1, state: OpState.rejected, errorCode: 'validation_failed'),
        _op('e', 'session_exercises', _exercise, {'session_id': _session}, seq: 2),
        _op('t', 'sets', _set, {'session_exercise_id': _exercise}, seq: 3),
      ];
      final s = _split(all);
      expect(s.ready, isEmpty);
      expect(s.waiting, isEmpty);
      expect(s.held.map((o) => o.opId), ['e', 't']);
      expect(s.heldReasons['t'], isNotNull);
    });

    test('a parent that the server already has does not hold its children', () {
      final all = [
        _op('s', 'workout_sessions', _session, {'name': 'x'}, seq: 1, state: OpState.rejected, errorCode: 'validation_failed'),
        _op('e', 'session_exercises', _exercise, {'session_id': _session}, seq: 2),
      ];
      expect(_split(all, onServer: {_session}).ready.single.opId, 'e');
    });
  });

  group('counts do not count a change twice', () {
    test('pending equals ready + waiting + held, and held is not also pending', () async {
      final store = MemoryLocalStore();
      final parent = await store.saveLocal(_op('s', 'workout_sessions', _session, {}));
      await store.saveLocal(_op('e', 'session_exercises', _exercise, {'session_id': _session}));
      await store.recordResult(parent, const OpResult(opId: 's', result: 'rejected', errorCode: 'validation_failed'));
      final counts = await store.issueCounts();
      expect(counts.held, 1);
      expect(counts.pending, 0);
      expect(counts.rejected, 1);
      expect(await store.pendingCount(), 1);
    });
  });
}
