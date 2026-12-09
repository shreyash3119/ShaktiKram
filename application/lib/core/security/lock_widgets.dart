import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_theme.dart';
import 'app_lock.dart';
import 'biometric_gateway.dart';

/// Dots for the digits typed so far, a 3 x 4 number pad and a delete key. Calls [onChanged] on every key; the caller
/// decides when the PIN is complete ([onDone] is called from the check key once at least [pinMinLength] digits are in).
class PinPad extends StatelessWidget {
  const PinPad({super.key, required this.value, required this.onChanged, required this.onDone, this.enabled = true});

  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback onDone;
  final bool enabled;

  void _key(String k) {
    if (!enabled) return;
    if (k == '<') {
      if (value.isNotEmpty) onChanged(value.substring(0, value.length - 1));
    } else if (k == 'ok') {
      if (value.length >= pinMinLength) onDone();
    } else if (value.length < pinMaxLength) {
      onChanged(value + k);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '<', '0', 'ok'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < pinMaxLength; i++)
              Container(
                key: Key('pin-dot-$i'),
                width: 14,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < value.length ? p.primary : Colors.transparent,
                  border: Border.all(color: i < value.length ? p.primary : p.divider, width: 2),
                ),
              ),
          ],
        ),
        const SizedBox(height: 22),
        SizedBox(
          width: 280,
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.5,
            children: [
              for (final k in keys)
                InkWell(
                  key: Key('pin-key-$k'),
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  onTap: () => _key(k),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: k == 'ok' ? p.primary : p.tile,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                    ),
                    child: k == '<'
                        ? Icon(Icons.backspace_outlined, color: p.text)
                        : k == 'ok'
                        ? Icon(Icons.check, color: p.onPrimary)
                        : Text(k, style: TextStyle(color: p.text, fontSize: 24, fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shows [child] normally; while the app is locked, a PIN / fingerprint screen covers it. Lives inside the
/// MaterialApp so it has the theme. The app underneath keeps running (sync and reminders are not affected).
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider.notifier);
    if (state == AppLifecycleState.paused) lock.onLeft();
    if (state == AppLifecycleState.resumed) lock.onReturned();
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(appLockProvider.select((s) => s.locked));
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (locked) const Positioned.fill(child: LockScreen()),
      ],
    );
  }
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _pin = '';
  String? _message;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    if (ref.read(appLockProvider).fingerprint) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fingerprint());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _fingerprint() async {
    final lock = ref.read(appLockProvider.notifier);
    lock.stayUnlockedFor(const Duration(seconds: 5));
    final ok = await ref.read(biometricGatewayProvider).authenticate('Unlock ShaktiKram');
    if (!mounted) return;
    if (ok) {
      lock.unlock();
    } else {
      setState(() => _message = 'Fingerprint not recognised. Use your PIN.');
    }
  }

  Future<void> _submit() async {
    final lock = ref.read(appLockProvider.notifier);
    if (lock.blockedSeconds > 0) {
      _startCountdown();
      return;
    }
    final ok = await lock.verifyPin(_pin);
    if (!mounted) return;
    if (ok) {
      lock.unlock();
      return;
    }
    setState(() {
      _pin = '';
      _message = lock.blockedSeconds > 0 ? 'Too many wrong tries.' : 'Wrong PIN. Try again.';
    });
    if (lock.blockedSeconds > 0) _startCountdown();
  }

  void _startCountdown() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      final left = ref.read(appLockProvider.notifier).blockedSeconds;
      setState(() => _message = left > 0 ? 'Too many wrong tries. Wait $left s.' : null);
      if (left <= 0) t.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final lock = ref.watch(appLockProvider);
    // Back must not reach the app that is covered.
    return PopScope(
      canPop: false,
      child: Material(
      color: p.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('ShaktiKram', style: TextStyle(color: p.text, fontSize: 28, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('Enter your PIN', style: TextStyle(color: p.muted, fontSize: 17)),
                const SizedBox(height: 26),
                PinPad(value: _pin, onChanged: (v) => setState(() => _pin = v), onDone: _submit),
                const SizedBox(height: 16),
                SizedBox(
                  height: 22,
                  child: Text(_message ?? '', key: const Key('lock-message'), style: TextStyle(color: p.red, fontSize: 15)),
                ),
                if (lock.fingerprint)
                  TextButton.icon(
                    key: const Key('lock-fingerprint'),
                    onPressed: _fingerprint,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Use fingerprint'),
                  ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}
