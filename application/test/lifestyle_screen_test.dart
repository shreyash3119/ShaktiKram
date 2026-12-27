import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/app.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_providers.dart';
import 'package:shaktikram/features/lifestyle/data/lifestyle_readiness.dart';

import 'support/fakes.dart';

Future<Harness> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = Harness.ready();
  await tester.pumpWidget(
    ProviderScope(overrides: h.overrides, child: const ShaktiKramApp()),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('nav-Lifestyle')));
  await tester.pumpAndSettle();
  return h;
}

/// Scrolls [target] fully into view and waits for the layout before tapping it.
Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _pill(WidgetTester tester, String label) async {
  final tab = find.byKey(Key('tab-$label'));
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty phone shows empty states, not sample numbers', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byKey(const Key('tile-readiness')), findsOneWidget);
    expect(find.byKey(const Key('sync-strip')), findsOneWidget);
    expect(find.byKey(const Key('quick-checkin')), findsOneWidget);
    await _pill(tester, 'Nutrition');
    expect(find.text('No meals yet today.'), findsOneWidget);
    await _pill(tester, 'Supplements');
    expect(find.text('None added yet.'), findsOneWidget);
  });

  testWidgets('the Targets pill opens the global targets sheet', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const Key('lifestyle-targets')));
    await tester.pumpAndSettle();
    expect(find.text('Save targets'), findsOneWidget);
  });

  testWidgets('the check-in starts at the 4/5 presets and saves flipped values', (
    tester,
  ) async {
    final h = await _open(tester);
    await _pill(tester, 'Recovery');
    expect(find.byKey(const Key('readiness-percent')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('readiness-percent'))).data,
      '80%',
    );
    await _tapVisible(tester, find.byKey(const Key('checkin-adjust')));
    // Soreness 5 (best) is stored as 1 because the server reads soreness as "higher is worse".
    await _tapVisible(tester, find.byKey(const Key('checkin-1-4')));
    await _tapVisible(tester, find.byKey(const Key('checkin-save')));
    final rows = await h.local.list('daily_checkins');
    expect(rows.single['soreness'], 1);
    expect(rows.single['energy'], 4);
  });

  testWidgets('sleep, steps and cardio have no manual entry', (tester) async {
    await _open(tester);
    await _pill(tester, 'Recovery');
    expect(find.text('Save sleep'), findsNothing);
    await _pill(tester, 'Activity');
    expect(find.byKey(const Key('manual-steps')), findsNothing);
    expect(find.text('Save cardio'), findsNothing);
    expect(find.text('Remove'), findsNothing);
  });

  testWidgets('a meal can be added and logged from the sheet', (tester) async {
    final h = await _open(tester);
    await _pill(tester, 'Nutrition');
    await _tapVisible(tester, find.byKey(const Key('add-meal')));
    await tester.enterText(find.byKey(const Key('meal-title')), 'Rice bowl');
    await tester.tap(find.byKey(const Key('meal-log')));
    await tester.pumpAndSettle();
    expect((await h.local.list('meals')).single['title'], 'Rice bowl');
    expect((await h.local.list('meal_plan_entries')).single['status'], 'eaten');
  });

  testWidgets('the meal-logger deep link opens the Add meal sheet', (tester) async {
    await _open(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(ShaktiKramApp)));
    c.read(lifestyleFocusProvider.notifier).state = LifestyleFocus.mealLogger;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('meal-log')), findsOneWidget);
  });

  testWidgets('the Steps card opens the history with Day, Week and Month', (
    tester,
  ) async {
    await _open(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(ShaktiKramApp)));
    await c.read(lifestyleServiceProvider).setSteps(5000, source: 'device_import');
    await tester.pumpAndSettle();
    await _pill(tester, 'Activity');
    await _tapVisible(tester, find.byKey(const Key('steps-card')));
    expect(find.byKey(const Key('steps-total')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('steps-total'))).data,
      '5,000',
    );
    await tester.tap(find.byKey(const Key('steps-prev')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('steps-total'))).data, '0');
    await tester.tap(find.byKey(const Key('steps-next')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('steps-total'))).data,
      '5,000',
    );
    await tester.tap(find.byKey(const Key('steps-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('steps-card')), findsOneWidget);
  });

  testWidgets('a supplement can be added, snoozed and marked taken', (tester) async {
    final h = await _open(tester);
    await _pill(tester, 'Supplements');
    await _tapVisible(tester, find.byKey(const Key('add-supplement')));
    await tester.enterText(find.byKey(const Key('supplement-name')), 'Creatine');
    await _tapVisible(tester, find.byKey(const Key('supplement-save')));
    expect((await h.local.list('supplements')).single['name'], 'Creatine');
    expect(await h.local.list('supplement_phases'), hasLength(1));

    final id = (await h.local.list('supplements')).single['id'];
    await _tapVisible(tester, find.byKey(Key('snooze-$id')));
    expect(find.textContaining('Snoozed 1 h'), findsOneWidget);
    expect(await h.local.list('supplement_logs'), isEmpty);

    await _tapVisible(tester, find.byKey(Key('taken-$id')));
    expect((await h.local.list('supplement_logs')).single['outcome'], 'taken');
  });

  testWidgets('a saved meal can be deleted from Manage; logged meals keep their numbers', (tester) async {
    final h = await _open(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(ShaktiKramApp)));
    final svc = c.read(lifestyleServiceProvider);
    final id = await svc.saveMeal(title: 'Rice bowl', category: 'lunch', caloriesKcal: 600, proteinG: 30);
    await svc.logMealEaten(slot: 'lunch', mealId: id);
    await tester.pumpAndSettle();
    await _pill(tester, 'Nutrition');
    await _tapVisible(tester, find.textContaining('Manage (1)'));
    await tester.tap(find.byKey(Key('manage-meal-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-meal-confirm')));
    await tester.pumpAndSettle();
    expect(await h.local.list('meals'), isEmpty);
    expect(await h.local.list('meals', includeDeleted: true), hasLength(1));
    expect(find.text('No saved meals.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('dialog-close')));
    await tester.pumpAndSettle();
    expect(find.text('600 kcal'), findsOneWidget);
  });
}
