import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/app_lock.dart';
import '../../../core/security/biometric_gateway.dart';
import '../../../core/security/lock_widgets.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import 'settings_common.dart';

/// Asks for a PIN on a number pad. Returns the digits, or null when cancelled.
Future<String?> askPin(BuildContext context, {required String title, String? hint}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PinDialog(title: title, hint: hint),
  );
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.title, this.hint});

  final String title;
  final String? hint;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  String _pin = '';

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.hint != null) ...[
              Text(widget.hint!, style: TextStyle(color: p.muted, fontSize: 15)),
              const SizedBox(height: 14),
            ],
            PinPad(value: _pin, onChanged: (v) => setState(() => _pin = v), onDone: () => Navigator.of(context).pop(_pin)),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

/// Security: the PIN, the fingerprint and when the app locks.
class SecurityPage extends ConsumerWidget {
  const SecurityPage({super.key});

  void _say(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Asks for the current PIN and checks it. True when it is right.
  Future<bool> _check(BuildContext context, WidgetRef ref, String title) async {
    final lock = ref.read(appLockProvider.notifier);
    if (lock.blockedSeconds > 0) {
      _say(context, 'Too many wrong tries. Wait ${lock.blockedSeconds} seconds.');
      return false;
    }
    final pin = await askPin(context, title: title);
    if (pin == null || !context.mounted) return false;
    final ok = await lock.verifyPin(pin);
    if (!ok && context.mounted) _say(context, 'That PIN is not right.');
    return ok;
  }

  Future<void> _choosePin(BuildContext context, WidgetRef ref) async {
    final first = await askPin(context, title: 'Choose a PIN', hint: '$pinMinLength to $pinMaxLength digits');
    if (first == null || !context.mounted) return;
    final again = await askPin(context, title: 'Repeat the PIN');
    if (again == null || !context.mounted) return;
    if (first != again) {
      _say(context, 'The two PINs were different. Nothing was changed.');
      return;
    }
    await ref.read(appLockProvider.notifier).setPin(first);
    if (context.mounted) _say(context, 'PIN saved. App lock is on.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final lock = ref.watch(appLockProvider);
    final controller = ref.read(appLockProvider.notifier);
    const afterValues = [0, 60, 300];
    final afterIndex = afterValues.contains(lock.lockAfterSeconds) ? afterValues.indexOf(lock.lockAfterSeconds) : 1;
    return SettingsPage(
      title: 'Security',
      subtitle: 'PIN and fingerprint',
      children: [
        SettingsCard(
          title: 'PIN',
          children: [
            Text(
              lock.pinSet
                  ? 'Your PIN protects the app lock and clearing data.'
                  : 'Set a PIN to lock the app and to protect clearing data.',
              style: TextStyle(color: p.muted, fontSize: 15, height: 1.35),
            ),
            const SizedBox(height: 12),
            if (!lock.pinSet)
              AppButton('Set a PIN', key: const Key('set-pin'), height: 56, onPressed: () => _choosePin(context, ref))
            else
              RowList([
                PlainRow(
                  'Change PIN',
                  key: const Key('change-pin'),
                  chevron: true,
                  onTap: () async {
                    if (await _check(context, ref, 'Enter your current PIN') && context.mounted) {
                      await _choosePin(context, ref);
                    }
                  },
                ),
                PlainRow(
                  'Remove PIN',
                  key: const Key('remove-pin'),
                  sub: 'Turns off the app lock. Clearing data stays unavailable until a PIN is set.',
                  chevron: true,
                  onTap: () async {
                    if (await _check(context, ref, 'Enter your PIN to remove it')) {
                      await controller.removePin();
                      if (context.mounted) _say(context, 'PIN removed.');
                    }
                  },
                ),
              ]),
          ],
        ),
        if (lock.pinSet)
          SettingsCard(
            title: 'App lock',
            children: [
              RowList([
                ToggleRow(
                  key: const Key('toggle-app-lock'),
                  title: 'Lock the app',
                  subtitle: 'Ask for the PIN or fingerprint when the app opens',
                  value: lock.enabled,
                  onChanged: (v) async {
                    if (v) {
                      await controller.setEnabled(true);
                    } else if (await _check(context, ref, 'Enter your PIN to turn the lock off')) {
                      await controller.setEnabled(false);
                    }
                  },
                ),
                FutureBuilder<bool>(
                  future: ref.read(biometricGatewayProvider).isAvailable(),
                  builder: (context, snap) {
                    final available = snap.data ?? false;
                    return ToggleRow(
                      key: const Key('toggle-fingerprint'),
                      title: 'Fingerprint',
                      subtitle: available ? 'Unlock with your fingerprint instead of typing the PIN' : 'No fingerprint is set up on this phone',
                      value: lock.fingerprint && available,
                      onChanged: (v) async {
                        if (!available) {
                          _say(context, 'Add a fingerprint in the phone\'s Settings first.');
                          return;
                        }
                        if (v) {
                          final ok = await ref.read(biometricGatewayProvider).authenticate('Turn on fingerprint unlock');
                          if (ok) {
                            await controller.setFingerprint(true);
                          } else if (context.mounted) {
                            _say(context, 'The fingerprint was not recognised.');
                          }
                        } else {
                          await controller.setFingerprint(false);
                        }
                      },
                    );
                  },
                ),
              ]),
              const SizedBox(height: 12),
              const FieldCaption('Lock again after leaving the app for'),
              PillTabs(
                labels: const ['Right away', '1 minute', '5 minutes'],
                index: afterIndex,
                container: true,
                onChanged: (i) => controller.setLockAfter(afterValues[i]),
              ),
            ],
          ),
      ],
    );
  }
}

/// A small label above a control.
class FieldCaption extends StatelessWidget {
  const FieldCaption(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: TextStyle(color: context.pal.muted, fontSize: 15)),
  );
}
