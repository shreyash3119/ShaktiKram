/// Rules for how a queued change shows up in the local copy. Shared by every [LocalStore] implementation.
library;

import 'sync_models.dart';

/// The record as it should look right after the user's change, before the server confirms it.
Map<String, dynamic> overlayUpsert(
  Map<String, dynamic>? current,
  String id,
  Map<String, dynamic> payload,
) {
  return {...?current, ...payload, 'id': id};
}

/// The row a `new_version` change will become on the server, as shown on the phone until the server confirms it.
/// [siblings] are the versions of the same entity already held (including ones not yet synced). The earlier version is
/// left as it is: readers take the highest version as the current one, so a refused change simply disappears.
Map<String, dynamic> overlayNewVersion(
  List<Map<String, dynamic>> siblings,
  String id,
  Map<String, dynamic> payload,
  DateTime at,
) {
  var latest = 0;
  String? previousId;
  for (final s in siblings) {
    final v = s['version'];
    if (v is num && v.toInt() > latest) {
      latest = v.toInt();
      previousId = s['id'] as String?;
    }
  }
  return {
    ...payload,
    'id': id,
    'version': latest + 1,
    'effective_from': payload['effective_from'] ?? at.toUtc().toIso8601String(),
    'effective_to': null,
    if (previousId != null) 'previous_version_id': previousId,
  };
}

Map<String, dynamic> overlayDelete(Map<String, dynamic> current, DateTime now) {
  return {...current, 'deleted_at': now.toUtc().toIso8601String()};
}

/// Additive IT-09 keys stored locally before unmigrated servers add those columns.
const localOnlyAdditiveKeys = <String, List<String>>{
  'exercises': <String>['type_confirmed_at'],
  'daily_checkins': <String>['occurred_at', 'tz_offset_minutes'],
};

/// Merges a clean pulled [serverRow] with [localData], preserving valid local-only
/// additive IT-09 values ONLY when the server row is not deleted and omits the key.
/// Server values (including explicit `null`) and deletions always win.
Map<String, dynamic> mergePulledLocalOnlyFields(
  String entity,
  Map<String, dynamic> serverRow,
  Map<String, dynamic> localData,
) {
  final merged = Map<String, dynamic>.from(serverRow);
  if (isDeleted(serverRow)) return merged;
  for (final k in localOnlyAdditiveKeys[entity] ?? const <String>[]) {
    if (!serverRow.containsKey(k) && localData[k] != null) {
      merged[k] = localData[k];
    }
  }
  return merged;
}

bool isDeleted(Map<String, dynamic> record) => record['deleted_at'] != null;

String? localDateOf(Map<String, dynamic> record) {
  final value = record['local_date'];
  return value is String ? value : null;
}

/// How many replacement changes the app creates by itself for a change that was refused for a missing link.
const maxReferenceRetries = 5;

/// A refused operation is never sent again with the same id: the server remembers every operation id and answers a
/// repeat with the first answer, so a second try can only repeat the refusal. A retry is a replacement operation
/// (new id, linked to the refused one), made by [LocalStore.resubmitIssue] or [LocalStore.autoRecoverIssues].
bool shouldRetry(String? errorCode, int attemptsSoFar) => false;

/// Newest first by `occurred_at`, then by id (UUIDv7 ids are time ordered).
int compareNewestFirst(Map<String, dynamic> a, Map<String, dynamic> b) {
  final ao = (a['occurred_at'] as String?) ?? '';
  final bo = (b['occurred_at'] as String?) ?? '';
  final byTime = bo.compareTo(ao);
  if (byTime != 0) return byTime;
  return ((b['id'] as String?) ?? '').compareTo((a['id'] as String?) ?? '');
}

/// When an event record happened (UTC text), used to order and index event tables.
String? occurredAtOf(Map<String, dynamic> record) {
  final value = record['occurred_at'];
  return value is String ? value : null;
}

final _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Fields that hold ids which are not links to another record.
const _notRecordLinks = {
  'id',
  'device_id',
  'op_id',
  'request_id',
  'auth_user_id',
};

