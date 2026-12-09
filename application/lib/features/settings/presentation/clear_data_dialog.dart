import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/local_store.dart';
import '../../../core/security/app_lock.dart';
import '../../../core/security/biometric_gateway.dart';
import '../../../core/security/lock_widgets.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/controls.dart';

/// Clears this phone's copy of the data, after two checks (fingerprint, then PIN) and typing DELETE. It only ever
/// removes data the laptop already has: it first syncs, and does nothing unless everything on the phone is safely on
/// the server. The data on the laptop is never touched; it downloads again at the next sync.
Future<void> showClearDataDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const ClearDataDialog());

class ClearDataDialog extends ConsumerStatefulWidget {
  const ClearDataDialog({super.key});

  @override
  ConsumerState<ClearDataDialog> createState() => _ClearDataDialogState();
}

class _ClearDataDialogState extends ConsumerState<ClearDataDialog> {
  String _typed = '';
  String _pin = '';
  String? _message;
  bool _busy = false;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final denied = await verifyOwner(
        lock: ref.read(appLockProvider.notifier),
        biometric: ref.read(biometricGatewayProvider),
        pin: _pin,
      );
      if (denied != null) {
        _fail(denied);
        return;
      }
      // Everything on the phone must be on the laptop first.
      final sync = ref.read(syncStatusProvider.notifier);
      await sync.syncNow(force: true);
      final status = ref.read(syncStatusProvider);
      if (status.phase != SyncPhase.synced || status.pendingCount > 0 || status.issueCount > 0) {
        _fail('The phone could not confirm that everything is on the laptop (turn it on and sync first). Nothing was deleted.');
        return;
      }
      await ref.read(localStoreProvider).clearSyncedData();
      await sync.refresh();
      messenger.showSnackBar(const SnackBar(content: Text('This phone\'s copy was cleared. It will download again from the laptop.')));
      nav.pop();
      await sync.syncNow(force: true);
    } on StateError catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail('Something went wrong. Nothing was deleted.');
    }
  }

  void _fail(String text) {
    if (mounted) {
      setState(() {
        _busy = false;
        _message = text;
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final sync = ref.watch(syncStatusProvider);
    final waiting = sync.pendingCount + sync.issueCount;
    final lock = ref.watch(appLockProvider);
    final ready = _typed == 'DELETE' && _pin.length >= pinMinLength && !_busy && waiting == 0 && lock.pinSet;
    return AlertDialog(
      title: const Text('Clear data on this phone?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This empties the copy on this phone. Your data on the laptop is not touched and comes back at the next sync. '
              'It only works when everything on the phone is already on the laptop.',
              style: TextStyle(color: p.muted, fontSize: 15, height: 1.35),
            ),
            if (!lock.pinSet) ...[
              const SizedBox(height: 10),
              Text('Set a PIN under Settings > Security first.', key: const Key('clear-needs-pin'), style: TextStyle(color: p.red, fontSize: 15)),
            ],
            if (waiting > 0) ...[
              const SizedBox(height: 10),
              Text(
                '$waiting change${waiting == 1 ? ' is' : 's are'} not on the laptop yet. Sync first.',
                key: const Key('clear-blocked'),
                style: TextStyle(color: p.red, fontSize: 15),
              ),
            ],
            const SizedBox(height: 14),
            FieldBox(fieldKey: const Key('clear-type'), hint: 'Type DELETE', onChanged: (v) => setState(() => _typed = v.trim())),
            const SizedBox(height: 14),
            Center(child: PinPad(value: _pin, enabled: !_busy, onChanged: (v) => setState(() => _pin = v), onDone: () {})),
            if (_message != null) ...[
              const SizedBox(height: 10),
              Text(_message!, key: const Key('clear-message'), style: TextStyle(color: p.red, fontSize: 15)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('clear-confirm'),
          onPressed: ready ? _run : null,
          child: Text(_busy ? 'Checking…' : 'Verify and clear'),
        ),
      ],
    );
  }
}
