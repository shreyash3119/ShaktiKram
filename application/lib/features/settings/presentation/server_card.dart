import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_service.dart';
import '../../../core/backend/backend_error.dart';
import '../../../core/backend/backend_gateway.dart';
import '../../../core/config/server_settings.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/theme/app_theme.dart';
import 'settings_common.dart';

/// The two server addresses (data and reports), editable without rebuilding. Test checks each address; Save keeps
/// them on the phone only. Data kept on the phone is never touched by changing the address.
class ServerCard extends ConsumerStatefulWidget {
  const ServerCard({super.key});

  @override
  ConsumerState<ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends ConsumerState<ServerCard> {
  late final TextEditingController _data;
  late final TextEditingController _report;
  String? _dataResult;
  bool _dataOk = false;
  String? _reportResult;
  bool _reportOk = false;
  String? _saveResult;
  String? _signInResult;
  bool _signInOk = false;
  bool _busy = false;

  /// The address fields are hidden until asked for, and masked until the eye is tapped.
  bool _open = false;
  bool _showData = false;
  bool _showReport = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(serverSettingsProvider);
    _data = TextEditingController(text: s.supabaseUrl);
    _report = TextEditingController(text: s.reportUrl);
  }

  @override
  void dispose() {
    _data.dispose();
    _report.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _dataResult = 'Checking…';
      _reportResult = 'Checking…';
    });
    final d = await testDataServer(_data.text);
    final r = await testReportServer(_report.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _dataOk = d.ok;
      _dataResult = d.ok ? 'Reachable' : d.message;
      _reportOk = r.ok;
      _reportResult = r.ok ? 'Reachable' : r.message;
    });
  }

  /// Asks the running data service whether it accepts the saved sign-in, and says why not when it does not.
  /// Sends no token anywhere except to the data service itself, and changes nothing.
  Future<void> _checkSignIn() async {
    setState(() {
      _busy = true;
      _signInResult = 'Checking…';
    });
    String text;
    var ok = false;
    final auth = ref.read(authServiceProvider);
    if (!auth.hasSession) {
      text = 'No saved sign-in on this phone.';
    } else {
      final token = await auth.accessToken(forceRefresh: true);
      if (token == null) {
        text =
            'The saved sign-in could not be renewed (expired, or the server refused it, or it is offline).';
      } else {
        try {
          await ref.read(backendGatewayProvider).listDevices();
          ok = true;
          text = 'The server accepted the sign-in.';
        } on BackendError catch (e) {
          text =
              e.isUnreachable
                  ? 'Cannot reach the data server.'
                  : (e.isAuthRejected ? e.authCause : e.userMessage);
        }
      }
    }
    if (!mounted) return;
    if (ok) ref.read(syncStatusProvider.notifier).resetBackoff();
    setState(() {
      _busy = false;
      _signInOk = ok;
      _signInResult = ok ? 'Valid session' : text;
    });
  }

  Future<void> _save() async {
    final problem = await ref
        .read(serverSettingsProvider.notifier)
        .save(supabaseUrl: _data.text, reportUrl: _report.text);
    if (!mounted) return;
    setState(
      () =>
          _saveResult =
              problem ?? 'Saved. Restart the app to use the new data address.',
    );
  }

  Future<void> _builtIn() async {
    await ref.read(serverSettingsProvider.notifier).useBuiltIn();
    final s = ref.read(serverSettingsProvider);
    if (!mounted) return;
    setState(() {
      _data.text = s.supabaseUrl;
      _report.text = s.reportUrl;
      _saveResult = 'Using the built-in addresses. Restart the app to apply.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final current = ref.watch(serverSettingsProvider);
    final started = ref.watch(startedSupabaseUrlProvider);
    final needsRestart = current.supabaseUrl != started;
    Widget line(String label, String? text, bool ok, Key key) =>
        text == null
            ? const SizedBox.shrink()
            : Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '• $label: $text',
                key: key,
                style: TextStyle(color: ok ? p.link : p.muted, fontSize: 14),
              ),
            );
    Widget field(Key key, TextEditingController c, String label, bool shown, VoidCallback toggle, Key eye) =>
        TextField(
          key: key,
          controller: c,
          obscureText: !shown,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: IconButton(
              key: eye,
              tooltip: shown ? 'Hide address' : 'Show address',
              icon: Icon(shown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: toggle,
            ),
          ),
        );
    final anyResult = _dataResult != null || _reportResult != null || _signInResult != null;
    return SettingsCard(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Server address',
                style: TextStyle(color: p.text, fontSize: 21, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton.icon(
              key: const Key('server-configure'),
              onPressed: () => setState(() => _open = !_open),
              icon: Text('Configure URLs', style: TextStyle(color: p.link)),
              label: Icon(_open ? Icons.expand_less : Icons.expand_more, color: p.link, size: 20),
            ),
          ],
        ),
        Text('Custom Tailscale endpoints (optional)', style: TextStyle(color: p.muted, fontSize: 14)),
        const SizedBox(height: 12),
        if (_open) ...[
          field(const Key('server-data'), _data, 'Data server (Supabase)', _showData,
              () => setState(() => _showData = !_showData), const Key('server-data-eye')),
          const SizedBox(height: 12),
          field(const Key('server-report'), _report, 'Reports server', _showReport,
              () => setState(() => _showReport = !_showReport), const Key('server-report-eye')),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('server-save'),
              onPressed: _busy ? null : _save,
              child: const Text('Save'),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('server-builtin'),
              onPressed: _busy ? null : _builtIn,
              child: const Text('Use built-in'),
            ),
          ),
          if (_saveResult != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                _saveResult!,
                key: const Key('server-save-result'),
                style: TextStyle(color: p.muted, fontSize: 14),
              ),
            ),
          if (needsRestart && _saveResult == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Restart the app to use the saved data address.',
                key: const Key('server-restart'),
                style: TextStyle(color: p.muted, fontSize: 14),
              ),
            ),
          Divider(height: 20, color: p.divider),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('server-test'),
                onPressed: _busy ? null : _test,
                child: const Text('Test connection'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                key: const Key('server-check-signin'),
                onPressed: _busy ? null : _checkSignIn,
                child: const Text('Check sign-in'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Every check result in one place, as short lines.
        Container(
          key: const Key('server-status'),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.tile,
            borderRadius: BorderRadius.circular(AppTheme.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!anyResult)
                Text('No connection check run yet.', key: const Key('server-status-empty'), style: TextStyle(color: p.muted, fontSize: 14)),
              line('Data server', _dataResult, _dataOk, const Key('server-data-result')),
              line('Reports server', _reportResult, _reportOk, const Key('server-report-result')),
              line('Sign-in', _signInResult, _signInOk, const Key('server-signin-result')),
            ],
          ),
        ),
      ],
    );
  }
}
