import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/app.dart';
import 'package:shaktikram/core/backend/backend_error.dart';

import 'support/fakes.dart';
import 'support/store_contract.dart';

Future<void> _open(WidgetTester tester, Harness h) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(overrides: h.overrides, child: const ShaktiKramApp()),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(const Key('nav-Progress')),
  );
  await tester.pumpAndSettle();
}

Future<void> _pill(WidgetTester tester, String label) async {
  final tab = find.byKey(Key('tab-$label'));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty phone shows empty states, not sample numbers', (tester) async {
    final h = Harness.ready();

    await _open(tester, h);

    expect(find.byKey(const Key('strength-change')), findsOneWidget);
    expect(find.textContaining('Log a lift in at least two workouts'), findsOneWidget);
    expect(find.text('Log a few workouts to see which regions you train.'), findsOneWidget);
    expect(find.textContaining('Set a weight goal with a target date'), findsOneWidget);

    await _pill(tester, 'Strength');
    expect(find.text('Finish a workout to see how an exercise is progressing.'), findsOneWidget);
    expect(find.text('PR history'), findsOneWidget);

    await _pill(tester, 'Goals');
    expect(find.text('Set a weight goal and log your weight to see where you are heading.'), findsOneWidget);
    expect(find.text('No goals yet. Create one to track it here.'), findsOneWidget);
    expect(find.text('New goal'), findsOneWidget);
    expect(find.text('Archived goals (0)'), findsOneWidget);
  });

  testWidgets('Body and Muscles show their empty states and actions', (tester) async {
    final h = Harness.ready();
    await _open(tester, h);

    await _pill(tester, 'Body');
    expect(find.text('Log your weight on at least two days to see a chart.'), findsOneWidget);
    expect(find.byKey(const Key('progress-log-weight')), findsOneWidget);
    expect(find.byKey(const Key('measure-body-fat')), findsOneWidget);
    expect(find.text('No body fat reading yet.'), findsOneWidget);
    expect(find.text('Body fat history'), findsOneWidget);
    expect(find.text('Add in Lifestyle'), findsNothing);
    expect(find.textContaining('Dots are daily weights'), findsNothing);

    await _pill(tester, 'Muscles');
    expect(find.byKey(const Key('muscle-map')), findsOneWidget);
    expect(find.byKey(const Key('muscle-gaps')), findsOneWidget);
    expect(find.text('Your ratings'), findsOneWidget);
    expect(find.text('Rate your muscles'), findsOneWidget);
  });

  testWidgets('Measure body fat opens a centered dialog, calculates (male Navy) and saves', (tester) async {
    final h = Harness.ready();
    await _open(tester, h);
    await _pill(tester, 'Body');
    await tester.ensureVisible(find.byKey(const Key('measure-body-fat')));
    await tester.tap(find.byKey(const Key('measure-body-fat')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byKey(const Key('navy-hip')), findsNothing);
    expect(find.text('Male'), findsNothing);
    // Save does nothing until Calculate has run.
    await tester.tap(find.byKey(const Key('navy-save')));
    await tester.pumpAndSettle();
    expect(await h.local.list('body_measurements'), isEmpty);
    await tester.enterText(find.byKey(const Key('navy-height')), '176');
    await tester.enterText(find.byKey(const Key('navy-neck')), '38.5');
    await tester.enterText(find.byKey(const Key('navy-waist')), '81.5');
    await tester.tap(find.byKey(const Key('navy-estimate')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('navy-save')));
    await tester.pumpAndSettle();
    final rows = await h.local.list('body_measurements');
    final fat = rows.where((r) => r['measurement_type'] == 'body_fat').single;
    expect(fat['method'], 'circumference_estimate');
    expect('${fat['notes']}', contains('neck:38.5'));
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('a logged weight shows on the Body tab', (tester) async {
    final h = Harness.ready();
    await h.local.applyPulled([
      pulled('body_measurements', 1, {
        'id': uid(1),
        'occurred_at': '2026-11-10T07:00:00Z',
        'local_date': '2026-11-10',
        'tz_offset_minutes': 0,
        'measurement_type': 'weight',
        'value': 78,
        'source': 'manual',
      }),
    ], 1);
    await _open(tester, h);

    await _pill(tester, 'Body');
    expect(tester.widget<Text>(find.byKey(const Key('body-weight-value'))).data, '78.0 kg');
    expect(find.byKey(const Key('body-weight-row')), findsOneWidget);
  });

  testWidgets(
    'records and goals on the phone are shown, goal progress comes from the server',
    (tester) async {
      final h = Harness.ready();
      await h.local.applyPulled([
        pulled('personal_records', 1, {
          'id': uid(1),
          'kind': 'max_weight',
          'value': 85,
          'achieved_on': '2026-11-10',
          'session_id': uid(50),
          'exercise_id': uid(60),
        }),
        pulled('goals', 2, {
          'id': uid(2),
          'type': 'strength',
          'title': 'Bench 90 kg',
          'status': 'active',
          'start_date': '2026-10-01',
          'target_value': 90,
        }),
        pulled('goals', 3, {
          'id': uid(3),
          'type': 'body',
          'title': 'Lean bulk',
          'status': 'abandoned',
          'start_date': '2026-01-01',
          'target_value': 80,
          'target_unit': 'kg',
        }),
      ], 3);
      h.gateway.viewRows['v_goal_progress'] = [
        {
          'goal_id': uid(2),
          'title': 'Bench 90 kg',
          'goal_status': 'active',
          'progress_status': 'on_track',
          'progress_pct': 80,
          'reached': false,
          'current_value': 85,
          'target_value': 90,
        },
      ];
      await _open(tester, h);
      await _pill(tester, 'Strength');
      expect(find.textContaining('Heaviest weight'), findsWidgets);

      await _pill(tester, 'Goals');
      expect(find.text('Bench 90 kg'), findsWidgets);
      expect(find.text('Active'), findsOneWidget);
      expect(find.textContaining('On track (80%)'), findsOneWidget);
      expect(find.text('Archived goals (1)'), findsOneWidget);
      expect(find.textContaining('Lean bulk (archived) · target 80 kg'), findsOneWidget);
    },
  );

  testWidgets(
    'when the server cannot be reached the saved answer stays and is labelled offline',
    (tester) async {
      final h = Harness.ready();
      await h.local.applyPulled([
        pulled('goals', 1, {
          'id': uid(2),
          'type': 'strength',
          'title': 'Bench 90 kg',
          'status': 'active',
          'start_date': '2026-10-01',
        }),
      ], 1);
      await h.local.writeInsight(
        'view:v_goal_progress',
        '[{"goal_id":"${uid(2)}","title":"Bench 90 kg","goal_status":"active","progress_status":"behind","progress_pct":40}]',
        DateTime.now().subtract(const Duration(hours: 5)),
      );
      h.gateway.insightError = const BackendError.unreachable();
      await _open(tester, h);
      await _pill(tester, 'Goals');
      expect(find.textContaining('Behind (40%)'), findsOneWidget);
      expect(find.byKey(const Key('insight-status')), findsWidgets);
    },
  );

  testWidgets('the info button explains where the numbers come from', (tester) async {
    await _open(tester, Harness.ready());
    await tester.tap(find.byKey(const Key('progress-info')));
    await tester.pumpAndSettle();
    expect(find.text('About these numbers'), findsOneWidget);
    expect(find.byKey(const Key('progress-refresh')), findsOneWidget);
  });
}
