import 'dart:convert';
import 'dart:io';

import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';
import 'package:shaktikram/features/intelligence/engine/config/tolerance_spec.dart';

import 'parity.dart';

/// Standard exact-comparison fields mandated by IT-01 §7 and R2 T02/T05.
///
/// String, boolean, and null values already compare strictly in [compareParity];
/// listing these keys also guarantees strict runtimeType equality for numeric
/// representations (for example `int` vs `double` on counts, ages, versions,
/// offsets, or checksum/identifier fields).
abstract final class ParityExactFields {
  static const Set<String> all = <String>{
    // R2 envelope axes & flags
    'model_id',
    'output_id',
    'method_id',
    'method_version',
    'config_id',
    'config_version',
    'output_class',
    'scientific_eligibility',
    'availability_status',
    'evidence_tier',
    'recommendation_eligible',
    'implemented',
    'eligible',
    'licence_ok',
    'active',
    'reason_codes',
    'restriction_codes',
    'disclosure_ids',
    // Rule & model-specific exact fields
    'primary_rule_id',
    'rule_id',
    'f01_low_conf',
    'low_conf',
    'formula_id',
    'exercise_type',
    'type_source',
    'sex_code',
    'sex_binary',
    // Dates, timestamps, offsets & integer fields
    'date',
    'local_date',
    'session_date',
    'start_date',
    'end_date',
    'observation_date',
    'first_observation_date',
    'last_observation_date',
    'observation_timestamp',
    'calculated_at_utc',
    'occurred_at_utc',
    'tz_offset_minutes',
    'age_years',
    'pending_changes',
    'window_days',
    'n_rows',
    'n_sessions',
    'n_sets',
    // Checksums & hashes
    'inputs_hash',
    'artifact_sha256',
    'sha256',
  };
}

/// Converts a shared-engine [ToleranceSpec] into a parity harness [Tolerance].
Tolerance toParityTolerance(ToleranceSpec spec) {
  switch (spec.kind) {
    case ToleranceKind.exact:
      return Tolerance.parse(const <String, dynamic>{'kind': 'exact'});
    case ToleranceKind.abs:
      return Tolerance.parse(<String, dynamic>{
        'kind': 'abs',
        'abs_tol': spec.absTol,
      });
    case ToleranceKind.maxAbsRel:
      return Tolerance.parse(<String, dynamic>{
        'kind': 'max_abs_rel',
        'abs_tol': spec.absTol,
        'rel_tol': spec.relTol,
      });
  }
}

/// Resolves the `shared/ml_parity` directory from `SKX_PARITY_ROOT` or repo-relative paths.
Directory resolveParityRoot() {
  final override = Platform.environment['SKX_PARITY_ROOT'];
  if (override != null && override.isNotEmpty) return Directory(override);
  final direct = Directory('shared/ml_parity');
  return direct.existsSync() ? direct : Directory('../shared/ml_parity');
}

/// Resolves the `application/assets/intelligence` directory from
/// `SKX_INTELLIGENCE_ASSETS_ROOT` or repo-relative paths.
Directory resolveAssetsRoot() {
  final override = Platform.environment['SKX_INTELLIGENCE_ASSETS_ROOT'];
  if (override != null && override.isNotEmpty) return Directory(override);
  final direct = Directory('assets/intelligence');
  return direct.existsSync()
      ? direct
      : Directory('application/assets/intelligence');
}

/// Resolves the `docs/intelligence/it02` directory from `SKX_IT02_ROOT` or repo-relative paths.
Directory resolveIt02Root() {
  final override = Platform.environment['SKX_IT02_ROOT'];
  if (override != null && override.isNotEmpty) return Directory(override);
  final direct = Directory('docs/intelligence/it02');
  return direct.existsSync() ? direct : Directory('../docs/intelligence/it02');
}

/// Resolves the `application/lib/features/intelligence` directory.
Directory resolveIntelligenceLibRoot() {
  final override = Platform.environment['SKX_INTELLIGENCE_LIB_ROOT'];
  if (override != null && override.isNotEmpty) return Directory(override);
  final direct = Directory('lib/features/intelligence');
  return direct.existsSync()
      ? direct
      : Directory('application/lib/features/intelligence');
}

/// A parsed parity fixture tied to its model ID and file name.
class ParityFixtureRef {
  const ParityFixtureRef({
    required this.modelId,
    required this.fileName,
    required this.file,
    required this.fixture,
  });

  final String modelId;
  final String fileName;
  final File file;
  final ParityFixture fixture;

  String get functionName => fixture.function;
  String get key => '$modelId/$fileName';
  int get caseCount => fixture.cases.length;
}

