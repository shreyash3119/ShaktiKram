import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/app.dart';
import 'package:shaktikram/core/backend/reporting_gateway.dart';
import 'package:shaktikram/core/notifications/notification_gateway.dart';
import 'package:shaktikram/core/routing/app_router.dart';
import 'package:shaktikram/core/theme/app_theme.dart';
import 'package:shaktikram/features/skills/presentation/skill_detail_screen.dart';
import 'package:shaktikram/features/skills/presentation/skills_screen.dart';

import '../support/fakes.dart';

void main() {
  tearDown(() {
    tappedNotificationPayload.value = null;
  });

  testWidgets('cold-start milestone payload waits for SessionPhase.ready and opens skill detail', (tester) async {
    final h = Harness.ready();
    tappedNotificationPayload.value = 'skills:l_sit';

    final container = ProviderContainer(
      overrides: [
        ...h.overrides,
        reportingConfiguredProvider.overrideWith((ref) => false),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ShaktiKramApp(),
      ),
    );
    // Use bounded pumps because SkillDetailScreen displays an indeterminate loader while KB assets load.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tappedNotificationPayload.value, isNull);
    final router = container.read(routerProvider);
    expect(router.routerDelegate.currentConfiguration.uri.path, AppRoutes.skillDetail('l_sit'));
    expect(find.byType(SkillDetailScreen), findsOneWidget);
    expect(router.canPop(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scheduled Skills practice nudge payload opens Skills overview', (tester) async {
    final h = Harness.ready();
    tappedNotificationPayload.value = 'v1|skills_reminders|weekly|18:0|1|x|UTC|Skill practice|Body';

    final container = ProviderContainer(
      overrides: [
        ...h.overrides,
        reportingConfiguredProvider.overrideWith((ref) => false),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ShaktiKramApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tappedNotificationPayload.value, isNull);
    final router = container.read(routerProvider);
    expect(router.routerDelegate.currentConfiguration.uri.path, AppRoutes.skills);
    expect(tester.takeException(), isNull);
  });

  for (final cfg in const [
    (width: 320.0, textScale: 1.5),
    (width: 360.0, textScale: 1.5),
  ]) {
    testWidgets(
      'Skills empty overview fits cleanly at ${cfg.width.toInt()}px and ${cfg.textScale}x font scale',
      (tester) async {
        final h = Harness.ready();
        tester.view.physicalSize = Size(cfg.width, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: h.overrides,
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(cfg.textScale)),
                child: const Scaffold(body: SkillsScreen()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No skills started'), findsOneWidget);
        expect(find.text('Explore skills'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
