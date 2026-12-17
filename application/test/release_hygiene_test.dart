import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the release set-up: no signing secrets in the project, signing read from the ignored key.properties, and a
/// 1.x version whose build number is high enough to replace earlier installs. Run from the `application` folder.
void main() {
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();

  test('release signing comes from key.properties, with no password written in the build file', () {
    expect(gradle, contains('key.properties'));
    expect(gradle, contains('signingConfigs.getByName("release")'));
    expect(RegExp(r'(storePassword|keyPassword)\s*=\s*"').hasMatch(gradle), isFalse);
  });

  test('git ignores signing material', () {
    final androidIgnore = File('android/.gitignore').readAsStringSync();
    final rootIgnore = File('../.gitignore').readAsStringSync();
    for (final pattern in ['key.properties', '*.jks']) {
      expect(androidIgnore, contains(pattern));
      expect(rootIgnore, contains(pattern));
    }
  });

  test('no keystore or key file sits in the project folders', () {
    final bad = <String>[];
    for (final root in ['android', 'lib', 'assets']) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync(recursive: true, followLinks: false).whereType<File>()) {
        final name = f.path.toLowerCase();
        if (name.endsWith('.jks') || name.endsWith('.keystore') || name.endsWith('.p12') || name.endsWith('.pfx') || name.endsWith('key.properties')) {
          bad.add(f.path);
        }
      }
    }
    // A local key.properties is allowed on the owner's machine (it is git-ignored); a keystore file is not.
    bad.removeWhere((p) => p.replaceAll('\\', '/').endsWith('android/key.properties'));
    expect(bad, isEmpty);
  });

  test('the application id is unchanged', () {
    expect(gradle, contains('applicationId = "com.shaktikram.shaktikram"'));
  });

  test('version is 1.x with a build number above the old 0.1.0+1', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$', multiLine: true).firstMatch(pubspec);
    expect(m, isNotNull);
    expect(int.parse(m!.group(1)!), greaterThanOrEqualTo(1));
    expect(int.parse(m.group(4)!), greaterThanOrEqualTo(100));
  });

  test('the Settings footer shows the pubspec version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final name = RegExp(r'^version:\s*(\d+\.\d+\.\d+)', multiLine: true).firstMatch(pubspec)!.group(1)!;
    final screen = File('lib/features/settings/presentation/settings_screen.dart').readAsStringSync();
    expect(screen, contains('v$name'));
  });
}
