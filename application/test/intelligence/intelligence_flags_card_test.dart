import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/notifications/reminder_settings.dart'
    show ReminderStore, reminderStoreProvider;
import 'package:shaktikram/core/theme/app_theme.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_composer_providers.dart'
    show intelligenceFeatureFlagsProvider, loadPersistedIntelligenceFlags;
import 'package:shaktikram/features/settings/presentation/intelligence_flags_card.dart';

class _MemStore implements ReminderStore {
  final Map<String, Object?> _m = <String, Object?>{};
  @override
  bool? getBool(String key) => _m[key] as bool?;
  @override
  int? getInt(String key) => _m[key] as int?;
  @override
  String? getString(String key) => _m[key] as String?;
  @override
  Future<void> remove(String key) async => _m.remove(key);
  @override
  Future<void> setBool(String key, bool value) async => _m[key] = value;
  @override
  Future<void> setInt(String key, int value) async => _m[key] = value;
  @override
  Future<void> setString(String key, String value) async => _m[key] = value;
}

void main() {
  testWidgets(
    'IntelligenceFlagsCard starts collapsed with all 7 flags off and toggles independently',
    (tester) async {
      final store = _MemStore();
      final container = ProviderContainer(
        overrides: [reminderStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const Scaffold(
              body: SingleChildScrollView(child: IntelligenceFlagsCard()),
            ),
          ),
        ),
      );

      // Collapsed by default, shows "All off", zero switches rendered yet.
      expect(find.text('All off'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);

      // Expand to reveal all 7 independent switches, all false.
      await tester.tap(find.byKey(const Key('intel-flags-toggle')));
      await tester.pumpAndSettle();
      expect(find.byType(SwitchListTile), findsNWidgets(7));
      for (final sw in tester.widgetList<SwitchListTile>(find.byType(SwitchListTile))) {
        expect(sw.value, isFalse);
      }

      // Toggle only Stage 1 (M2 descriptive wellness) on and verify persistence.
      await tester.tap(find.byKey(const Key('intel-flag-m2')));
      await tester.pumpAndSettle();
      expect(find.text('1 on'), findsOneWidget);

      final persisted = loadPersistedIntelligenceFlags(store);
      expect(persisted.m2DescriptiveWellness, isTrue);
      expect(persisted.shadowModeEnabled, isFalse);
      expect(persisted.m4BodyMetrics, isFalse);
      expect(persisted.m1StrengthAnalytics, isFalse);
      expect(persisted.m4RfmEstimates, isFalse);
      expect(persisted.m3ExposureAnalytics, isFalse);
      expect(persisted.m3Recommendations, isFalse);
      expect(container.read(intelligenceFeatureFlagsProvider).m2DescriptiveWellness, isTrue);

      // Toggle back off cleanly.
      await tester.tap(find.byKey(const Key('intel-flag-m2')));
      await tester.pumpAndSettle();
      expect(find.text('All off'), findsOneWidget);
      expect(loadPersistedIntelligenceFlags(store).m2DescriptiveWellness, isFalse);
    },
  );
}
