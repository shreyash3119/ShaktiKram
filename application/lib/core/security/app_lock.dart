import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../notifications/reminder_settings.dart' show ReminderStore, reminderStoreProvider;
import 'biometric_gateway.dart';

/// Hashes a PIN with a random salt, many rounds, so the PIN itself is never stored.
String hashPin(String pin, String salt) {
  List<int> bytes = utf8.encode('$salt:$pin');
  for (var i = 0; i < 4000; i++) {
    bytes = sha256.convert(bytes).bytes;
  }
  return base64Encode(bytes);
}

String _newSalt() {
  final r = Random.secure();
  return base64Encode(List<int>.generate(16, (_) => r.nextInt(256)));
}

const pinMinLength = 4;
const pinMaxLength = 6;
const maxPinTries = 5;
const pinLockout = Duration(seconds: 30);

/// What the lock knows. [locked] is the only value that changes while the app runs.
class AppLockState {
  const AppLockState({
    this.pinSet = false,
    this.enabled = false,
    this.fingerprint = false,
    this.lockAfterSeconds = 60,
    this.locked = false,
    this.failedTries = 0,
    this.blockedUntil,
  });

  /// A PIN has been chosen.
  final bool pinSet;

  /// The app asks for the PIN or fingerprint when it opens and when it comes back after [lockAfterSeconds].
  final bool enabled;

  /// The fingerprint may be used instead of typing the PIN.
  final bool fingerprint;
  final int lockAfterSeconds;
  final bool locked;
  final int failedTries;
  final DateTime? blockedUntil;

  AppLockState copyWith({
    bool? pinSet,
    bool? enabled,
    bool? fingerprint,
    int? lockAfterSeconds,
    bool? locked,
    int? failedTries,
    DateTime? blockedUntil,
    bool clearBlocked = false,
  }) => AppLockState(
    pinSet: pinSet ?? this.pinSet,
    enabled: enabled ?? this.enabled,
    fingerprint: fingerprint ?? this.fingerprint,
    lockAfterSeconds: lockAfterSeconds ?? this.lockAfterSeconds,
    locked: locked ?? this.locked,
    failedTries: failedTries ?? this.failedTries,
    blockedUntil: clearBlocked ? null : (blockedUntil ?? this.blockedUntil),
  );
}

class AppLockController extends Notifier<AppLockState> {
  static const kHash = 'lock_pin_hash';
  static const kSalt = 'lock_pin_salt';
  static const kEnabled = 'lock_enabled';
  static const kFingerprint = 'lock_fingerprint';
  static const kAfter = 'lock_after_s';

  DateTime? _leftAt;
  DateTime? _quietUntil;

  ReminderStore get _store => ref.read(reminderStoreProvider);

  bool get hasPin => state.pinSet;

  /// Whether a PIN has been chosen.
  bool get pinSet => state.pinSet;

  @override
  AppLockState build() {
    final s = ref.read(reminderStoreProvider);
    final pinSet = s.getString(kHash) != null;
    final enabled = pinSet && (s.getBool(kEnabled) ?? false);
    return AppLockState(
      pinSet: pinSet,
      enabled: enabled,
      fingerprint: s.getBool(kFingerprint) ?? false,
      lockAfterSeconds: s.getInt(kAfter) ?? 60,
      locked: enabled, // a cold start always asks
    );
  }

  /// True when the PIN is right. Five wrong tries in a row block further tries for 30 seconds.
  Future<bool> verifyPin(String pin) async {
    final until = state.blockedUntil;
    if (until != null && DateTime.now().isBefore(until)) return false;
    final salt = _store.getString(kSalt);
    final hash = _store.getString(kHash);
    if (salt == null || hash == null) return false;
    if (hashPin(pin, salt) == hash) {
      state = state.copyWith(failedTries: 0, clearBlocked: true);
      return true;
    }
    final tries = state.failedTries + 1;
    state = tries >= maxPinTries
        ? state.copyWith(failedTries: 0, blockedUntil: DateTime.now().add(pinLockout))
        : state.copyWith(failedTries: tries);
    return false;
  }