/// Loads and verifies every fixture listed in each model's `manifest.json`.
///
/// Verifies both the `manifest.json.sha256` sidecar and each fixture file's
/// raw-byte SHA-256 against the manifest before parsing.
List<ParityFixtureRef> discoverFixtures(
  Directory parityRoot, {
  List<String> modelIds = const <String>['m1', 'm2', 'm3', 'm4'],
}) {
  final refs = <ParityFixtureRef>[];
  for (final modelId in modelIds) {
    final modelDir = Directory.fromUri(parityRoot.uri.resolve('$modelId/'));
    if (!modelDir.existsSync()) {
      throw FileSystemException(
        'Missing parity model directory for $modelId',
        modelDir.path,
      );
    }
    final manifestFile = File.fromUri(modelDir.uri.resolve('manifest.json'));
    final sidecarFile = File.fromUri(
      modelDir.uri.resolve('manifest.json.sha256'),
    );
    final manifestBytes = manifestFile.readAsBytesSync();
    if (!verifySidecar(
      sidecarFile.readAsStringSync(),
      'manifest.json',
      manifestBytes,
    )) {
      throw FormatException('$modelId/manifest.json failed sidecar SHA-256');
    }
    final manifest = jsonDecode(utf8.decode(manifestBytes)) as JsonMap;
    final files = manifest['files'];
    if (files is! Map) {
      throw FormatException('$modelId/manifest.json missing files map');
    }

    var countedCases = 0;
    final sortedNames = files.keys.cast<String>().toList()..sort();
    for (final fileName in sortedNames) {
      final fixtureFile = File.fromUri(modelDir.uri.resolve(fileName));
      final fixtureBytes = fixtureFile.readAsBytesSync();
      if (!verifyManifestEntry(manifest, fileName, fixtureBytes)) {
        throw FormatException(
          '$modelId/$fileName failed manifest SHA-256 verification',
        );
      }
      final fixture = loadFixture(fixtureFile);
      countedCases += fixture.cases.length;
      refs.add(
        ParityFixtureRef(
          modelId: modelId,
          fileName: fileName,
          file: fixtureFile,
          fixture: fixture,
        ),
      );
    }

    final expectedTotal = manifest['total_cases'];
    if (expectedTotal is int && expectedTotal != countedCases) {
      throw FormatException(
        '$modelId/manifest.json total_cases ($expectedTotal) != counted ($countedCases)',
      );
    }
  }
  return refs;
}

/// Pure handler signature registered by future model tasks (IT-04/05/07/08).
///
/// Must return a JSON-safe value (typically a `Map<String, Object?>`) representing
/// the model output to compare against the fixture case's `expect` object.
typedef ParityCaseHandler = Object? Function(
  JsonMap input,
  JsonMap manifest,
  ParityFixture fixture,
);

/// Registration table mapping fixture functions (or individual cases) to real
/// model-specific parity handlers. Unregistered cases are explicitly reported
/// as [ParityCaseStatus.pendingImplementation], never skipped or mocked.
class ParityHandlerRegistry {
  final Map<String, ParityCaseHandler> _functionHandlers =
      <String, ParityCaseHandler>{};
  final Map<String, ParityCaseHandler> _caseHandlers =
      <String, ParityCaseHandler>{};

  static String functionKey(String modelId, String functionName) =>
      '$modelId::$functionName';

  static String caseKey(String modelId, String functionName, String caseName) =>
      '$modelId::$functionName::$caseName';

  void registerFunction(
    String modelId,
    String functionName,
    ParityCaseHandler handler,
  ) {
    final key = functionKey(modelId, functionName);
    if (_functionHandlers.containsKey(key)) {
      throw ArgumentError('Duplicate parity handler for $key');
    }
    _functionHandlers[key] = handler;
  }

  void registerCase(
    String modelId,
    String functionName,
    String caseName,
    ParityCaseHandler handler,
  ) {
    final key = caseKey(modelId, functionName, caseName);
    if (_caseHandlers.containsKey(key)) {
      throw ArgumentError('Duplicate parity case handler for $key');
    }
    _caseHandlers[key] = handler;
  }

  ParityCaseHandler? lookup(
    String modelId,
    String functionName,
    String caseName,
  ) =>
      _caseHandlers[caseKey(modelId, functionName, caseName)] ??
      _functionHandlers[functionKey(modelId, functionName)];

  Iterable<String> get registeredFunctionKeys => _functionHandlers.keys;
  Iterable<String> get registeredCaseKeys => _caseHandlers.keys;
}

