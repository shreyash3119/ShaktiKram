import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_composer_providers.dart';
import 'package:shaktikram/features/intelligence/data/intelligence_repository.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';
import 'package:shaktikram/features/intelligence/engine/common/artifact_integrity.dart';
import 'package:shaktikram/features/intelligence/engine/config/gate_resolution.dart';
import 'package:shaktikram/features/intelligence/engine/config/intelligence_config.dart';

import 'support/parity.dart';
import 'support/parity_runner.dart';

const String _rfmPinnedSha256 =
    'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3';

const List<String> _assetFiles = <String>[
  'disclosures_v1.0.json',
  'method_registry_v1.0.json',
  'method_registry_v1.2.json',
  'method_registry_v1.3.json',
  'restriction_config_v1.0.json',
  'restriction_config_v1.2.json',
  'restriction_config_v1.3.json',
  'rfm_recal_inference_params_v1.0.json',
];

File _resolvePackageManifestTarget(
  String manifestPath, {
  required Directory assetsRoot,
  required Directory parityRoot,
  required Directory it02Root,
}) {
  if (manifestPath.startsWith('assets/intelligence/')) {
    final rel = manifestPath.substring('assets/intelligence/'.length);
    return File.fromUri(assetsRoot.uri.resolve(rel));
  }
  if (manifestPath.startsWith('shared/ml_parity/')) {
    final rel = manifestPath.substring('shared/ml_parity/'.length);
    return File.fromUri(parityRoot.uri.resolve(rel));
  }
  return File.fromUri(it02Root.uri.resolve(manifestPath));
}