/// The links from a record to other records: every `*_id` field holding a uuid (`session_id`, `exercise_id`,
/// `entity_id`, `previous_version_id`, ...). Indexed so child records can be found quickly.
Map<String, String> extractRefs(Map<String, dynamic> record) {
  return {
    for (final e in record.entries)
      if (e.key.endsWith('_id') &&
          !_notRecordLinks.contains(e.key) &&
          e.value is String &&
          _uuidPattern.hasMatch(e.value as String))
        e.key: e.value as String,
  };
}

// ---- Sync issues: shared rules (used by both stores) ----

/// A refused or conflicting change that still needs the owner: not pending, not settled, and not already being
/// retried by a replacement.
bool isActiveIssue(OutboxOp op, Iterable<OutboxOp> all) =>
    op.state != OpState.pending &&
    op.resolvedAt == null &&
    !all.any((o) => o.replacesOpId == op.opId);

/// How many refused attempts came before [op] (0 for a first attempt).
int chainDepth(OutboxOp op, Map<String, OutboxOp> byId) {
  var depth = 0;
  var cursor = op.replacesOpId;
  while (cursor != null && depth < 100) {
    depth++;
    cursor = byId[cursor]?.replacesOpId;
  }
  return depth;
}

/// Ids of records that [op] points to (`session_id`, `exercise_id`, ...). `entity_id` names the chain of versions of
/// one thing, not a record, so it is not a link the server checks.
Iterable<String> refsOf(OutboxOp op) => [
  for (final e in extractRefs(op.payload).entries)
    if (e.key != 'entity_id') e.value,
];

/// Why a pending change is kept back, or null when it may be sent. [issues] are the active issues.
/// - An earlier change to the same record needs attention, so this one would fail or overwrite it.
/// - The change points to a record that was refused and is not on the server, so it would fail with a missing link.
String? heldReason(
  OutboxOp op,
  Iterable<OutboxOp> issues,
  bool Function(OutboxOp issue) serverHasRecord,
) {
  for (final i in issues) {
    // Only an EARLIER refused change holds this one. A refused later edit (sent ahead of a create that was still
    // waiting) must not hold the create back: nothing could then ever fix it.
    if (i.entity == op.entity &&
        i.recordId != null &&
        i.recordId == op.recordId &&
        (i.seq ?? 0) < (op.seq ?? 0)) {
      return 'An earlier change to this record needs attention.';
    }
  }
  final refs = refsOf(op).toSet();
  for (final i in issues) {
    if (i.recordId != null &&
        refs.contains(i.recordId) &&
        !serverHasRecord(i)) {
      return 'It points to a record that the server has not accepted.';
    }
  }
  return null;
}

/// Pending changes sorted by what may happen to them now.
class PendingSplit {
  const PendingSplit({
    required this.ready,
    required this.waiting,
    required this.held,
    required this.heldReasons,
  });

  /// May be sent now.
  final List<OutboxOp> ready;

  /// Point to a record that has no copy on the server yet but has a change queued. Sent in a later pass, after the
  /// record they depend on is accepted (and held if it is refused). Never an issue: nothing is wrong yet.
  final List<OutboxOp> waiting;

  /// Kept back because something they depend on needs attention (see [heldReason]).
  final List<OutboxOp> held;
  final Map<String, String> heldReasons;

  /// Pending changes of every kind.
  int get total => ready.length + waiting.length + held.length;
}

