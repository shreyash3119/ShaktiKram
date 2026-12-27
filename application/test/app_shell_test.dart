import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/app.dart';
import 'package:shaktikram/core/sync/sync_status.dart';
import 'package:shaktikram/features/home/presentation/home_screen.dart';
import 'package:shaktikram/core/backend/reporting_gateway.dart';
import 'support/fakes.dart';

/// These tests run as a signed-in, registered phone, so the app opens on Home.
Future<void> _pumpApp(
  WidgetTester tester, {
  List<Override> extra = const [],
}) async {
  final h = Harness.ready();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...h.overrides,
        reportingConfiguredProvider.overrideWith((ref) => false),
        ...extra,
      ],
      child: const ShaktiKramApp(),
    ),
  );

  await tester.pumpAndSettle();
}

Finder _navLabel(String label) => find.byKey(Key('nav-$label'));

/// A line that only that screen shows (its subtitle).
Map<String, String> _subtitles() => {
  'Home': dateLine(DateTime.now()),
  'Training': 'Splits, exercises and workouts',
  'Skills': 'Stages, checkpoints & workout-based progress',
  'Progress': 'Worked out on this phone from your logs',
  'Lifestyle': 'Recovery, nutrition & daily habits',
  'Reports': 'Configure, generate, and manage data exports',
  'Settings': 'Profile, sync and data',
};

Future<void> _tapPill(WidgetTester tester, String label) async {
  await tester.tap(
    find.byKey(Key('tab-$label')),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on Home and shows the seven sections', (tester) async {
    await _pumpApp(tester);

    expect(find.text(_subtitles()['Home']!), findsOneWidget);
    expect(find.text(greetingFor(DateTime.now())), findsOneWidget);
    for (final label in [
      'Home',
      'Training',
      'Skills',
      'Progress',
      'Lifestyle',
      'Reports',
      'Settings',
    ]) {
      expect(
        _navLabel(label),
        findsOneWidget,
        reason: 'missing section $label',
      );
    }
  });

  testWidgets('tapping each section opens its screen', (tester) async {
    await _pumpApp(tester);

    for (final label in [
      'Training',
      'Skills',
      'Progress',
      'Lifestyle',
      'Reports',
      'Settings',
      'Home',
    ]) {
      await tester.tap(_navLabel(label));
      await tester.pumpAndSettle();

      expect(
        find.text(_subtitles()[label]!),
        findsOneWidget,
        reason: 'screen for $label did not open',
      );
    }
  });

  testWidgets('the Home header shows notifications/sync and Settings shows sync status', (tester) async {
    await _pumpApp(tester);
    expect(find.byKey(const Key('home-bell')), findsOneWidget);
    expect(find.byKey(const Key('home-refresh')), findsOneWidget);
    await tester.tap(_navLabel('Settings'));
    await tester.pumpAndSettle();
    final upToDate = find.text('Up to date');
    await tester.scrollUntilVisible(
      upToDate,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(upToDate, findsOneWidget);
  });

  testWidgets('the sync indicator shows the waiting count', (tester) async {
    await _pumpApp(
      tester,
      extra: [
        syncStatusProvider.overrideWith(
          () =>
              _FixedSync(const SyncStatus(SyncPhase.pending, pendingCount: 3)),
        ),
      ],
    );

    await tester.tap(_navLabel('Settings'));
    await tester.pumpAndSettle();
    final waiting = find.text('3 waiting');
    await tester.scrollUntilVisible(
      waiting,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(waiting, findsOneWidget);
  });

  testWidgets(
    'Home on an empty phone shows empty states and no sample values',
    (tester) async {
      await _pumpApp(tester);

      expect(find.text('No workout planned'), findsOneWidget);
      expect(find.text('Start workout'), findsOneWidget);
      expect(find.text('Readiness'), findsOneWidget);
      expect(find.text('Sample values'), findsNothing);
    },
  );

  testWidgets('Training sub-tabs switch the content', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_navLabel('Training'));
    await tester.pumpAndSettle();

    // Training Overview starts with Today and This week cards (Quick actions was removed in the Training update).
    final thisWeek = find.text('This week');
    await tester.scrollUntilVisible(
      thisWeek,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(thisWeek, findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await _tapPill(tester, 'Splits');
    expect(find.text('Your splits'), findsOneWidget);
    await _tapPill(tester, 'Exercises');
    expect(find.text('Browse and search movements'), findsOneWidget);
    expect(find.byKey(const Key('exercise-search')), findsOneWidget);
    await _tapPill(tester, 'History');
    expect(
      find.textContaining('Finished workouts show up here'),
      findsOneWidget,
    );
    await _tapPill(tester, 'Schedule');

    final scheduleHeading = find.text('No split active');
    await tester.scrollUntilVisible(
      scheduleHeading,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(scheduleHeading, findsOneWidget);
    expect(find.text('No split active'), findsOneWidget);
    expect(find.text('THIS WEEK'), findsOneWidget);
  });

  testWidgets('Progress, Lifestyle and Reports sub-tabs switch the content', (
    tester,
  ) async {
    await _pumpApp(tester);

    await tester.tap(_navLabel('Progress'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-Goals')));
    await tester.pumpAndSettle();
    expect(find.text('Milestones'), findsOneWidget);

    await tester.tap(_navLabel('Lifestyle'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-Nutrition')));
    await tester.pumpAndSettle();
    expect(find.text('Today’s meals'), findsOneWidget);

    await tester.tap(_navLabel('Reports'));
    await tester.pumpAndSettle();

    // No reporting service is set up in tests; scroll Reports' lazy list to the export readiness note.
    final noReportUrl = find.textContaining('This build has no REPORT_API_URL');
    await tester.scrollUntilVisible(
      noReportUrl,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(noReportUrl, findsWidgets);

    expect(
      find.text('Performance overview', skipOffstage: false),
      findsNothing,
    );
  });
}

class _FixedSync extends SyncStatusNotifier {
  _FixedSync(this._value);
  final SyncStatus _value;

  @override
  SyncStatus build() => _value;
}
