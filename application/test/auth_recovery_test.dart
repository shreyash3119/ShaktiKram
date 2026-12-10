import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shaktikram/core/auth/session_controller.dart';
import 'package:shaktikram/core/backend/backend_error.dart';
import 'package:shaktikram/core/config/server_settings.dart';
import 'package:shaktikram/core/sync/sync_status.dart';

import 'support/fake_server.dart';
import 'support/fakes.dart';

void main() {
  group('why the sign-in was refused', () {
    test('each cause is told apart from the server message', () {
      const expired = BackendError('unauthorized', 'JWT expired');
      const notOwner = BackendError('unauthorized', 'owner sign-in required');
      const none = BackendError('unauthorized', 'sign in first: no saved sign-in on this phone');
      expect(expired.isAuthRejected, isTrue);
      expect(expired.authCause, contains('expired'));
      expect(notOwner.authCause, contains('owner'));
      expect(none.authCause, contains('no valid sign-in'));
    });

    test('an unknown device and a different owner are not "sign-in refused"', () {
      expect(const BackendError('unauthorized', 'device is not registered').isAuthRejected, isFalse);
      expect(const BackendError('unauthorized', 'this app already has an owner').isAuthRejected, isFalse);
    });
  });

  group('automatic retries back off while the sign-in is refused', () {
    late Harness h;
    late ProviderContainer c;

    setUp(() async {
      final server = FakeServer();
      h = Harness.ready();
      h.gateway.pullError = const BackendError('unauthorized', 'JWT expired');
      c = ProviderContainer(overrides: h.overridesWith(h.gateway));
      addTearDown(c.dispose);
      await server.registerDevice(id: 'device-1', label: 'Test phone', platform: 'mobile');
      c.read(sessionControllerProvider);
      await pumpEventQueue();
    });

    int pulls() => h.gateway.calls.where((e) => e.startsWith('pull:')).length;

    test('the first round tries, the next automatic one is skipped, and Sync now still tries', () async {
      final notifier = c.read(syncStatusProvider.notifier);
      await notifier.syncNow();
      expect(c.read(syncStatusProvider).phase, SyncPhase.error);
      expect(c.read(syncStatusProvider).message, contains('safe on this phone'));
      final first = pulls();
      expect(first, greaterThan(0));

      await notifier.syncNow(); // automatic: inside the back-off
      expect(pulls(), first);

      await notifier.syncNow(force: true); // the button
      expect(pulls(), greaterThan(first));
    });

    test('a new sign-in or coming back to the app clears the back-off', () async {
      final notifier = c.read(syncStatusProvider.notifier);
      await notifier.syncNow();
      final first = pulls();
      notifier.resetBackoff();
      await notifier.syncNow();
      expect(pulls(), greaterThan(first));
    });

    test('a success after the server recovers clears the back-off and keeps pending data', () async {
      final notifier = c.read(syncStatusProvider.notifier);
      await notifier.syncNow();
      h.gateway.pullError = null;
      await notifier.syncNow(force: true);
      expect(c.read(syncStatusProvider).phase, SyncPhase.synced);
      final n = pulls();
      await notifier.syncNow(); // not skipped any more
      expect(pulls(), greaterThan(n));
    });
  });

  group('connection tests recognise the right service', () {
    http.Client answer(int code, String body) => MockClient((_) async => http.Response(body, code));

    test('the reporting service must say it is ShaktiKram', () async {
      const url = 'https://laptop.tail1.ts.net:8443';
      final ok = await testReportServer(url, client: answer(200, '{"status":"healthy","application":"ShaktiKram API"}'));
      expect(ok.ok, isTrue);
      final other = await testReportServer(url, client: answer(200, '<html>It works</html>'));
      expect(other.ok, isFalse);
      final denied = await testReportServer(url, client: answer(401, '{}'));
      expect(denied.ok, isFalse);
    });

    test('the reporting service says when it cannot check sign-ins', () async {
      const url = 'https://laptop.tail1.ts.net:8443';
      http.Client routed(String authBody) => MockClient((req) async {
        if (req.url.path.endsWith('/health/auth')) return http.Response(authBody, 200);
        return http.Response('{"status":"healthy","application":"ShaktiKram API"}', 200);
      });
      final bad = await testReportServer(url, client: routed('{"status":"key_rejected"}'));
      expect(bad.ok, isFalse);
      expect(bad.message, contains('SUPABASE_PUBLISHABLE_KEY'));
      expect((await testReportServer(url, client: routed('{"status":"ok"}'))).ok, isTrue);
    });

    test('the data service must be Supabase Auth', () async {
      const url = 'https://laptop.tail1.ts.net';
      expect((await testDataServer(url, client: answer(200, '{"name":"GoTrue","version":"x"}'))).ok, isTrue);
      expect((await testDataServer(url, client: answer(200, 'hello'))).ok, isFalse);
      expect((await testDataServer(url, client: answer(401, '{}'))).ok, isFalse);
    });
  });
}