/// Splits the pending changes in [all] (the whole outbox, oldest first).
/// - [issueRecordOnServer] says whether the server has a copy of the record an issue is about.
/// - [onServer] says whether the server has (a copy of) the record with that id.
///
/// A change is held when an earlier change to the same record needs attention, or when a record it points to is
/// refused and not on the server, or (carried on to any depth) when a record it points to is itself held and not on
/// the server. A change is waiting when a record it points to is not on the server yet but has its own change queued;
/// sending both together would let the child arrive first. If everything left is waiting (a loop), the oldest waiting
/// change is released so the queue can never stall.
PendingSplit splitPendingOps(
  List<OutboxOp> all, {
  required bool Function(OutboxOp issue) issueRecordOnServer,
  required bool Function(String recordId) onServer,
  Map<String, String> setKeys = const {},
}) {
  final issues = all.where((o) => isActiveIssue(o, all)).toList();
  final pending = all.where((o) => o.state == OpState.pending).toList();
  final reasons = <String, String>{};
  final heldKeys = <String>{};
  for (final o in pending) {
    var why = heldReason(o, issues, issueRecordOnServer);
    final key = o.recordId == null ? null : '${o.entity}/${o.recordId}';
    // Later changes to a record stay behind an earlier one that is held.
    if (why == null && key != null && heldKeys.contains(key)) {
      why = 'An earlier change to this record is held back.';
    }
    if (why != null) {
      reasons[o.opId] = why;
      if (key != null) heldKeys.add(key);
    }
  }
  // Carry the hold down to everything that depends on a held change (children, grandchildren, ...).
  var changed = true;
  while (changed) {
    changed = false;
    final blocked = <String>{
      for (final o in pending)
        if (reasons.containsKey(o.opId) &&
            o.recordId != null &&
            !onServer(o.recordId!))
          o.recordId!,
    };
    if (blocked.isEmpty) break;
    for (final o in pending) {
      if (reasons.containsKey(o.opId)) continue;
      if (refsOf(o).any(blocked.contains)) {
        reasons[o.opId] = 'It depends on a change that is being held back.';
        changed = true;
      }
    }
  }
  final live = [
    for (final o in pending)
      if (!reasons.containsKey(o.opId)) o,
  ];
  final queuedRecords = <String, int>{};
  for (final o in live) {
    final id = o.recordId;
    if (id != null) queuedRecords[id] = (queuedRecords[id] ?? 0) + 1;
  }
  final ready = <OutboxOp>[];
  final waiting = <OutboxOp>[];
  // Finish the linked schedule entry before sending that session's exercises.
  final sessionsAwaitingBacklink = {
    for (final o in live)
      if (o.entity == 'schedule_entries' && o.action == 'upsert' &&
          o.payload['session_id'] is String)
        o.payload['session_id'] as String,
  };
  for (final o in live) {
    final dependsOnQueued = refsOf(o).any(
      (r) => r != o.recordId && !onServer(r) && (queuedRecords[r] ?? 0) > 0,
    );
    final waitsForBacklink = o.entity == 'session_exercises' &&
        sessionsAwaitingBacklink.contains(o.payload['session_id']);
    (dependsOnQueued || waitsForBacklink ? waiting : ready).add(o);
  }
  // A change never goes ahead of an earlier change to the same record: if the earlier one waits, this one waits with
  // it. Otherwise a later edit could reach the server before the create it belongs to and be inserted as a new row
  // with columns missing.
  final waitingKeys = <String>{};
  for (final o in pending) {
    final id = o.recordId;
    if (id == null || reasons.containsKey(o.opId)) continue;
    final key = '${o.entity}/$id';
    final i = ready.indexWhere((r) => r.opId == o.opId);
    if (i >= 0 && waitingKeys.contains(key)) {
      waiting.add(ready.removeAt(i));
    } else if (i < 0) {
      waitingKeys.add(key);
    }
  }
  // A delete never goes out ahead of an earlier pending change to the same record (otherwise it can arrive before the
  // create it deletes, or let a later same-number set bypass stuckDeletes below).
  for (final d in List.of(ready)) {
    if (d.action != 'delete' || d.recordId == null) continue;
    final hasEarlier = pending.any(
      (o) =>
          o.opId != d.opId &&
          o.entity == d.entity &&
          o.recordId == d.recordId &&
          (o.seq ?? 0) < (d.seq ?? 0) &&
          !reasons.containsKey(o.opId),
    );
    if (hasEarlier) {
      ready.remove(d);
      waiting.add(d);
    }
  }
  // A new set must not go ahead of the delete of an older set that has the same number: the delete of that record can
  // wait for one of its own earlier changes, and the server allows only one live set per number. [setKeys] holds the
  // number key of the sets that have a delete queued.
  if (setKeys.isNotEmpty) {
    final deletesByKey = <String, List<OutboxOp>>{};
    for (final d in pending) {
      if (d.entity != 'sets' || d.action != 'delete' || d.recordId == null) {
        continue;
      }
      final k = setKeys[d.recordId!];
      if (k != null) (deletesByKey[k] ??= []).add(d);
    }
    for (final o in List.of(ready)) {
      if (o.entity != 'sets' || o.action == 'delete') continue;
      final deletes = deletesByKey[setNumberKey(o.payload)];
      if (deletes == null) continue;
      for (final d in deletes) {
        if (d.recordId == o.recordId) break;
        // A retry can move the delete behind the live set in sequence order.
        if (reasons.containsKey(d.opId)) {
          ready.remove(o);
          reasons[o.opId] = 'The previous set with this number is held back.';
          break;
        }
        if (!ready.contains(d) || (d.seq ?? 0) > (o.seq ?? 0)) {
          ready.remove(o);
          waiting.add(o);
          break;
        }
      }
    }
  }
  waiting.sort((a, b) => (a.seq ?? 0).compareTo(b.seq ?? 0));
  if (ready.isEmpty && waiting.isNotEmpty) {
    ready.add(waiting.removeAt(0));
  }
  return PendingSplit(
    ready: ready,
    waiting: waiting,
    held: [
      for (final o in pending)
        if (reasons.containsKey(o.opId)) o,
    ],
    heldReasons: reasons,
  );
}

