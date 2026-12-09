import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

/// The phone's fingerprint (or face) check. Kept as an interface so only one file imports the plugin and tests use a
/// fake. Implementations never throw: a problem is an answer of "no".
abstract class BiometricGateway {
  /// True when the phone has a fingerprint or face enrolled that the app can use.
  Future<bool> isAvailable();

  /// Shows the system prompt. With [allowDeviceCredential] the phone's own screen lock (PIN, pattern) is accepted too.
  Future<bool> authenticate(String reason, {bool allowDeviceCredential = false});
}

class NoBiometricGateway implements BiometricGateway {
  const NoBiometricGateway();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<bool> authenticate(String reason, {bool allowDeviceCredential = false}) async => false;
}

class LocalAuthBiometricGateway implements BiometricGateway {
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      final types = await _auth.getAvailableBiometrics();
      return types.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason, {bool allowDeviceCredential = false}) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: AuthenticationOptions(biometricOnly: !allowDeviceCredential, stickyAuth: true),
      );
    } catch (_) {
      return false;
    }
  }
}

final biometricGatewayProvider = Provider<BiometricGateway>((ref) => const NoBiometricGateway());
