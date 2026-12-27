import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/routing/app_shell.dart';
import 'package:shaktikram/core/theme/app_theme.dart';
import 'package:shaktikram/features/training/presentation/training_editor_widgets.dart';

Widget _host(Widget child, {double width = 360, double textScale = 1.0}) => MaterialApp(
  theme: AppTheme.dark(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(
      body: Center(child: SizedBox(width: width, child: child)),
    ),
  ),
);

void main() {
  const labels = [
    'Home',
    'Training',
    'Skills',
    'Progress',
    'Lifestyle',
    'Reports',
    'Settings',
  ];

  for (final cfg in const [
    (width: 360.0, textScale: 1.0),
    (width: 320.0, textScale: 1.0),
    (width: 320.0, textScale: 1.5),
    (width: 360.0, textScale: 1.5),
  ]) {
    testWidgets(
      'bottom bar: only the selected section shows its name (${cfg.width.toInt()}px, ${cfg.textScale}x)',
      (tester) async {
        var selected = 0;
        await tester.pumpWidget(
          StatefulBuilder(
            builder:
                (context, setState) => _host(
                  AppBottomBar(
                    currentIndex: selected,
                    onSelected: (i) => setState(() => selected = i),
                  ),
                  width: cfg.width,
                  textScale: cfg.textScale,
                ),
          ),
        );
        for (var i = 0; i < labels.length; i++) {
          await tester.tap(find.byKey(Key('nav-${labels[i]}')));
          await tester.pumpAndSettle();
          expect(selected, i);
          for (final l in labels) {
            expect(find.text(l), l == labels[i] ? findsOneWidget : findsNothing);
          }
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  testWidgets('long muscle names wrap inside a narrow chip row', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            MuscleChip(
              'Transverse abdominis (deep core muscles)',
              selected: true,
              helping: true,
            ),
            MuscleChip('Upper abs (rectus abdominis)', selected: true),
          ],
        ),
        width: 220,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