enum IssueKind {
  reference,
  conflict,
  duplicate,
  invalid,
  serverBehind,
  ordering,
  missing,
  unknown,
}

/// The natural key of a set: its number within its exercise and kind. The server allows one live set per key.
String? setNumberKey(Map<String, dynamic> data) {
  final se = data['session_exercise_id'];
  final n = data['set_number'];
  if (se == null || n == null) return null;
  return '$se|${data['set_type'] ?? 'working'}|$n';
}

/// The server refused a set because another live set already has its number. That happens when a set was deleted and
/// a new one took its number before the delete reached the server. The delete is applied by now, so sending the new
/// set again works; a genuine clash is retried a few times and then left to the owner.
bool isSetNumberClash(OutboxOp op) =>
    op.entity == 'sets' &&
    op.errorCode == 'validation_failed' &&
    (op.message ?? '').contains('uq_sets_number');

/// The server refused a field because its database does not have that column yet. That is the app being newer than
/// the server (a migration not applied), not a wrong value: the same change is accepted once the server is updated.
bool isServerBehind(OutboxOp op) =>
    op.errorCode == 'validation_failed' &&
    (op.message ?? '').contains('unknown or protected field');

/// How long to wait before the app retries a change refused because the server is behind: 20 minutes, doubling after
/// each refusal, never more than 12 hours. The wait counts from the refused attempt, so a server that is still not
/// updated is asked a few times a day, not on every sync.
Duration serverBehindWait(int refusalsBefore) {
  final minutes = 20 * (1 << (refusalsBefore > 6 ? 6 : refusalsBefore));
  return Duration(minutes: minutes > 720 ? 720 : minutes);
}

/// Whether [op] (an active serverBehind issue) is due for an automatic retry at [now].
bool serverBehindDue(OutboxOp op, int chainDepth, DateTime now) =>
    now.difference(op.clientUpdatedAt) >= serverBehindWait(chainDepth);

IssueKind issueKind(OutboxOp op) {
  if (op.state == OpState.conflict) return IssueKind.conflict;
  if (isServerBehind(op)) return IssueKind.serverBehind;
  if (isSetNumberClash(op)) return IssueKind.ordering;
  switch (op.errorCode) {
    case 'reference_missing':
      return IssueKind.reference;
    case 'conflict_stale_rev':
    case 'version_conflict':
      return IssueKind.conflict;
    case 'duplicate_ignored':
      return IssueKind.duplicate;
    case 'validation_failed':
    case 'immutable_record':
    case 'payload_too_large':
      return IssueKind.invalid;
    case 'not_found':
      return IssueKind.missing;
    default:
      return IssueKind.unknown;
  }
}

/// Plain wording for an issue.
String issueExplanation(OutboxOp op) {
  switch (issueKind(op)) {
    case IssueKind.reference:
      return 'It points to a record the server did not have at the time.';
    case IssueKind.conflict:
      return 'The server had a newer version of this record, so it kept that one.';
    case IssueKind.duplicate:
      return 'The server already had this record, so this change was not applied.';
    case IssueKind.invalid:
      return 'The server found a value it cannot accept.';
    case IssueKind.serverBehind:
      return 'The server has not had a database update this change needs. Nothing is wrong with your data: apply the pending server update and this change is sent again by itself.';
    case IssueKind.ordering:
      return 'A set you deleted was still on the server when this one was sent, and they had the same number. The delete has reached the server since, so this set is sent again by itself.';
    case IssueKind.missing:
      return 'The record this change is about is not on the server.';
    case IssueKind.unknown:
      return 'The server could not apply this change.';
  }
}

