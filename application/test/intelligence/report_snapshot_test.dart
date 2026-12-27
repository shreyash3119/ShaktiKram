import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shaktikram/core/backend/report_error.dart';
import 'package:shaktikram/core/backend/reporting_gateway.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_enums.dart';
import 'package:shaktikram/features/intelligence/engine/common/analytic_result.dart';
import 'package:shaktikram/features/intelligence/engine/config/intelligence_config.dart';
import 'package:shaktikram/features/intelligence/engine/config/method_registry.dart';
import 'package:shaktikram/features/intelligence/engine/config/restriction_config.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_feature_flags.dart';
import 'package:shaktikram/features/reports/data/export_service.dart';
import 'package:shaktikram/features/reports/data/intelligence_report_snapshot.dart';
import 'package:shaktikram/features/reports/data/report_period.dart';

import '../support/memory_local_store.dart';
import '../support/report_fixtures.dart';
import 'support/parity_runner.dart';

IntelligenceConfig _loadFrozenConfig() {
  final assets = resolveAssetsRoot();
  return IntelligenceConfig.parse(
    registryJson: File.fromUri(
      assets.uri.resolve('method_registry_v1.0.json'),
    ).readAsStringSync(),
    restrictionsJson: File.fromUri(
      assets.uri.resolve('restriction_config_v1.0.json'),
    ).readAsStringSync(),
    disclosuresJson: File.fromUri(
      assets.uri.resolve('disclosures_v1.0.json'),
    ).readAsStringSync(),
  ).value!;
}

AnalyticResult _result({
  required String modelId,
  required String outputId,
  AvailabilityStatus status = AvailabilityStatus.available,
  Object? value = 100.0,
  bool recEligible = false,
  bool active = false,
}) =>
    AnalyticResult(
      modelId: modelId,
      outputId: outputId,
      methodId: '${modelId}_method',
      methodVersion: '1.0',
      configVersion: '1.1',
      outputClass: OutputClass.formulaEstimate,
      scientificEligibility: ScientificEligibility.personalDeterministic,
      availabilityStatus: status,
      deploymentFlags: DeploymentFlags(
        implemented: true,
        eligible: true,
        licenceOk: true,
        active: active,
      ),
      recommendationEligible: recEligible,
      value: value,
      unit: 'kg',
      calculatedAtUtc: DateTime.utc(2026, 11, 30, 23, 59),
      provenance: Provenance(
        inputsHash: 'hash-1',
        artifactSha256:
            'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3',
      ),
    );

