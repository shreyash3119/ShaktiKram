import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/parity_runner.dart';

const Set<String> _allowedEngineDartLibs = <String>{
  'dart:core',
  'dart:math',
  'dart:convert',
  'dart:typed_data',
};

const List<String> _legacyFirewallSubstrings = <String>[
  'features/progress/data/progress_math.dart',
  'features/lifestyle/data/lifestyle_readiness.dart',
  'core/insights/',
  'features/progress/data/progress_insights.dart',
];

const List<String> _forbiddenEngineTokens = <String>[
  'DateTime.now(',
  'Stopwatch(',
  'Random(',
];

final RegExp _directivePattern = RegExp(
  r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

String _stripComments(String source) => source
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'//[^\r\n]*'), '');

String _normalizePath(String path) => path.replaceAll('\\', '/').toLowerCase();

String _relativeTo(Directory root, File file) {
  final rootPath = _normalizePath(root.absolute.path);
  final filePath = _normalizePath(file.absolute.path);
  final prefix = rootPath.endsWith('/') ? rootPath : '$rootPath/';
  return filePath.startsWith(prefix)
      ? filePath.substring(prefix.length)
      : filePath;
}

String? _resolveIntelligenceRelativePath(
  Directory intelRoot,
  File file,
  String uri,
) {
  if (uri.startsWith('package:shaktikram/features/intelligence/')) {
    return uri.substring('package:shaktikram/features/intelligence/'.length);
  }
  if (uri.startsWith('dart:') || uri.startsWith('package:')) {
    return null;
  }
  final resolved = file.absolute.parent.uri.resolve(uri);
  final intelPath = _normalizePath(intelRoot.absolute.uri.toFilePath());
  final targetPath = _normalizePath(resolved.toFilePath());
  final prefix = intelPath.endsWith('/') ? intelPath : '$intelPath/';
  if (!targetPath.startsWith(prefix)) return null;
  return targetPath.substring(prefix.length);
}

List<File> _dartFilesIn(Directory dir) {
  if (!dir.existsSync()) return const <File>[];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList(growable: false)
    ..sort((a, b) => a.path.compareTo(b.path));
}

String? _engineModelName(String intelRelPath) {
  final match = RegExp(r'^engine/(m\d+_[a-z0-9_]+)/').firstMatch(intelRelPath);
  return match?.group(1);
}

List<String> _checkBoundaries(Directory intelRoot) {
  final violations = <String>[];
  final files = _dartFilesIn(intelRoot);

  for (final file in files) {
    final rel = _relativeTo(intelRoot, file);
    final stripped = _stripComments(file.readAsStringSync());
    final uris = _directivePattern
        .allMatches(stripped)
        .map((m) => m.group(1)!)
        .toList(growable: false);

    // Legacy firewall applies to every layer under features/intelligence/.
    for (final uri in uris) {
      for (final forbidden in _legacyFirewallSubstrings) {
        if (uri.contains(forbidden)) {
          violations.add('$rel: legacy firewall violation importing "$uri"');
        }
      }
    }

    if (rel.startsWith('engine/')) {
      for (final token in _forbiddenEngineTokens) {
        if (stripped.contains(token)) {
          violations.add('$rel: forbidden nondeterministic/clock call "$token"');
        }
      }

      final isCommon = rel.startsWith('engine/common/');
      final isConfig = rel.startsWith('engine/config/');
      final sourceModel = _engineModelName(rel);

      for (final uri in uris) {
        if (uri.startsWith('dart:')) {
          if (!_allowedEngineDartLibs.contains(uri)) {
            violations.add('$rel: forbidden dart library "$uri"');
          }
          continue;
        }
        if (uri.startsWith('package:')) {
          if (uri.startsWith('package:crypto/')) continue;
          if (!uri.startsWith('package:shaktikram/features/intelligence/engine/')) {
            violations.add('$rel: forbidden package import "$uri"');
            continue;
          }
        }

        final target = _resolveIntelligenceRelativePath(intelRoot, file, uri);
        if (target == null) {
          violations.add('$rel: import escapes intelligence engine: "$uri"');
          continue;
        }
        if (!target.startsWith('engine/')) {
          violations.add('$rel: engine must not import "$target"');
          continue;
        }
        if (isCommon && !target.startsWith('engine/common/')) {
          violations.add('$rel: engine/common must not import "$target"');
        }
        if (isConfig &&
            !target.startsWith('engine/config/') &&
            !target.startsWith('engine/common/')) {
          violations.add('$rel: engine/config must not import "$target"');
        }
        if (sourceModel != null) {
          final targetModel = _engineModelName(target);
          if (targetModel != null && targetModel != sourceModel) {
            violations.add(
              '$rel: cross-model import from $sourceModel to "$target"',
            );
          }
        }
      }
    } else if (rel.startsWith('adapters/')) {
      for (final uri in uris) {
        final target = _resolveIntelligenceRelativePath(intelRoot, file, uri);
        if (target != null &&
            (target.startsWith('insights/') ||
                target.startsWith('presentation/'))) {
          violations.add('$rel: adapters must not import "$target"');
        }
      }
    } else if (rel.startsWith('insights/')) {
      for (final uri in uris) {
        if (uri.startsWith('package:flutter/')) {
          violations.add('$rel: insights must not import Flutter ("$uri")');
        }
        final target = _resolveIntelligenceRelativePath(intelRoot, file, uri);
        if (target != null &&
            (target.startsWith('adapters/') || target.startsWith('data/'))) {
          violations.add('$rel: insights must not import "$target"');
        }
      }
    } else if (rel.startsWith('data/')) {
      for (final uri in uris) {
        final target = _resolveIntelligenceRelativePath(intelRoot, file, uri);
        if (target != null && target.startsWith('presentation/')) {
          violations.add('$rel: data must not import "$target"');
        }
      }
    } else if (rel.startsWith('presentation/')) {
      for (final uri in uris) {
        final target = _resolveIntelligenceRelativePath(intelRoot, file, uri);
        if (target != null && _engineModelName(target) != null) {
          violations.add(
            '$rel: presentation must not import model internals "$target"',
          );
        }
      }
    }
  }

  return violations;
}

void main() {
  test('pure Dart engine and intelligence layer boundaries hold', () {
    final intelRoot = resolveIntelligenceLibRoot();
    final engineDir = Directory.fromUri(intelRoot.uri.resolve('engine/'));
    expect(
      _dartFilesIn(engineDir),
      isNotEmpty,
      reason: 'expected IT-03a shared engine Dart files under engine/',
    );

    final violations = _checkBoundaries(intelRoot);
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
