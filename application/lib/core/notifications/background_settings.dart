import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What Android currently allows the app to do in the background. Every field is null when it could not be read
/// (older Android, or no bridge in tests).
class BackgroundInfo {
  const BackgroundInfo({this.ignoringBatteryOptimizations, this.backgroundRestricted, this.standbyBucket});

  /// The owner chose "Unrestricted" / "Don't optimise" for the app.
  final bool? ignoringBatteryOptimizations;

  /// The owner (or the phone) restricted the app's background activity.
  final bool? backgroundRestricted;

  /// Android's app standby bucket: 10 active, 20 working set, 30 frequent, 40 rare, 45 restricted.
  final int? standbyBucket;

  static const unknown = BackgroundInfo();
}

String standbyBucketName(int bucket) {
  if (bucket <= 10) return 'Active';
  if (bucket <= 20) return 'Working set';
  if (bucket <= 30) return 'Frequent';
  if (bucket <= 40) return 'Rare';
  return 'Restricted';
}

/// One plain sentence about battery and background limits, and whether it deserves the owner's attention. Pure.
/// Nothing is ever forced: the advice is only to look at the phone's own setting.
({String text, bool needsAttention}) describeBackground(BackgroundInfo info) {
  if (info.backgroundRestricted == true) {
    return (
      text:
          'Background activity is restricted for ShaktiKram, so reminders can stop when the app is closed. Tap to open its settings and choose Unrestricted battery use.',
      needsAttention: true,
    );
  }
  final bucket = info.standbyBucket;
  if (bucket != null && bucket >= 45) {
    return (
      text:
          'Android has put ShaktiKram in its "Restricted" group, so reminders can be delayed or skipped. Tap to open battery settings.',
      needsAttention: true,
    );
  }
  if (info.ignoringBatteryOptimizations == true) {
    return (text: 'Unrestricted. Android does not limit ShaktiKram in the background.', needsAttention: false);
  }
  if (bucket != null && bucket >= 40) {
    return (
      text:
          'Android sees ShaktiKram as rarely used (${standbyBucketName(bucket)} group) and may delay reminders. Opening the app now and then helps; so does Unrestricted battery use. Tap to open battery settings.',
      needsAttention: true,
    );
  }
  if (info.ignoringBatteryOptimizations == false) {
    return (
      text:
          'Standard battery use. Reminders normally arrive. If they stop after days without opening the app, tap to open battery settings and choose Unrestricted.',
      needsAttention: false,
    );
  }
  return (text: 'The phone did not say. If reminders stop, check ShaktiKram under Settings > Apps > Battery.', needsAttention: false);
}

/// Questions about the phone's background limits and shortcuts to its settings screens. Only [MethodChannelBackgroundSettings]
/// talks to Android; tests and unconfigured runs use [NoBackgroundSettings].
abstract class BackgroundSettings {
  Future<BackgroundInfo> info();

  /// The list of apps with battery optimisation. The app never asks Android to exempt it by itself.
  Future<bool> openBatterySettings();

  Future<bool> openAppSettings();

  Future<bool> openNotificationSettings();
}

class NoBackgroundSettings implements BackgroundSettings {
  @override
  Future<BackgroundInfo> info() async => BackgroundInfo.unknown;

  @override
  Future<bool> openBatterySettings() async => false;

  @override
  Future<bool> openAppSettings() async => false;

  @override
  Future<bool> openNotificationSettings() async => false;
}

class MethodChannelBackgroundSettings implements BackgroundSettings {
  static const _channel = MethodChannel('shaktikram/background');

  @override
  Future<BackgroundInfo> info() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('status');
      if (m == null) return BackgroundInfo.unknown;
      return BackgroundInfo(
        ignoringBatteryOptimizations: m['ignoringBatteryOptimizations'] as bool?,
        backgroundRestricted: m['backgroundRestricted'] as bool?,
        standbyBucket: m['standbyBucket'] as int?,
      );
    } catch (e) {
      debugPrint('Background status not read: $e');
      return BackgroundInfo.unknown;
    }
  }

  Future<bool> _open(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } catch (e) {
      debugPrint('Could not open $method: $e');
      return false;
    }
  }

  @override
  Future<bool> openBatterySettings() => _open('openBatterySettings');

  @override
  Future<bool> openAppSettings() => _open('openAppSettings');

  @override
  Future<bool> openNotificationSettings() => _open('openNotificationSettings');
}

final backgroundSettingsProvider = Provider<BackgroundSettings>((ref) => NoBackgroundSettings());
