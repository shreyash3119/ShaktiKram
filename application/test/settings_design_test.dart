import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/app.dart';

import 'support/fakes.dart';

Future<void> _openSettings(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(ProviderScope(overrides: Harness.ready().overrides, child: const ShaktiKramApp()));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('nav-Settings')));
  await tester.pumpAndSettle();
}

Future<void> _openDataSync(WidgetTester tester) async {
  await _openSettings(tester);
  await tester.tap(find.text('Data & sync').first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the profile card has Age, Height and Weight on one line and a footer with the link', (tester) async {
    await _openSettings(tester);
    expect(find.byKey(const Key('profile-weight-value')), findsOneWidget);
    expect(find.byKey(const Key('profile-progress-link')), findsOneWidget);
    expect(find.text('Log in Progress ›'), findsOneWidget);
    final age = tester.getTopLeft(find.text('Age'));
    final height = tester.getTopLeft(find.text('Height'));
    final weight = tester.getTopLeft(find.text('Weight'));
    expect(age.dy, height.dy);
    expect(height.dy, weight.dy);
  });

  testWidgets('Server address starts collapsed, shows only the buttons and one status box', (tester) async {
    await _openDataSync(tester);
    expect(find.text('Custom Tailscale endpoints (optional)'), findsOneWidget);
    expect(find.byKey(const Key('server-data')), findsNothing);
    expect(find.byKey(const Key('server-save')), findsNothing);
    expect(find.byKey(const Key('server-test')), findsOneWidget);
    expect(find.byKey(const Key('server-check-signin')), findsOneWidget);
    expect(find.text('No connection check run yet.'), findsOneWidget);
  });

  testWidgets('Configure URLs shows both addresses masked, and the eye reveals one', (tester) async {
    await _openDataSync(tester);
    await tester.tap(find.byKey(const Key('server-configure')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('server-data'))).obscureText, isTrue);
    expect(tester.widget<TextField>(find.byKey(const Key('server-report'))).obscureText, isTrue);
    await tester.tap(find.byKey(const Key('server-data-eye')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('server-data'))).obscureText, isFalse);
    expect(tester.widget<TextField>(find.byKey(const Key('server-report'))).obscureText, isTrue);
    expect(find.byKey(const Key('server-save')), findsOneWidget);
    await tester.tap(find.byKey(const Key('server-configure')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server-data')), findsNothing);
  });

  testWidgets('the sync cards lost their repeated and long copy', (tester) async {
    await _openDataSync(tester);
    expect(find.byKey(const Key('sync-full')), findsNothing);
    expect(find.textContaining('Fully synced'), findsNothing);
  });
}
