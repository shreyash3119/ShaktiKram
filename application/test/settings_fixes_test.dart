import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/auth/session_controller.dart';
import 'package:shaktikram/core/notifications/reminder_settings.dart';
import 'package:shaktikram/core/security/app_lock.dart';
import 'package:shaktikram/core/sync/sync_status.dart';
import 'package:shaktikram/features/settings/data/profile.dart';

import 'support/fake_server.dart';
import 'support/fakes.dart';

void main() {
  group('profile', () {
    late Harness h;
    late ProviderContainer c;

    setUp(() async {
      final server = FakeServer();
      h = Harness.ready();
      c = ProviderContainer(overrides: h.overridesWith(server));
      addTearDown(c.dispose);
      await server.registerDevice(id: 'device-1', label: 'Test phone', platform: 'mobile');
      c.read(sessionControllerProvider);
      await pumpEventQueue();
    });

    test('nothing is stored before the first save', () async {
      expect(await c.read(profileRepositoryProvider).current(), isNull);
    });

    test('a saved profile, with a name, is read back and stays pending for sync', () async {
      await c.read(profileServiceProvider).save(
        name: '  Shreyash ',
        dateOfBirth: '2000-05-10',
        heightCm: 174,
        weightKg: 78.5,
        level: 'intermediate',
        now: DateTime(2026, 12, 9),
      );
      final p = (await c.read(profileRepositoryProvider).current())!;
      expect(p.name, 'Shreyash');
      expect(p.heightCm, 174);
      expect(p.weightKg, 78.5);
      expect(p.level, 'intermediate');
      expect(p.ageOn(DateTime(2026, 12, 9)), 26);
      expect(c.read(syncStatusProvider).pendingCount, greaterThan(0));
    });

    test('a second save is a new version of the same profile and keeps fields it does not change', () async {
      final s = c.read(profileServiceProvider);
      await s.save(name: 'A', heightCm: 170, now: DateTime(2026, 12, 9));
      final first = (await c.read(profileRepositoryProvider).current())!;
      await s.save(weightKg: 80, now: DateTime(2026, 12, 9));
      final second = (await c.read(profileRepositoryProvider).current())!;
      expect(second.entityId, first.entityId);
      expect(second.name, 'A');
      expect(second.heightCm, 170);
      expect(second.weightKg, 80);
    });

    test('values out of range are refused and nothing is saved', () async {
      final s = c.read(profileServiceProvider);
      expect(() => s.save(heightCm: 20), throwsArgumentError);
      expect(() => s.save(weightKg: 900), throwsArgumentError);
      expect(() => s.save(level: 'expert'), throwsArgumentError);
      expect(() => s.save(dateOfBirth: 'nonsense'), throwsArgumentError);
      expect(await c.read(profileRepositoryProvider).current(), isNull);
    });
  });

  group('app lock', () {
    ProviderContainer make() {
      final c = ProviderContainer(overrides: [reminderStoreProvider.overrideWithValue(MemoryReminderStore())]);
      addTearDown(c.dispose);
      return c;
    }

    test('the PIN is stored hashed, checked, and survives a restart', () async {
      final store = MemoryReminderStore();
      final c = ProviderContainer(overrides: [reminderStoreProvider.overrideWithValue(store)]);
      addTearDown(c.dispose);
      await c.read(appLockProvider.notifier).setPin('2468');
      expect(store.getString(AppLockController.kHash), isNot(contains('2468')));
      expect(await c.read(appLockProvider.notifier).verifyPin('2468'), isTrue);
      expect(await c.read(appLockProvider.notifier).verifyPin('1111'), isFalse);
      final c2 = ProviderContainer(overrides: [reminderStoreProvider.overrideWithValue(store)]);
      addTearDown(c2.dispose);
      expect(c2.read(appLockProvider).pinSet, isTrue);
      expect(c2.read(appLockProvider).locked, isTrue); // a cold start asks
    });

    test('five wrong tries block the next one', () async {
      final c = make();
      final lock = c.read(appLockProvider.notifier);
      await lock.setPin('2468');
      for (var i = 0; i < maxPinTries; i++) {
        expect(await lock.verifyPin('0000'), isFalse);
      }
      expect(await lock.verifyPin('2468'), isFalse); // blocked, even with the right PIN
      expect(lock.blockedSeconds, greaterThan(0));
    });

    test('a PIN must be 4 to 6 digits', () async {
      final lock = make().read(appLockProvider.notifier);
      expect(() => lock.setPin('12'), throwsArgumentError);
      expect(() => lock.setPin('12ab'), throwsArgumentError);
    });

    test('removing the PIN turns the lock off', () async {
      final c = make();
      final lock = c.read(appLockProvider.notifier);
      await lock.setPin('2468');
      await lock.removePin();
      expect(c.read(appLockProvider).pinSet, isFalse);
      expect(c.read(appLockProvider).enabled, isFalse);
    });
  });

  group('clearing data keeps unsynced changes', () {
    test('refused while changes are waiting', () async {
      final server = FakeServer();
      final h = Harness.ready();
      final c = ProviderContainer(overrides: h.overridesWith(server));
      addTearDown(c.dispose);
      await server.registerDevice(id: 'device-1', label: 'Test phone', platform: 'mobile');
      c.read(sessionControllerProvider);
      await pumpEventQueue();
      await c.read(profileServiceProvider).save(name: 'Keep me', now: DateTime(2026, 12, 9));
      await expectLater(h.local.clearSyncedData(), throwsStateError);
      expect((await c.read(profileRepositoryProvider).current())?.name, 'Keep me');
    });
  });
}
