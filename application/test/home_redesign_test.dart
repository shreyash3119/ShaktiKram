import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/app.dart';
import 'package:shaktikram/core/time/local_stamp.dart';
import 'package:shaktikram/features/home/data/quick_note.dart';

import 'support/fakes.dart';
import 'support/store_contract.dart';

Future<void> _open(WidgetTester tester, Harness h) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(ProviderScope(overrides: h.overrides, child: const ShaktiKramApp()));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

String _today() => localStampOf(DateTime.now()).localDate;

void main() {
  group('quick note text', () {
    test('tags and text round-trip', () {
      final stored = composeQuickNote(['Felt strong', 'Low sleep'], ' Squats moved well. ');
      expect(stored, 'Tags: Felt strong, Low sleep\nSquats moved well.');
      final back = parseQuickNote(stored);
      expect(back.tags, ['Felt strong', 'Low sleep']);
      expect(back.body, 'Squats moved well.');
    });

    test('plain notes written during a workout load as text with no tags', () {
      final back = parseQuickNote('Left knee a bit sore');
      expect(back.tags, isEmpty);
      expect(back.body, 'Left knee a bit sore');
    });

    test('nothing to keep gives null, so a cleared note is cleared', () {
      expect(composeQuickNote(const [], '  '), isNull);
    });
  });

  testWidgets('the dock has Log weight, Log meal, Quick note and History', (tester) async {
    await _open(tester, Harness.ready());
    for (final k in ['quick-log-weight', 'quick-log-meal', 'quick-note', 'quick-history']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    expect(find.byKey(const Key('quick-add-water')), findsNothing);
  });

  testWidgets('Log meal opens the Add meal sheet in Lifestyle', (tester) async {
    await _open(tester, Harness.ready());
    await tester.tap(find.byKey(const Key('quick-log-meal')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('meal-log')), findsOneWidget);
  });

  testWidgets('History opens Training on its History tab', (tester) async {
    await _open(tester, Harness.ready());
    await tester.tap(find.byKey(const Key('quick-history')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tab-History')), findsOneWidget);
    expect(find.text('Your splits'), findsNothing);
  });

  testWidgets('readiness shows the preset score before any check-in, and Check in goes to Lifestyle', (tester) async {
    await _open(tester, Harness.ready());
    expect(tester.widget<Text>(find.byKey(const Key('home-readiness-percent'))).data, '80%');
    expect(find.text('Preset values'), findsOneWidget);
    expect(find.text('Sleep not recorded'), findsOneWidget);
    await _tapVisible(tester, find.text('Check in ›'));
    // Check in opens Lifestyle > Recovery with the check-in card already expanded (Adjust button hidden).
    expect(find.byKey(const Key('checkin-save')), findsOneWidget);
  });

  testWidgets('Log weight saves one reading and Home shows it, read-only, with its time', (tester) async {
    final h = Harness.ready();
    await _open(tester, h);
    await tester.tap(find.byKey(const Key('quick-log-weight')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-weight-stamp')), findsOneWidget);
    expect(find.text('Body fat (%)'), findsNothing);
    await tester.enterText(find.byKey(const Key('quick-weight-field')), '73.0');
    await tester.tap(find.byKey(const Key('quick-weight-save')));
    await tester.pumpAndSettle();
    final rows = await h.local.list('body_measurements');
    expect(rows.single['measurement_type'], 'weight');
    expect(rows.single['value'], 73.0);
    final weight = find.byKey(const Key('home-weight-value'));
    await tester.scrollUntilVisible(weight, 300, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<Text>(weight).data, '73 kg');
  });

  testWidgets('the Lifestyle today card counts water and opens the add-water dialog', (tester) async {
    final h = Harness.ready();
    await _open(tester, h);
    final waterTile = find.byKey(const Key('home-tile-water'));
    await tester.scrollUntilVisible(waterTile, 300, scrollable: find.byType(Scrollable).first);
    await _tapVisible(tester, waterTile);
    await tester.tap(find.byKey(const Key('water-500')));
    await tester.pumpAndSettle();
    expect(find.text('500 ml'), findsWidgets);
  });

  testWidgets('Quick note on a day with a finished workout edits that workout’s note', (tester) async {
    final h = Harness.ready();
    await h.local.applyPulled([
      pulled('workout_sessions', 1, {
        'id': uid(1),
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'local_date': _today(),
        'status': 'completed',
        'name': 'Push A',
        'notes': 'Left knee a bit sore',
      }),
    ], 1);
    await _open(tester, h);
    await tester.tap(find.byKey(const Key('quick-note')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-note-workout')), findsOneWidget);
    expect(find.text('Left knee a bit sore'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tag-Felt strong')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-note-save')));
    await tester.pumpAndSettle();
    final s = (await h.local.list('workout_sessions')).single;
    expect(s['notes'], 'Tags: Felt strong\nLeft knee a bit sore');
  });

  testWidgets('Quick note today with no workout keeps the note on a new plan entry', (tester) async {
    final h = Harness.ready();
    await _open(tester, h);
    await tester.tap(find.byKey(const Key('quick-note')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-note-field')), 'Rest day walk');
    await tester.tap(find.byKey(const Key('quick-note-save')));
    await tester.pumpAndSettle();
    final e = (await h.local.list('schedule_entries')).single;
    expect(e['local_date'], _today());
    expect(e['notes'], 'Rest day walk');
  });

  testWidgets('Settings shows the latest weigh-in, not a typed weight', (tester) async {
    final h = Harness.ready();
    await h.local.applyPulled([
      pulled('body_measurements', 1, {
        'id': uid(1),
        'measurement_type': 'weight',
        'value': 74.5,
        'unit': 'kg',
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'local_date': _today(),
      }),
    ], 1);
    await _open(tester, h);
    await tester.tap(find.byKey(const Key('nav-Settings')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('profile-weight-value'))).data, '74.5 kg');
  });
}