/// What the owner can do with an issue. `resubmit` sends it again as a new change, `resubmitEdited` only after a
/// value was corrected, `keepServer` drops the local change in favour of the server's copy.
enum IssueAction { resubmit, resubmitEdited, keepServer, discard }

List<IssueAction> issueActions(OutboxOp op, {required bool serverCopyKnown}) {
  switch (issueKind(op)) {
    case IssueKind.reference:
      return [IssueAction.resubmit, IssueAction.discard];
    case IssueKind.conflict:
      return [
        IssueAction.resubmit,
        if (serverCopyKnown) IssueAction.keepServer,
        IssueAction.discard,
      ];
    case IssueKind.duplicate:
      return [
        if (serverCopyKnown) IssueAction.resubmit,
        if (serverCopyKnown) IssueAction.keepServer,
        IssueAction.discard,
      ];
    case IssueKind.invalid:
      return [
        IssueAction.resubmitEdited,
        if (serverCopyKnown) IssueAction.keepServer,
        IssueAction.discard,
      ];
    case IssueKind.serverBehind:
    case IssueKind.ordering:
      return [IssueAction.resubmit, IssueAction.discard];
    case IssueKind.missing:
      return [if (serverCopyKnown) IssueAction.keepServer, IssueAction.discard];
    case IssueKind.unknown:
      return [
        IssueAction.resubmit,
        IssueAction.resubmitEdited,
        if (serverCopyKnown) IssueAction.keepServer,
        IssueAction.discard,
      ];
  }
}

/// Retries of an unknown failure with the same data stop after this many attempts in a chain.
const maxUnchangedRetries = 3;

/// Whether [corrected] is a fair correction of [original]: only existing fields change, and each keeps its kind
/// (text stays text, a number stays a number). Returns a sentence about the problem, or null when fine.
String? checkCorrectedPayload(
  Map<String, dynamic> original,
  Map<String, dynamic> corrected,
) {
  for (final e in corrected.entries) {
    if (!original.containsKey(e.key)){
      return 'A new field "${e.key}" cannot be added.';}
    final a = original[e.key];
    final b = e.value;
    if (a == null || b == null) continue;
    final sameKind =
        (a is num && b is num) ||
        (a is String && b is String) ||
        (a is bool && b is bool) ||
        (a.runtimeType == b.runtimeType);
    if (!sameKind){
      return 'The value of "${e.key}" must stay the same kind as before.';}
  }
  return null;
}

/// Why a refused change cannot be retried right now, or null when it can. Shared by both stores.
/// [corrected] is a corrected payload, when the owner supplied one. [depth] is how many refused attempts came before.
String? resubmitProblem(
  OutboxOp orig, {
  Map<String, dynamic>? corrected,
  required int depth,
  required bool serverCopyKnown,
  required List<String> missingRefs,
}) {
  if (corrected != null) {
    final bad = checkCorrectedPayload(orig.payload, corrected);
    if (bad != null) return bad;
  }
  final edited =
      corrected != null && corrected.toString() != orig.payload.toString();
  switch (issueKind(orig)) {
    case IssueKind.invalid:
      if (!edited) return 'Correct the value the server refused, then retry.';
    case IssueKind.missing:
      return 'The server does not have this record, so there is nothing to retry. Keep the server version or discard.';
    case IssueKind.reference:
      if (missingRefs.isNotEmpty) {
        return 'Still waiting for ${missingRefs.length} record${missingRefs.length == 1 ? '' : 's'} this change points to.';
      }
    case IssueKind.duplicate:
      if (!serverCopyKnown){
        return 'Sync first so the app knows the server version.';}
    case IssueKind.conflict:
      if (!serverCopyKnown && orig.baseRev != null){
        return 'Sync first so the app knows the newest server version.';}
    case IssueKind.serverBehind:
    case IssueKind.ordering:
      break;
    case IssueKind.unknown:
      if (!edited && depth + 1 >= maxUnchangedRetries) {
        return 'This failed the same way before. Correct a value, or discard it.';
      }
  }
  return null;
}