void main() {
  test('default-off flags return null snapshot and preserve GET routing', () async {
    final cfg = _loadFrozenConfig();
    final snap = buildIntelligenceReportSnapshot(
      results: <AnalyticResult>[
        _result(modelId: 'm1', outputId: 'f02_session_best_e1rm_kg', active: true),
      ],
      flags: IntelligenceFeatureFlags.allInactive,
      registry: cfg.registry,
      restrictions: cfg.restrictions,
      periodStart: DateTime.utc(2026, 11, 1),
      periodEnd: DateTime.utc(2026, 11, 30),
      asOfUtc: DateTime.utc(2026, 11, 30, 18),
      calculatedAtUtc: DateTime.utc(2026, 11, 30, 23),
    );
    expect(snap, isNull);

    final dir = await Directory.systemTemp.createTemp('skx_rep_get_');
    addTearDown(() => dir.delete(recursive: true));
    final gw = FakeReportingGateway();
    final svc = ExportService(
      store: MemoryLocalStore(),
      gateway: gw,
      directory: () async => dir.path,
    );
    final req = ReportRequest(ReportQuery.monthly(2026, 11));
    final entry = await svc.exportReport(
      req,
      ReportFormat.pdf,
      intelligenceSnapshot: snap,
    );
    expect(gw.events.single, 'report:pdf:monthly:get');
    expect(entry.detail['intelligence_snapshot'], isNull);
  });

  test('frozen IT-02 v1.1 gates block restricted values even when flags are on', () {
    final cfg = _loadFrozenConfig();
    const allOn = IntelligenceFeatureFlags(
      m1StrengthAnalytics: true,
      m2DescriptiveWellness: true,
      m3ExposureAnalytics: true,
      m3Recommendations: true,
      m4BodyMetrics: true,
      m4RfmEstimates: true,
    );
    final snap = buildIntelligenceReportSnapshot(
      results: <AnalyticResult>[
        _result(modelId: 'm1', outputId: 'f14_plateau_and_o3_hgbt', value: 0.8, recEligible: true, active: true),
        _result(modelId: 'm1', outputId: 'f02_session_best_e1rm_kg', value: 105.0, active: true),
        _result(modelId: 'm2', outputId: 'b1_b2_recovery_baselines', value: 0.5, active: true),
        _result(modelId: 'm4', outputId: 'rfm_recal_bf_fm_ffm', value: 18.2, active: true),
      ],
      flags: allOn,
      registry: cfg.registry,
      restrictions: cfg.restrictions,
      periodStart: DateTime.utc(2026, 11, 1),
      periodEnd: DateTime.utc(2026, 11, 30),
      asOfUtc: DateTime.utc(2026, 11, 30, 18),
      calculatedAtUtc: DateTime.utc(2026, 11, 30, 23),
    );
    expect(snap, isNull);
  });

  test('causal asOfUtc outside period is rejected and eligible snapshot includes freshness metadata', () {
    final openReg = MethodRegistry.fromJson(const <String, Object?>{
      'schema_version': 'skx_method_registry_v1.1',
      'outputs': <Map<String, Object?>>[
        <String, Object?>{
          'model_id': 'm1',
          'output_id': 'f02_session_best_e1rm_kg',
          'method_id': 'm1_session_best_e1rm',
          'method_version': '1.0',
          'config_id': 'cfg',
          'config_version': '1.1',
          'output_class': 'formula_estimate',
          'scientific_eligibility': 'personal_deterministic',
          'allowed_availability_states': <String>['available', 'insufficient'],
          'recommendation_eligible': false,
          'reason_codes': <String>[],
          'restriction_codes': <String>[],
          'disclosure_ids': <String>['DIS_M1_DISPLAY_DEFAULT'],
          'gate_ids': <String>['OPEN_GATE'],
          'deployment_flags': <String, bool>{
            'implemented': true,
            'eligible': true,
            'licence_ok': true,
            'active': true,
          },
        },
      ],
    });
    final openRes = RestrictionConfig.fromJson(const <String, Object?>{
      'gates': <Map<String, Object?>>[
        <String, Object?>{
          'gate_id': 'OPEN_GATE',
          'component': 'test',
          'type': 'data',
          'eng_ok': true,
          'personal_active': true,
          'redistribution_ok': true,
        },
      ],
    });
    expect(
      () => buildIntelligenceReportSnapshot(
        results: const <AnalyticResult>[],
        flags: const IntelligenceFeatureFlags(m1StrengthAnalytics: true),
        registry: openReg,
        restrictions: openRes,
        periodStart: DateTime.utc(2026, 11, 1),
        periodEnd: DateTime.utc(2026, 11, 30),
        asOfUtc: DateTime.utc(2026, 12, 5),
        calculatedAtUtc: DateTime.utc(2026, 12, 5),
      ),
      throwsArgumentError,
    );

    final snap = buildIntelligenceReportSnapshot(
      results: <AnalyticResult>[
        _result(modelId: 'm1', outputId: 'f02_session_best_e1rm_kg', value: 102.5, active: true),
      ],
      flags: const IntelligenceFeatureFlags(m1StrengthAnalytics: true),
      registry: openReg,
      restrictions: openRes,
      periodStart: DateTime.utc(2026, 11, 1),
      periodEnd: DateTime.utc(2026, 11, 30),
      asOfUtc: DateTime.utc(2026, 11, 30, 18),
      calculatedAtUtc: DateTime.utc(2026, 11, 30, 23),
      pendingChanges: 3,
      lastFullSyncUtc: DateTime.utc(2026, 11, 29, 12),
      syncIncomplete: true,
    )!;
    expect(snap['schema_version'], intelligenceSnapshotSchemaVersion);
    expect(snap['pending_changes'], 3);
    expect(snap['sync_incomplete'], isTrue);
    expect(snap['source_scope'], 'client_local_snapshot');
    final results = snap['results'] as List<Map<String, dynamic>>;
    expect(results.single['value'], 102.5);
    expect(results.single['disclosure_ids'], contains('DIS_M1_DISPLAY_DEFAULT'));
    expect(
      results.single['artifact_sha256'],
      'f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3',
    );
  });

  test('HttpReportingGateway routes snapshots to POST and surfaces 404/405/422 explicitly', () async {
    final dir = await Directory.systemTemp.createTemp('skx_rep_post_');
    addTearDown(() => dir.delete(recursive: true));

    String? seenMethod;
    Map<String, dynamic>? seenBody;
    var status = 200;

    final client = MockClient((req) async {
      seenMethod = req.method;
      if (req.method == 'POST') {
        seenBody = jsonDecode(req.body) as Map<String, dynamic>;
      }
      if (status != 200) {
        return http.Response('{"detail":"rejected"}', status);
      }
      return http.Response.bytes(
        <int>[37, 80, 68, 70],
        200,
        headers: const <String, String>{
          'content-type': 'application/pdf',
          'content-disposition': 'attachment; filename="intel.pdf"',
        },
      );
    });

    final gw = HttpReportingGateway(
      baseUrl: Uri.parse('https://reports.example.com'),
      token: ({bool force = false}) async => 'tok',
      client: client,
    );

    final snap = <String, dynamic>{
      'schema_version': intelligenceSnapshotSchemaVersion,
      'results': <Object?>[],
    };
    final dl = await gw.downloadReport(
      query: const <String, String>{
        'period': 'monthly',
        'year': '2026',
        'month': '11',
        'sections': 'workouts,strength',
      },
      format: ReportFormat.pdf,
      directory: dir.path,
      intelligenceSnapshot: snap,
    );
    expect(seenMethod, 'POST');
    expect(seenBody?['year'], 2026);
    expect(seenBody?['sections'], const <String>['workouts', 'strength']);
    expect(seenBody?['intelligence_snapshot'], snap);
    expect(File(p.join(dir.path, dl.fileName)).existsSync(), isTrue);

    // 404 / 405 on older backend fails explicitly instead of silently falling back.
    status = 405;
    await expectLater(
      gw.downloadReport(
        query: const <String, String>{'period': 'monthly', 'year': '2026', 'month': '11'},
        format: ReportFormat.pdf,
        directory: dir.path,
        intelligenceSnapshot: snap,
      ),
      throwsA(
        isA<ReportError>().having(
          (e) => e.kind,
          'kind',
          ReportErrorKind.serviceUnavailable,
        ),
      ),
    );

    // 422 validation error propagates explicitly.
    status = 422;
    await expectLater(
      gw.downloadReport(
        query: const <String, String>{'period': 'monthly', 'year': '2026', 'month': '11'},
        format: ReportFormat.pdf,
        directory: dir.path,
        intelligenceSnapshot: snap,
      ),
      throwsA(
        isA<ReportError>().having((e) => e.statusCode, 'statusCode', 422),
      ),
    );
  });
}
