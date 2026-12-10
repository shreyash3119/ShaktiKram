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
    if (i.entity == op.entity && i.recordId != null && i.recordId == op.recordId) {
      return 'An earlier change to this record needs attention.';
    }
  }
  final refs = refsOf(op).toSet();
  for (final i in issues) {
    if (i.recordId != null && refs.contains(i.recordId) && !serverHasRecord(i)) {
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
}) {
  final issues = all.where((o) => isActiveIssue(o, all)).toList();
  final pending = all.where((o) => o.state == OpState.pending).toList();
  final reasons = <String, String>{};
  for (final o in pending) {
    final why = heldReason(o, issues, issueRecordOnServer);
    if (why != null) reasons[o.opId] = why;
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
        reasons[o.opId] =
            'It depends on a change that is being held back.';
        changed = true;
      }
    }
  }
  final live = [for (final o in pending) if (!reasons.containsKey(o.opId)) o];
  final queuedRecords = <String, int>{};
  for (final o in live) {
    final id = o.recordId;
    if (id != null) queuedRecords[id] = (queuedRecords[id] ?? 0) + 1;
  }
  final ready = <OutboxOp>[];
  final waiting = <OutboxOp>[];
  for (final o in live) {
    final dependsOnQueued = refsOf(o).any(
      (r) => r != o.recordId && !onServer(r) && (queuedRecords[r] ?? 0) > 0,
    );
    (dependsOnQueued ? waiting : ready).add(o);
  }
  if (ready.isEmpty && waiting.isNotEmpty) {
    ready.add(waiting.removeAt(0));
  }
  return PendingSplit(
    ready: ready,
    waiting: waiting,
    held: [for (final o in pending) if (reasons.containsKey(o.opId)) o],
    heldReasons: reasons,
  );
}

enum IssueKind { reference, conflict, duplicate, invalid, missing, unknown }

IssueKind issueKind(OutboxOp op) {
  if (op.state == OpState.conflict) return IssueKind.conflict;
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
      return [IssueAction.resubmit, if (serverCopyKnown) IssueAction.keepServer, IssueAction.discard];
    case IssueKind.duplicate:
      return [if (serverCopyKnown) IssueAction.resubmit, if (serverCopyKnown) IssueAction.keepServer, IssueAction.discard];
    case IssueKind.invalid:
      return [IssueAction.resubmitEdited, if (serverCopyKnown) IssueAction.keepServer, IssueAction.discard];
    case IssueKind.missing:
      return [if (serverCopyKnown) IssueAction.keepServer, IssueAction.discard];
    case IssueKind.unknown:
      return [IssueAction.resubmit, IssueAction.resubmitEdited, if (serverCopyKnown) IssueAction.keepServer, IssueAction.discard];
  }
}

/// Retries of an unknown failure with the same data stop after this many attempts in a chain.
const maxUnchangedRetries = 3;

/// Whether [corrected] is a fair correction of [original]: only existing fields change, and each keeps its kind
/// (text stays text, a number stays a number). Returns a sentence about the problem, or null when fine.
String? checkCorrectedPayload(Map<String, dynamic> original, Map<String, dynamic> corrected) {
  for (final e in corrected.entries) {
    if (!original.containsKey(e.key)) return 'A new field "${e.key}" cannot be added.';
    final a = original[e.key];
    final b = e.value;
    if (a == null || b == null) continue;
    final sameKind = (a is num && b is num) || (a is String && b is String) || (a is bool && b is bool) || (a.runtimeType == b.runtimeType);
    if (!sameKind) return 'The value of "${e.key}" must stay the same kind as before.';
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
  final edited = corrected != null && corrected.toString() != orig.payload.toString();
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
      if (!serverCopyKnown) return 'Sync first so the app knows the server version.';
    case IssueKind.conflict:
      if (!serverCopyKnown && orig.baseRev != null) return 'Sync first so the app knows the newest server version.';
    case IssueKind.unknown:
      if (!edited && depth + 1 >= maxUnchangedRetries) {
        return 'This failed the same way before. Correct a value, or discard it.';
      }
  }
  return null;
}