  /// Seconds left of a block after too many wrong tries, or 0.
  int get blockedSeconds {
    final until = state.blockedUntil;
    if (until == null) return 0;
    final left = until.difference(DateTime.now()).inSeconds + 1;
    return left > 0 ? left : 0;
  }

  /// Saves a new PIN and turns the lock on. The caller has checked the old PIN when there was one.
  Future<void> setPin(String pin) async {
    if (pin.length < pinMinLength || pin.length > pinMaxLength || int.tryParse(pin) == null) {
      throw ArgumentError('A PIN is $pinMinLength to $pinMaxLength digits.');
    }
    final salt = _newSalt();
    await _store.setString(kSalt, salt);
    await _store.setString(kHash, hashPin(pin, salt));
    await _store.setBool(kEnabled, true);
    state = state.copyWith(pinSet: true, enabled: true, failedTries: 0, clearBlocked: true);
  }

  /// Turns the lock off and forgets the PIN. The caller has checked the PIN.
  Future<void> removePin() async {
    await _store.remove(kHash);
    await _store.remove(kSalt);
    await _store.setBool(kEnabled, false);
    await _store.setBool(kFingerprint, false);
    state = state.copyWith(pinSet: false, enabled: false, fingerprint: false, locked: false);
  }

  /// Turns the lock screen on or off. The PIN is kept, so clearing data still needs it.
  Future<void> setEnabled(bool v) async {
    if (v && !state.pinSet) throw StateError('Set a PIN first.');
    await _store.setBool(kEnabled, v);
    state = state.copyWith(enabled: v, locked: false);
  }

  Future<void> setFingerprint(bool v) async {
    await _store.setBool(kFingerprint, v);
    state = state.copyWith(fingerprint: v);
  }

  Future<void> setLockAfter(int seconds) async {
    await _store.setInt(kAfter, seconds);
    state = state.copyWith(lockAfterSeconds: seconds);
  }

  void unlock() => state = state.copyWith(locked: false, failedTries: 0, clearBlocked: true);

  void lockNow() {
    if (state.enabled) state = state.copyWith(locked: true);
  }

  /// A system screen that is part of using the app (a permission page, the file picker) is about to open, so coming
  /// back from it must not lock the app.
  void stayUnlockedFor(Duration d) => _quietUntil = DateTime.now().add(d);

  void onLeft() => _leftAt = DateTime.now();

  void onReturned() {
    final left = _leftAt;
    _leftAt = null;
    if (!state.enabled || state.locked || left == null) return;
    final quiet = _quietUntil;
    if (quiet != null && DateTime.now().isBefore(quiet)) return;
    if (DateTime.now().difference(left).inSeconds >= state.lockAfterSeconds) lockNow();
  }
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(AppLockController.new);

/// The two-step check for clearing data: the fingerprint first, then the PIN. Returns null when both passed, otherwise
/// a plain sentence about what is missing or wrong.
Future<String?> verifyOwner({
  required AppLockController lock,
  required BiometricGateway biometric,
  required String? pin,
}) async {
  if (!lock.hasPin) return 'Set a PIN under Settings > Security first.';
  final fingerprint = await biometric.authenticate(
    'Confirm it is you to clear data',
    // No fingerprint enrolled: the phone's own screen lock stands in for it, so there are still two checks.
    allowDeviceCredential: !await biometric.isAvailable(),
  );
  if (!fingerprint) return 'The fingerprint check did not pass.';
  if (pin == null || pin.isEmpty) return 'Enter your PIN.';
  if (lock.blockedSeconds > 0) return 'Too many wrong tries. Wait ${lock.blockedSeconds} seconds.';
  if (!await lock.verifyPin(pin)) return 'That PIN is not right.';
  return null;
}