void main() {
  final assetsRoot = resolveAssetsRoot();
  final parityRoot = resolveParityRoot();
  final it02Root = resolveIt02Root();

  group('Scientific asset checksums and sidecars', () {
    test('all assets match their .sha256 sidecars and verifyArtifactBytes', () {
      for (final name in _assetFiles) {
        final assetFile = File.fromUri(assetsRoot.uri.resolve(name));
        final sidecarFile = File.fromUri(assetsRoot.uri.resolve('$name.sha256'));
        expect(assetFile.existsSync(), isTrue, reason: 'missing $name');
        expect(sidecarFile.existsSync(), isTrue, reason: 'missing $name.sha256');

        final bytes = assetFile.readAsBytesSync();
        expect(
          verifySidecar(sidecarFile.readAsStringSync(), name, bytes),
          isTrue,
          reason: '$name sidecar mismatch',
        );
        expect(sha256Hex(bytes), sha256Bytes(bytes));
      }
    });

    test('RFM parameter artifact matches pinned SHA-256 and finite params', () {
      final rfmFile = File.fromUri(
        assetsRoot.uri.resolve('rfm_recal_inference_params_v1.0.json'),
      );
      final bytes = rfmFile.readAsBytesSync();
      final decoded = verifyAndDecodeJsonArtifact(
        bytes,
        expectedSha256: _rfmPinnedSha256,
      );
      expect(decoded.ok, isTrue);
      expect(decoded.check.actualSha256, _rfmPinnedSha256);

      final json = decoded.json!;
      for (final field in const <String>[
        'intercept',
        'slope',
        'conformal_90_half_width_pp',
      ]) {
        final n = requireFiniteNumberAt(
          json,
          <String>['full_release_reference_params', field],
        );
        expect(n.ok, isTrue, reason: '$field must be a finite number');
      }
    });

    test('artifact failures produce exact IT-03a R1 reason code semantics', () {
      final badBytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
      final mismatch = verifyArtifactBytes(badBytes, _rfmPinnedSha256);
      expect(mismatch.ok, isFalse);
      expect(mismatch.failure, ArtifactFailure.checksumMismatch);
      expect(mismatch.failure!.reasonCode, 'ARTIFACT_CHECKSUM_MISMATCH');

      final empty = verifyArtifactBytes(Uint8List(0), _rfmPinnedSha256);
      expect(empty.failure, ArtifactFailure.empty);
      expect(empty.failure!.reasonCode, isNull);

      final malformed = verifyAndDecodeJsonArtifact(
        Uint8List.fromList(utf8.encode('{bad json')),
        expectedSha256: sha256Hex(utf8.encode('{bad json')),
      );
      expect(malformed.ok, isFalse);
      expect(malformed.check.failure, ArtifactFailure.malformed);
      expect(malformed.check.failure!.reasonCode, isNull);
    });
  });

  group('IT-02 v1.1 registry and config integrity', () {
    test('parses cleanly with 19 outputs, 13 gates, 12 disclosures and alias', () {
      final registryJson = File.fromUri(
        assetsRoot.uri.resolve('method_registry_v1.0.json'),
      ).readAsStringSync();
      final restrictionsJson = File.fromUri(
        assetsRoot.uri.resolve('restriction_config_v1.0.json'),
      ).readAsStringSync();
      final disclosuresJson = File.fromUri(
        assetsRoot.uri.resolve('disclosures_v1.0.json'),
      ).readAsStringSync();

      final parsed = IntelligenceConfig.parse(
        registryJson: registryJson,
        restrictionsJson: restrictionsJson,
        disclosuresJson: disclosuresJson,
      );
      expect(parsed.ok, isTrue, reason: parsed.error);

      final config = parsed.value!;
      expect(config.registry.schemaVersion, 'skx_method_registry_v1.1');
      expect(config.registry.outputs, hasLength(19));
      expect(config.registry.skipped, isEmpty);
      expect(config.restrictions.gates, hasLength(13));
      expect(config.disclosures.ids, hasLength(12));
      // Known IT-02 v1.1 asset cross-reference discrepancy (frozen assets not
      // edited here): 13 gate IDs in method_registry_v1.0.json do not have
      // exact matching gate_id entries in restriction_config_v1.0.json.
      final problems = config.crossReferenceProblems();
      expect(
        problems.every((p) => p.contains('unknown gate id ')),
        isTrue,
        reason: 'Unexpected non-gate cross-reference problem: $problems',
      );
      expect(problems, hasLength(13));

      final grouped = config.registry.find(
        'm1',
        'f07_volume_f08_intensity_f09_freq',
      );
      expect(grouped, isNotNull);
      expect(grouped!.groupedAliasFor, const <String>[
        'f07_session_volume_load_kg',
        'f08_relative_intensity',
        'f09_exposure_frequency',
      ]);

      final rfmOutput = config.registry.find('m4', 'rfm_recal_bf_fm_ffm')!;
      final unavailable = rfmOutput.newResult(
        availability: AvailabilityStatus.unavailable,
        calculatedAtUtc: DateTime.utc(2026, 12, 23),
        provenance: Provenance(),
        reasonCodesOut: const <String>['ARTIFACT_CHECKSUM_MISMATCH'],
      );
      expect(unavailable.availabilityStatus, AvailabilityStatus.unavailable);
      expect(unavailable.value, isNull);
      expect(unavailable.deploymentFlags, rfmOutput.deploymentFlags);
    });
  });

  group('IT-02 v1.2 frozen archive integrity', () {
    test('preserves v1.2 files with 0 cross-ref mismatches and all active=false', () {
      final registryJson = File.fromUri(
        assetsRoot.uri.resolve('method_registry_v1.2.json'),
      ).readAsStringSync();
      final restrictionsJson = File.fromUri(
        assetsRoot.uri.resolve('restriction_config_v1.2.json'),
      ).readAsStringSync();
      final disclosuresJson = File.fromUri(
        assetsRoot.uri.resolve('disclosures_v1.0.json'),
      ).readAsStringSync();

      final parsed = IntelligenceConfig.parse(
        registryJson: registryJson,
        restrictionsJson: restrictionsJson,
        disclosuresJson: disclosuresJson,
      );
      expect(parsed.ok, isTrue, reason: parsed.error);

      final config = parsed.value!;
      expect(config.registry.schemaVersion, 'skx_method_registry_v1.2');
      expect(config.registry.outputs, hasLength(19));
      expect(config.registry.skipped, isEmpty);
      expect(config.restrictions.gates, hasLength(13));
      expect(config.disclosures.ids, hasLength(12));
      expect(config.crossReferenceProblems(), isEmpty);

      for (final o in config.registry.outputs) {
        expect(o.deploymentFlags.active, isFalse, reason: '${o.key} active must stay false');
        expect(o.recommendationEligible, isFalse, reason: '${o.key} recommendationEligible must stay false');
        expect(resolveOutputGates(o.gateIds, config.restrictions).unresolvedGateIds, isEmpty);
      }

      final eligible = <String>[
        for (final o in config.registry.outputs)
          if (evaluateDirectOutputGate(
            modelId: o.modelId,
            outputId: o.outputId,
            registry: config.registry,
            restrictions: config.restrictions,
          ))
            o.key,
      ];
      expect(
        eligible,
        unorderedEquals(const <String>[
          'm2/checkin_descriptive_summary',
          'm4/bmi_whtr_weight_trends',
        ]),
      );

      // Archived v1.2 files match candidate source byte-for-byte.
      final candidateRoot = Directory('../docs/intelligence/it02_v1.2_candidate');
      for (final name in const <String>[
        'method_registry_v1.2.json',
        'method_registry_v1.2.json.sha256',
        'restriction_config_v1.2.json',
        'restriction_config_v1.2.json.sha256',
      ]) {
        final assetBytes = File.fromUri(assetsRoot.uri.resolve(name)).readAsBytesSync();
        final candBytes = File.fromUri(candidateRoot.uri.resolve(name)).readAsBytesSync();
        expect(assetBytes, candBytes, reason: '$name differs from candidate');
      }
    });
  });

  group('Phase F v1.3 promoted production assets integrity', () {
    test('loads v1.3 runtime paths with 0 cross-ref mismatches and F1-F8 gates', () {
      expect(kMethodRegistryAssetPath, 'assets/intelligence/method_registry_v1.3.json');
      expect(kRestrictionConfigAssetPath, 'assets/intelligence/restriction_config_v1.3.json');
      expect(kDisclosuresAssetPath, 'assets/intelligence/disclosures_v1.0.json');

      final registryJson = File.fromUri(
        assetsRoot.uri.resolve('method_registry_v1.3.json'),
      ).readAsStringSync();
      final restrictionsJson = File.fromUri(
        assetsRoot.uri.resolve('restriction_config_v1.3.json'),
      ).readAsStringSync();
      final disclosuresJson = File.fromUri(
        assetsRoot.uri.resolve('disclosures_v1.0.json'),
      ).readAsStringSync();

      final parsed = IntelligenceConfig.parse(
        registryJson: registryJson,
        restrictionsJson: restrictionsJson,
        disclosuresJson: disclosuresJson,
      );
      expect(parsed.ok, isTrue, reason: parsed.error);

      final config = parsed.value!;
      expect(config.registry.schemaVersion, 'skx_method_registry_v1.3');
      expect(config.registry.outputs, hasLength(19));
      expect(config.registry.skipped, isEmpty);
      expect(config.restrictions.gates, hasLength(13));
      expect(config.disclosures.ids, hasLength(12));
      expect(config.crossReferenceProblems(), isEmpty);

      for (final o in config.registry.outputs) {
        expect(o.deploymentFlags.active, isFalse, reason: '${o.key} active must stay false');
        expect(o.recommendationEligible, isFalse, reason: '${o.key} recommendationEligible must stay false');
        expect(resolveOutputGates(o.gateIds, config.restrictions).unresolvedGateIds, isEmpty);
      }

      // Open/excluded scientific & licensing gates must stay fail-closed.
      for (final blockedId in const <String>[
        'D-F06_AUDIT',
        'M3-012',
        'M3-013',
        'DM1-12',
        'M1-014/M1-002',
        'D-E14_PMDATA',
        'D-E14_SOCCERMON',
        'M2-PMD-003',
        'D-F09_REDESIGN',
      ]) {
        expect(
          config.restrictions.gate(blockedId)!.personalActive,
          isFalse,
          reason: '$blockedId must stay personalActive=false',
        );
      }

      // Evidenced gates post OD-10 + df07 + F5 + D-F08 unlock local opt-in only.
      expect(config.restrictions.gate('OD-10_BACKUP')!.personalActive, isTrue);
      expect(config.restrictions.gate('D-F07_TYPE_CONFIRM')!.personalActive, isTrue);
      expect(config.restrictions.gate('M4-032/M4-033')!.personalActive, isTrue);
      expect(config.restrictions.gate('D-F08_REAL_INPUTS')!.personalActive, isTrue);

      final eligible = <String>[
        for (final o in config.registry.outputs)
          if (evaluateDirectOutputGate(
            modelId: o.modelId,
            outputId: o.outputId,
            registry: config.registry,
            restrictions: config.restrictions,
          ))
            o.key,
      ];
      expect(
        eligible,
        unorderedEquals(const <String>[
          'm1/f01_e1rm_kg',
          'm1/f02_session_best_e1rm_kg',
          'm1/f03_f05_f06_f10_personal_records',
          'm1/f04_rel_strength',
          'm1/f07_session_volume_load_kg',
          'm1/f08_relative_intensity',
          'm1/f09_exposure_frequency',
          'm1/f07_volume_f08_intensity_f09_freq',
          'm1/f11_theil_sen_trend',
          'm2/checkin_descriptive_summary',
          'm4/bmi_whtr_weight_trends',
          'm4/rfm_recal_bf_fm_ffm',
        ]),
      );
    });
  });

  group('IT-02 package manifest and parity manifests', () {
    test('verifies package_manifest.json sidecar and all 44 covered entries', () {
      final manifestFile = File.fromUri(
        it02Root.uri.resolve('package_manifest.json'),
      );
      final sidecarFile = File.fromUri(
        it02Root.uri.resolve('package_manifest.json.sha256'),
      );
      final manifestBytes = manifestFile.readAsBytesSync();
      expect(
        verifySidecar(
          sidecarFile.readAsStringSync(),
          'package_manifest.json',
          manifestBytes,
        ),
        isTrue,
      );

      final manifest = jsonDecode(utf8.decode(manifestBytes)) as JsonMap;
      expect(manifest['file_count'], 44);
      final files = manifest['files'] as JsonMap;
      expect(files, hasLength(44));

      for (final relPath in files.keys) {
        final target = _resolvePackageManifestTarget(
          relPath,
          assetsRoot: assetsRoot,
          parityRoot: parityRoot,
          it02Root: it02Root,
        );
        expect(target.existsSync(), isTrue, reason: 'missing $relPath');
        expect(
          verifyManifestEntry(manifest, relPath, target.readAsBytesSync()),
          isTrue,
          reason: 'SHA-256 mismatch for $relPath',
        );
      }
    });

    test('verifies m1..m4 and real_data manifests and all golden files', () {
      for (final dirName in const <String>['m1', 'm2', 'm3', 'm4', 'real_data']) {
        final dir = Directory.fromUri(parityRoot.uri.resolve('$dirName/'));
        final manifestFile = File.fromUri(dir.uri.resolve('manifest.json'));
        final sidecarFile = File.fromUri(
          dir.uri.resolve('manifest.json.sha256'),
        );
        final manifestBytes = manifestFile.readAsBytesSync();
        expect(
          verifySidecar(
            sidecarFile.readAsStringSync(),
            'manifest.json',
            manifestBytes,
          ),
          isTrue,
          reason: '$dirName/manifest.json sidecar mismatch',
        );

        final manifest = jsonDecode(utf8.decode(manifestBytes)) as JsonMap;
        final files = manifest['files'] as JsonMap;
        if (dirName == 'real_data') {
          expect(files, hasLength(11));
        }
        for (final entryName in files.keys) {
          final file = File.fromUri(dir.uri.resolve(entryName));
          expect(file.existsSync(), isTrue, reason: 'missing $dirName/$entryName');
          expect(
            verifyManifestEntry(manifest, entryName, file.readAsBytesSync()),
            isTrue,
            reason: 'SHA-256 mismatch for $dirName/$entryName',
          );
        }
      }
    });
  });
}
