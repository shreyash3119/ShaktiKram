import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../notifications/reminder_settings.dart' show ReminderStore, reminderStoreProvider;
import 'app_config.dart';

/// Where the backend is. The build supplies a first address; the owner can change both from Settings (for example to
/// the laptop's Tailscale address) without rebuilding the app. Saved on the phone only.
class ServerAddress {
  const ServerAddress({required this.supabaseUrl, required this.reportUrl});

  final String supabaseUrl;
  final String reportUrl;
}

const _kSupabase = 'srv_supabase_url';
const _kReport = 'srv_report_url';

String _trim(String s) {
  var t = s.trim();
  while (t.endsWith('/')) {
    t = t.substring(0, t.length - 1);
  }
  return t;
}

/// The address the sync client should use at start-up: the saved one, otherwise the one built in.
String savedSupabaseUrl(ReminderStore store) {
  final v = store.getString(_kSupabase);
  return v == null || v.trim().isEmpty ? AppConfig.supabaseUrl : _trim(v);
}

class ServerSettingsController extends Notifier<ServerAddress> {
  @override
  ServerAddress build() {
    final s = ref.read(reminderStoreProvider);
    final report = s.getString(_kReport);
    return ServerAddress(
      supabaseUrl: savedSupabaseUrl(s),
      reportUrl: report == null || report.trim().isEmpty ? AppConfig.reportApiUrl : _trim(report),
    );
  }

  /// Saves the addresses. Returns a plain sentence when one is not a usable address (nothing is saved then).
  Future<String?> save({required String supabaseUrl, required String reportUrl}) async {
    final a = _trim(supabaseUrl);
    final b = _trim(reportUrl);
    final uri = Uri.tryParse(a);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return 'The data address must look like https://laptop.your-tailnet.ts.net';
    }
    if (b.isNotEmpty) {
      final check = AppConfig.checkReportUrl(b);
      if (check.problem != null) return check.problem;
    }
    final s = ref.read(reminderStoreProvider);
    await s.setString(_kSupabase, a);
    await s.setString(_kReport, b);
    state = ServerAddress(supabaseUrl: a, reportUrl: b);
    return null;
  }

  /// Goes back to the address built into the app.
  Future<void> useBuiltIn() async {
    final s = ref.read(reminderStoreProvider);
    await s.remove(_kSupabase);
    await s.remove(_kReport);
    state = const ServerAddress(supabaseUrl: AppConfig.supabaseUrl, reportUrl: AppConfig.reportApiUrl);
  }
}

final serverSettingsProvider = NotifierProvider<ServerSettingsController, ServerAddress>(ServerSettingsController.new);

/// The data address this run of the app started with. A different saved address takes effect the next time the app
/// opens, because the sync client is created at start-up.
final startedSupabaseUrlProvider = Provider<String>((ref) => AppConfig.supabaseUrl);

/// How a connection test ended.
class ConnectionResult {
  const ConnectionResult(this.ok, this.message);

  final bool ok;
  final String message;
}

/// Asks [uri] and, when it answers 200, hands the body to [recognise], which says whether it is the right service.
Future<ConnectionResult> _probe(
  Uri uri, {
  Map<String, String> headers = const {},
  required bool Function(String body) recognise,
  required String wrongService,
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final r = await c.get(uri, headers: headers).timeout(const Duration(seconds: 8));
    if (r.statusCode == 200) {
      return recognise(r.body) ? const ConnectionResult(true, 'Reachable') : ConnectionResult(false, wrongService);
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      return ConnectionResult(false, 'The server answered but did not accept the request (${r.statusCode}).');
    }
    return ConnectionResult(false, 'The server answered with an error (${r.statusCode}).');
  } on TimeoutException {
    return const ConnectionResult(false, 'No answer. Is the laptop on, and Tailscale connected on both?');
  } catch (_) {
    return const ConnectionResult(false, 'Could not connect. Check the address, Tailscale, and that the services are running.');
  } finally {
    if (client == null) c.close();
  }
}

/// Checks that the data service (Supabase Auth behind the gateway) answers at [url]. Sends only the public key.
/// This proves the address and the service are right; it does not prove the owner is signed in (see Check sign-in).
Future<ConnectionResult> testDataServer(String url, {http.Client? client}) {
  final base = Uri.tryParse(_trim(url));
  if (base == null || !base.hasScheme || base.host.isEmpty) {
    return Future.value(const ConnectionResult(false, 'That is not a valid address.'));
  }
  return _probe(
    base.replace(path: '${base.path}/auth/v1/health'),
    headers: {'apikey': AppConfig.supabasePublishableKey},
    recognise: (body) => body.contains('GoTrue'),
    wrongService: 'Something answered, but it is not the Supabase data service.',
    client: client,
  );
}

/// Checks that the ShaktiKram reporting service (not just any web server) answers at [url].
Future<ConnectionResult> testReportServer(String url, {http.Client? client}) async {
  final check = AppConfig.checkReportUrl(url);
  final base = check.baseUrl;
  if (base == null) return ConnectionResult(false, check.problem ?? 'Not a valid address.');
  final alive = await _probe(
    base.replace(path: '${base.path}/api/v1/health'),
    recognise: (body) {
      try {
        final j = jsonDecode(body);
        return j is Map && j['status'] == 'healthy' && j['application'] == 'ShaktiKram API';
      } catch (_) {
        return false;
      }
    },
    wrongService: 'Something answered, but it is not the ShaktiKram reporting service.',
    client: client,
  );
  if (!alive.ok) return alive;
  // The service is up. Can it also check sign-ins? (Health says yes even when its Supabase address or key is wrong.)
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(base.replace(path: '${base.path}/api/v1/health/auth'))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return alive;
    final j = jsonDecode(r.body);
    final status = j is Map ? j['status'] : null;
    return switch (status) {
      'key_rejected' => const ConnectionResult(
        false,
        'The reporting service is running, but Supabase rejects its key. Fix SUPABASE_PUBLISHABLE_KEY on the laptop and restart it.',
      ),
      'unreachable' => const ConnectionResult(
        false,
        'The reporting service is running, but cannot reach Supabase. Check SUPABASE_URL on the laptop.',
      ),
      'wrong_service' => const ConnectionResult(
        false,
        'The reporting service is running, but its SUPABASE_URL does not point at Supabase Auth.',
      ),
      'not_configured' => const ConnectionResult(
        false,
        'The reporting service is running, but SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY is not set on the laptop.',
      ),
      _ => alive,
    };
  } catch (_) {
    return alive;
  } finally {
    if (client == null) c.close();
  }
}
