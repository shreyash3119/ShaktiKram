import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shaktikram/app.dart';
import 'package:shaktikram/core/auth/session_controller.dart';
import 'package:shaktikram/core/backend/reporting_gateway.dart';
import 'package:shaktikram/core/db/store_logic.dart';
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/routing/app_router.dart';
import 'package:shaktikram/core/sync/sync_status.dart';

import 'support/fakes.dart';
import 'support/memory_local_store.dart';

const _id = '00000000-0000-4000-8000-000000000001';

OutboxOp _create(String opId) => OutboxOp(
  opId: opId,
  entity: 'goals',
  action: 'upsert',
  recordId: _id,
  clientUpdatedAt: DateTime.utc(2026, 11, 12, 9),
  payload: {'id': _id, 'title': 'Cut'},
);

Future<void> _refuse(MemoryLocalStore store, String code) async {
  final op = await store.saveLocal(_create('op-1'));
  await store.recordResult(op, OpResult(opId: 'op-1', result: 'rejected', errorCode: code, message: 'server reason'));
}

void main() {
  group('sync status separates connection from data', () {
    late Harness h;
    late ProviderContainer c;

    setUp(() async {
      h = Harness.ready();
      c = ProviderContainer(overrides: h.overrides);
      addTearDown(c.dispose);
      c.read(sessionControllerProvider);
      await pumpEventQueue();
    });

    test('connected with an unresolved issue is "attention", not a failure, and is not "fully synced"', () async {
      await _refuse(h.local, 'validation_failed');
      await c.read(syncStatusProvider.notifier).syncNow(force: true);
      final s = c.read(syncStatusProvider);
      expect(s.phase, SyncPhase.attention);
      expect(s.issueCount, 1);
      expect(s.lastSyncAt, isNotNull, reason: 'the pull completed');
      expect(s.lastFullSyncAt, isNull, reason: 'a pull alone is not a full sync');
    });

    test('after the issue is settled the next sync is fully synced', () async {
      await _refuse(h.local, 'validation_failed');
      await c.read(syncStatusProvider.notifier).syncNow(force: true);
      await h.local.discardIssue('op-1');
      await c.read(syncStatusProvider.notifier).syncNow(force: true);
      final s = c.read(syncStatusProvider);
      expect(s.phase, SyncPhase.synced);
      expect(s.lastFullSyncAt, isNotNull);
    });

    test('held changes count as waiting, and the status says so', () async {
      await _refuse(h.local, 'internal_error');
      await h.local.saveLocal(OutboxOp(
        opId: 'op-2',
        entity: 'goals',
        action: 'upsert',
        recordId: _id,
        clientUpdatedAt: DateTime.utc(2026, 11, 12, 10),
        payload: {'id': _id, 'title': 'Cut 2'},
      ));
      await c.read(syncStatusProvider.notifier).refresh();
      final s = c.read(syncStatusProvider);
      expect((s.pendingCount, s.heldCount, s.issueCount), (1, 1, 1));
    });
  });

  testWidgets('Sync issues page: inspect an issue, then discard it with a confirmation', (tester) async {
    final h = Harness.ready();
    await _refuse(h.local, 'validation_failed');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...h.overrides, reportingConfiguredProvider.overrideWith((ref) => false)],
        child: const ShaktiKramApp(),
      ),
    );
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(Navigator).first)).go(AppRoutes.settingsSyncIssues);
    await tester.pumpAndSettle();

    expect(find.text('Goals · Save'), findsOneWidget);
    expect(find.textContaining('Your data is still on this phone'), findsOneWidget);

    await tester.tap(find.byKey(const Key('issue-op-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('detail-explanation')), findsOneWidget);
    expect(find.textContaining('server reason'), findsWidgets);
    await tester.scrollUntilVisible(
      find.byKey(const Key('act-discard')),
      200,
      scrollable: find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.byType(Scrollable)).first,
    );
    // An invalid value is not offered as a plain retry.
    expect(find.byKey(const Key('act-resubmit')), findsNothing);
    expect(find.byKey(const Key('act-edit')), findsOneWidget);
    await tester.tap(find.byKey(const Key('act-discard')));
    await tester.pumpAndSettle();
    expect(await h.local.issueCount(), 1, reason: 'nothing happens before the owner confirms');
    await tester.tap(find.byKey(const Key('issue-confirm')));
    await tester.pumpAndSettle();
    expect(await h.local.issueCount(), 0);
    expect(await h.local.get('goals', _id), isNull);
    expect(issueKind((await h.local.issueDetail('op-1'))!.op), IssueKind.invalid);
  });
}
