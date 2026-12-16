import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/notifications/background_settings.dart';

void main() {
  group('describeBackground', () {
    test('a restricted app is flagged and sent to the app settings wording', () {
      final d = describeBackground(const BackgroundInfo(backgroundRestricted: true, ignoringBatteryOptimizations: false));
      expect(d.needsAttention, isTrue);
      expect(d.text, contains('restricted'));
    });

    test('the Restricted standby group is flagged', () {
      expect(describeBackground(const BackgroundInfo(standbyBucket: 45)).needsAttention, isTrue);
    });

    test('unrestricted battery use is fine, whatever the group', () {
      final d = describeBackground(const BackgroundInfo(ignoringBatteryOptimizations: true, standbyBucket: 20));
      expect(d.needsAttention, isFalse);
      expect(d.text, startsWith('Unrestricted'));
    });

    test('the Rare group is flagged when battery use is standard', () {
      final d = describeBackground(const BackgroundInfo(ignoringBatteryOptimizations: false, standbyBucket: 40));
      expect(d.needsAttention, isTrue);
      expect(d.text, contains('Rare'));
    });

    test('standard battery use only suggests a look, and unknown never alarms', () {
      expect(describeBackground(const BackgroundInfo(ignoringBatteryOptimizations: false, standbyBucket: 20)).needsAttention, isFalse);
      expect(describeBackground(BackgroundInfo.unknown).needsAttention, isFalse);
    });

    test('group names', () {
      expect([for (final b in [10, 20, 30, 40, 45]) standbyBucketName(b)], ['Active', 'Working set', 'Frequent', 'Rare', 'Restricted']);
    });
  });
}
