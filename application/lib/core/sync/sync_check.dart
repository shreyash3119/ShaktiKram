import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/local_store.dart';
import '../db/sync_models.dart';
import 'change_writer.dart';
import 'sync_status.dart';

class CheckStep {
  const CheckStep(this.name, this.passed, this.detail);

  final String name;
  final bool passed;
  final String detail;
}

/// A live end-to-end test of the write path for development: creates a meal named "SYNC CHECK ...", changes it, then
/// deletes it (soft delete), syncing and reading back after each step. Uses whatever Supabase project the app is
/// configured for, so it must only be run against a development project. It stops at the first failed step.
class SyncCheck {
  SyncCheck({
    required this.store,
    required this.writer,
    required this.sync,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LocalStore store;
  final ChangeWriter writer;

  /// Runs a full sync round and returns a problem in plain words, or null when it went fine.
  final Future<String?> Function() sync;
  final DateTime Function() _clock;

  static const entity = 'meals';

  /// The check's own changes that are not settled: queued or held, or refused. Other records' problems are not the
  /// check's problems and never change its result.
  Future<({List<String> waiting, List<OutboxOp> refused})> _own(String id) async {
    return (
      waiting: <String>[
        for (final o in await store.pendingOps(limit: 100000))
          if (o.recordId == id) o.opId,
        for (final o in await store.heldOps())
          if (o.recordId == id) o.opId,
      ],
      refused: [
        for (final o in await store.issues())
          if (o.recordId == id) o,
      ],
    );
  }

  /// Runs the check, then removes its test meal when that is safe. Only the check's own record is ever touched; a
  /// refused change of any other record is left exactly as it was.
  Future<List<CheckStep>> run() async {
    final steps = <CheckStep>[];
    final issuesBefore = {for (final o in await store.issues()) o.opId};
    final created = <String>[];
    try {
      await _steps(steps, created);
    } finally {
      if (created.isNotEmpty && steps.any((s) => !s.passed)) {
        final id = created.single;
        final own = await _own(id);
        final local = await store.get(entity, id);
        // A record with a refused change is evidence: leave it. Otherwise soft-delete the test meal.
        if (own.refused.isEmpty && local != null && local['deleted_at'] == null) {
          await writer.delete(entity, id);
        }
      }
    }
    final unrelated = [
      for (final o in await store.issues())
        if (!issuesBefore.contains(o.opId) && !created.contains(o.recordId)) o,
    ].length;
    if (unrelated > 0) {
      steps.add(
        CheckStep(
          'Other problems',
          true,
          '$unrelated other change${unrelated == 1 ? '' : 's'} not part of this check '
              'appeared in Sync issues. They were not touched.',
        ),
      );
    }
    return steps;
  }

  Future<void> _steps(List<CheckStep> steps, List<String> created) async {
    void fail(String name, String detail) =>
        steps.add(CheckStep(name, false, detail));

    final title = 'SYNC CHECK ${_clock().toUtc().toIso8601String()}';

    // 1. Create on the phone.
    final id = await writer.upsert(entity, {
      'title': title,
      'category': 'snack',
      'notes': 'Created by the sync check. Safe to delete.',
    });
    created.add(id);
    final local = await store.get(entity, id);
    if (local == null || local['title'] != title) {
      fail('Save on the phone', 'The new record was not found in the local database.');
      return;
    }
    steps.add(const CheckStep('Save on the phone', true, 'Stored locally before anything was sent.'));

    // A step passes only when this record's own changes are all accepted.
    Future<String?> ownProblem() async {
      final own = await _own(id);
      if (own.refused.isNotEmpty) {
        final i = own.refused.last;
        return 'Not accepted: ${i.errorCode ?? ''} ${i.message ?? ''}'.trim();
      }
      if (own.waiting.isNotEmpty) return 'Still waiting to be sent.';
      return null;
    }

    // 2. Send it and read it back.
    var problem = await sync();
    if (problem != null) return fail('Create on the server', problem);
    var back = await store.get(entity, id);
    final rev1 = back?['rev'];
    final notAccepted = await ownProblem();
    if (notAccepted != null) return fail('Create on the server', notAccepted);
    if (rev1 is! int || back?['created_at'] == null) {
      return fail('Create on the server', 'The server copy did not come back with a revision.');
    }
    steps.add(CheckStep('Create on the server', true, 'Accepted. Revision $rev1.'));

    // 3. Edit.
    await writer.upsert(entity, {'title': '$title (edited)'}, id: id);
    problem = await sync();
    back = await store.get(entity, id);
    final rev2 = back?['rev'];
    if (problem != null) return fail('Edit on the server', problem);
    if (back?['title'] != '$title (edited)' || rev2 is! int || rev2 <= rev1 || await ownProblem() != null) {
      return fail('Edit on the server', 'The edit did not come back from the server (revision $rev1 to $rev2).');
    }
    steps.add(CheckStep('Edit on the server', true, 'Accepted. Revision $rev2.'));

    // 4. Delete.
    await writer.delete(entity, id);
    problem = await sync();
    back = await store.get(entity, id);
    final rev3 = back?['rev'];
    if (problem != null) return fail('Delete on the server', problem);
    if (back?['deleted_at'] == null || rev3 is! int || rev3 <= rev2 || await ownProblem() != null) {
      return fail('Delete on the server', 'The delete did not come back from the server.');
    }
    if ((await store.list(entity)).any((r) => r['id'] == id)) {
      return fail('Delete on the server', 'The record still shows in the list.');
    }
    steps.add(CheckStep('Delete on the server', true, 'Marked deleted. Revision $rev3.'));
    steps.add(const CheckStep('Final state', true, "This check's own changes are all settled."));
  }
}

final syncCheckProvider = Provider<SyncCheck>((ref) {
  return SyncCheck(
    store: ref.read(localStoreProvider),
    writer: ref.read(changeWriterProvider),
    sync: () async {
      await ref.read(syncStatusProvider.notifier).syncNow(force: true);
      final status = ref.read(syncStatusProvider);
      return switch (status.phase) {
        SyncPhase.offline => 'No connection to the server.',
        SyncPhase.error when status.message != null => status.message,
        _ => null,
      };
    },
  );
});