enum ParityCaseStatus { passed, failed, pendingImplementation }

class ParityCaseReport {
  ParityCaseReport({
    required this.modelId,
    required this.fileName,
    required this.functionName,
    required this.caseName,
    required this.status,
    List<String> differences = const <String>[],
    this.error,
  }) : differences = List<String>.unmodifiable(differences);

  final String modelId;
  final String fileName;
  final String functionName;
  final String caseName;
  final ParityCaseStatus status;
  final List<String> differences;
  final String? error;

  String get id => '$modelId/$fileName::$caseName';
}

class ParitySuiteReport {
  ParitySuiteReport(List<ParityCaseReport> cases)
      : cases = List<ParityCaseReport>.unmodifiable(cases);

  final List<ParityCaseReport> cases;

  int get total => cases.length;

  Iterable<ParityCaseReport> get passed =>
      cases.where((c) => c.status == ParityCaseStatus.passed);

  Iterable<ParityCaseReport> get failed =>
      cases.where((c) => c.status == ParityCaseStatus.failed);

  Iterable<ParityCaseReport> get pending =>
      cases.where((c) => c.status == ParityCaseStatus.pendingImplementation);

  bool get hasFailures => failed.isNotEmpty;
  bool get isFullyImplemented => pending.isEmpty;

  String summary() =>
      'parity total=$total passed=${passed.length} '
      'failed=${failed.length} pending=${pending.length}';
}

/// Executes every case across [fixtures] using handlers registered in [registry].
///
/// Every case produces exactly one [ParityCaseReport]:
/// - `passed` when the registered handler matches `expect` under manifest tolerance.
/// - `failed` when differences occur or the handler throws.
/// - `pendingImplementation` when no handler is registered yet.
ParitySuiteReport runParitySuite(
  Iterable<ParityFixtureRef> fixtures,
  ParityHandlerRegistry registry, {
  Set<String> extraExactFields = const <String>{},
}) {
  final exactFields = <String>{...ParityExactFields.all, ...extraExactFields};
  final reports = <ParityCaseReport>[];

  for (final ref in fixtures) {
    final fixture = ref.fixture;
    for (final row in fixture.cases) {
      final caseName = row['name'] as String;
      final handler = registry.lookup(ref.modelId, ref.functionName, caseName);
      if (handler == null) {
        reports.add(
          ParityCaseReport(
            modelId: ref.modelId,
            fileName: ref.fileName,
            functionName: ref.functionName,
            caseName: caseName,
            status: ParityCaseStatus.pendingImplementation,
          ),
        );
        continue;
      }

      try {
        final actual = handler(
          row['input'] as JsonMap,
          fixture.manifest,
          fixture,
        );
        final diffs = compareParity(
          row['expect'],
          actual,
          tolerance: fixture.tolerance,
          exactFields: exactFields,
        );
        reports.add(
          ParityCaseReport(
            modelId: ref.modelId,
            fileName: ref.fileName,
            functionName: ref.functionName,
            caseName: caseName,
            status: diffs.isEmpty
                ? ParityCaseStatus.passed
                : ParityCaseStatus.failed,
            differences: diffs,
          ),
        );
      } catch (e) {
        reports.add(
          ParityCaseReport(
            modelId: ref.modelId,
            fileName: ref.fileName,
            functionName: ref.functionName,
            caseName: caseName,
            status: ParityCaseStatus.failed,
            error: '$e',
          ),
        );
      }
    }
  }

  return ParitySuiteReport(reports);
}

/// Verifies [actual] round-trips losslessly through `AnalyticResult` JSON
/// serialization before comparing it with [expected] using [compareParity].
List<String> compareAnalyticResultJson(
  Object? expected,
  AnalyticResult actual, {
  Tolerance? tolerance,
  Set<String> extraExactFields = const <String>{},
}) {
  final encoded = jsonEncode(actual.toJson());
  final decoded = jsonDecode(encoded);
  final roundTripped = AnalyticResult.fromJson(decoded);
  final reencoded = jsonDecode(jsonEncode(roundTripped.toJson()));
  final exactFields = <String>{...ParityExactFields.all, ...extraExactFields};

  final roundTripDiffs = compareParity(
    decoded,
    reencoded,
    tolerance: Tolerance.parse(const <String, dynamic>{'kind': 'exact'}),
    exactFields: exactFields,
  );
  if (roundTripDiffs.isNotEmpty) {
    return roundTripDiffs
        .map((d) => 'round_trip:$d')
        .toList(growable: false);
  }

  return compareParity(
    expected,
    reencoded,
    tolerance: tolerance,
    exactFields: exactFields,
  );
}