/// Whether discarding [orig] also drops the later unsent changes to the same record (and the record itself when the
/// server never had it). That is right only when [orig] is the oldest unsettled change of its record. A refused later
/// edit must never take an earlier, still unsent create with it: the record would vanish from the phone together with
/// everything that points at it.
bool discardsWholeRecord(OutboxOp orig, List<OutboxOp> all) {
  final id = orig.recordId;
  if (id == null) return true;
  final seq = orig.seq ?? 0;
  return !all.any(
    (o) =>
        o.opId != orig.opId &&
        o.entity == orig.entity &&
        o.recordId == id &&
        (o.seq ?? 0) < seq &&
        o.resolvedAt == null &&
        (o.state == OpState.pending || isActiveIssue(o, all)),
  );
}

/// New changes that rebuild records the phone no longer holds although unsent or refused changes still point at them
/// (or are about them), from the saved history of those records. This repairs a record that was lost together with
/// its create (an older discard did that) and any similar loss. Nothing the owner chose is undone: a record whose
/// oldest change was discarded on purpose, or whose last change was a delete, is left alone.
/// [hasLocal] says whether a record with that id is held; [newOpId] gives a fresh operation id.
List<OutboxOp> orphanRepairs(
  List<OutboxOp> all,
  bool Function(String id) hasLocal, {
  required String Function() newOpId,
  required DateTime now,
}) {
  final live = [
    for (final o in all)
      if (o.state == OpState.pending || isActiveIssue(o, all)) o,
  ];
  final needed = <String>{
    for (final o in live) ...refsOf(o),
    for (final o in live)
      if (o.recordId != null && o.action == 'upsert') o.recordId!,
  };
  final byRecord = <String, List<OutboxOp>>{};
  for (final o in all) {
    final id = o.recordId;
    if (id != null) byRecord.putIfAbsent(id, () => []).add(o);
  }
  for (final h in byRecord.values) {
    h.sort((a, b) => (a.seq ?? 0).compareTo(b.seq ?? 0));
  }
  // The record as its saved changes would build it, or null when it should not be rebuilt.
  OutboxOp? plan(String id) {
    final history = byRecord[id];
    if (history == null || history.isEmpty) return null;
    if (history.any((o) => o.state == OpState.pending)) return null;
    if (history.last.action == 'delete') return null;
    if (history.first.resolution == 'discarded') return null;
    if (history.any((o) => o.action != 'upsert' && o.action != 'delete')){
      return null;}
    final merged = <String, dynamic>{};
    for (final o in history) {
      if (o.action == 'upsert') merged.addAll(o.payload);
    }
    if (merged.isEmpty) return null;
    return OutboxOp(
      opId: newOpId(),
      entity: history.first.entity,
      action: 'upsert',
      recordId: id,
      clientUpdatedAt: now,
      reason: 'Rebuilt from its saved history',
      payload: {...merged, 'id': id},
    );
  }

  final out = <OutboxOp>[];
  final made = <String>{};
  for (final id in needed) {
    if (hasLocal(id)) continue;
    final fix = plan(id);
    if (fix != null) {
      out.add(fix);
      made.add(id);
    }
  }
  // Things dropped together with a rebuilt record (its exercises, say) come back with it, so the workout is whole.
  // Only those dropped as a side effect (never ones the owner discarded or deleted), and only those that point at it.
  var grew = true;
  for (var round = 0; grew && round < 5; round++) {
    grew = false;
    for (final e in byRecord.entries) {
      final id = e.key;
      if (made.contains(id) || hasLocal(id)) continue;
      if (e.value.first.resolution != 'discarded_with_parent') continue;
      final fix = plan(id);
      if (fix == null) continue;
      final points = extractRefs(
        fix.payload,
      ).entries.any((r) => r.key != 'entity_id' && made.contains(r.value));
      if (!points) continue;
      out.add(fix);
      made.add(id);
      grew = true;
    }
  }
  return out;
}
