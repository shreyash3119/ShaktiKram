/// Where a queued change stands.
enum OpState {
  /// Waiting to be sent (or to be sent again).
  pending,

  /// The server refused it. Kept so the owner can see it.
  rejected,

  /// Another device changed the record and the server kept its copy.
  conflict,
}

/// One queued change. Becomes an element of `p_operations` for `api_apply_operations`.
class OutboxOp {
  const OutboxOp({
    this.seq,
    required this.opId,
    required this.entity,
    required this.action,
    this.recordId,
    this.baseRev,
    required this.clientUpdatedAt,
    this.reason,
    this.payload = const {},
    this.state = OpState.pending,
    this.attempts = 0,
    this.errorCode,
    this.message,
    this.replacesOpId,
    this.resolvedAt,
    this.resolution,
  });

  /// Order of creation. Set by the store; it is the `seq` sent to the server.
  final int? seq;
  final String opId;
  final String entity;

  /// `upsert`, `delete` or `new_version`.
  final String action;
  final String? recordId;

  /// The `rev` of the record when it was last seen. Null for a create.
  final int? baseRev;
  final DateTime clientUpdatedAt;
  final String? reason;
  final Map<String, dynamic> payload;
  final OpState state;
  final int attempts;
  final String? errorCode;
  final String? message;

  /// For a replacement: the refused operation it retries. The refused one stays as history until this is accepted.
  final String? replacesOpId;

  /// When the issue was settled (null while it still needs attention), and how: `applied`, `server_version`,
  /// `discarded` or `discarded_with_parent`.
  final DateTime? resolvedAt;
  final String? resolution;

  OutboxOp copyWith({
    int? seq,
    int? baseRev,
    OpState? state,
    int? attempts,
    String? errorCode,
    String? message,
    String? replacesOpId,
    Map<String, dynamic>? payload,
  }) {
    return OutboxOp(
      seq: seq ?? this.seq,
      opId: opId,
      entity: entity,
      action: action,
      recordId: recordId,
      baseRev: baseRev ?? this.baseRev,
      clientUpdatedAt: clientUpdatedAt,
      reason: reason,
      payload: payload ?? this.payload,
      state: state ?? this.state,
      attempts: attempts ?? this.attempts,
      errorCode: errorCode ?? this.errorCode,
      message: message ?? this.message,
      replacesOpId: replacesOpId ?? this.replacesOpId,
      resolvedAt: resolvedAt,
      resolution: resolution,
    );
  }

  /// The operation as the server expects it (contract section 10).
  Map<String, dynamic> toWire() => {
    'op_id': opId,
    'seq': seq,
    'entity': entity,
    'action': action,
    if (recordId != null) 'record_id': recordId,
    if (baseRev != null) 'base_rev': baseRev,
    'client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
    if (reason != null) 'reason': reason,
    'payload': payload,
  };
}

/// The server's answer for one operation.
class OpResult {
  const OpResult({
    required this.opId,
    required this.result,
    this.rev,
    this.errorCode,
    this.message,
    this.originalResult,
  });

  final String opId;

  /// `applied`, `duplicate`, `rejected` or `conflict`.
  final String result;
  final int? rev;
  final String? errorCode;
  final String? message;

  /// For a `duplicate` of an operation seen before: what happened the first time.
  final String? originalResult;

  factory OpResult.fromJson(Map<String, dynamic> json) {
    return OpResult(
      opId: json['op_id'] as String,
      result: json['result'] as String,
      rev: (json['rev'] as num?)?.toInt(),
      errorCode: json['error_code'] as String?,
      message: json['message'] as String?,
      originalResult: json['original_result'] as String?,
    );
  }

  /// What to treat the operation as: `applied`, `rejected`, `conflict` or `ignored`.
  ///
  /// A `duplicate` is not success by itself. It comes in two kinds:
  /// - A replay of an operation the server recorded earlier (`original_result` is set). The answer is whatever
  ///   happened the first time, so only a first-time `applied` counts as applied.
  /// - The server already has that record id but this operation changed nothing (a re-sent create, or an edit without
  ///   `base_rev`). The change was not applied, so it is `ignored` and shown to the owner, never dropped silently.
  String get outcome {
    if (result != 'duplicate') return result;
    return switch (originalResult) {
      'applied' => 'applied',
      'rejected' => 'rejected',
      'conflict' => 'conflict',
      _ => 'ignored',
    };
  }

  /// Error code to keep with a change that was not applied.
  String? get issueCode =>
      errorCode ?? (outcome == 'ignored' ? 'duplicate_ignored' : null);

  /// Explanation to keep with a change that was not applied.
  String? get issueMessage =>
      message ??
      (outcome == 'ignored'
          ? 'The server already had a record with this id, so this change was not applied.'
          : null);
}

/// One changed row from `api_pull_changes`.
class PulledRow {
  const PulledRow({
    required this.entity,
    required this.rev,
    required this.record,
  });

  final String entity;
  final int rev;
  final Map<String, dynamic> record;

  factory PulledRow.fromJson(Map<String, dynamic> json) {
    return PulledRow(
      entity: json['entity'] as String,
      rev: (json['rev'] as num).toInt(),
      record: Map<String, dynamic>.from(json['record'] as Map),
    );
  }
}

class PullPage {
  const PullPage({
    required this.rows,
    required this.nextRev,
    required this.hasMore,
  });

  final List<PulledRow> rows;
  final int nextRev;
  final bool hasMore;

  factory PullPage.fromJson(Map<String, dynamic> json) {
    return PullPage(
      rows: [
        for (final r in (json['rows'] as List? ?? const []))
          PulledRow.fromJson(Map<String, dynamic>.from(r as Map)),
      ],
      nextRev: (json['next_rev'] as num?)?.toInt() ?? 0,
      hasMore: json['has_more'] == true,
    );
  }
}

/// What the outbox holds, for the status line and the Sync issues page.
class IssueCounts {
  const IssueCounts({
    this.pending = 0,
    this.held = 0,
    this.rejected = 0,
    this.conflict = 0,
  });

  /// Waiting to be sent.
  final int pending;

  /// Pending, but kept back because an earlier change to the same record, or a record it points to, needs attention.
  final int held;
  final int rejected;
  final int conflict;

  int get issues => rejected + conflict;
}

/// Everything known about one issue, for the detail view. Information from this phone only: [cachedServer] is the
/// copy received at the last pull, not a fresh answer from the server.
class IssueDetail {
  const IssueDetail({
    required this.op,
    this.history = const [],
    this.local,
    this.cachedServer,
    this.cachedServerRev,
    this.laterOps = const [],
    this.missingRefs = const [],
  });

  final OutboxOp op;

  /// Earlier refused attempts this one replaces, newest first.
  final List<OutboxOp> history;

  /// The record as the app shows it now (null when it is not on the phone).
  final Map<String, dynamic>? local;

  /// The server's copy as of the last pull (null when the server has none, or it was never pulled).
  final Map<String, dynamic>? cachedServer;
  final int? cachedServerRev;

  /// Pending changes held back behind this issue (same record, or pointing at this record).
  final List<OutboxOp> laterOps;

  /// Records this change points to that are neither on the server nor queued to be sent.
  final List<String> missingRefs;
}
