import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/app.dart';
import 'package:shaktikram/core/backend/report_error.dart';
import 'package:shaktikram/core/backend/reporting_gateway.dart';
import 'package:shaktikram/core/db/export_log.dart';
import 'package:shaktikram/core/sync/sync_status.dart';
import 'package:shaktikram/core/widgets/controls.dart' show PillTabs;
import 'package:shaktikram/features/reports/data/export_service.dart';
import 'package:shaktikram/features/reports/data/report_period.dart';
import 'package:shaktikram/features/reports/data/report_repository.dart';

import 'support/fakes.dart';
import 'support/memory_local_store.dart';
import 'support/report_fixtures.dart';
import 'support/store_contract.dart' show pulled, uid;

/// An export service that records entries but never touches the disk (file I/O does not finish inside testWidgets).
class _FakeExportService extends ExportService {
  _FakeExportService(this._store, ReportingGateway gateway)
    : super(store: _store, gateway: gateway, directory: () async => '/unused');

  final MemoryLocalStore _store;

  final List<String> calls = [];
  Set<String>? lastSections;
  ReportError? failWith;
  BackupValidation? validation;

  Future<ExportLogEntry> _log(ExportKind kind, String label) async {
    final e = failWith;
    if (e != null) throw e;
    return _store.addExportLog(
      ExportLogEntry(
        kind: kind,
        label: label,
        path: '/unused/${kind.wire}.bin',
        sizeBytes: 2048,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<ExportLogEntry> exportReport(
    ReportRequest request,
    ReportFormat format, {
    Set<String>? sections,
    Map<String, dynamic>? intelligenceSnapshot,
    DownloadProgress? onProgress,
  }) {
    lastSections = sections;
    calls.add('report:${format.wire}:${request.query.label}');
    return _log(
      format == ReportFormat.xlsx
          ? ExportKind.reportXlsx
          : ExportKind.reportPdf,
      request.query.label,
    );
  }

  @override
  Future<ExportLogEntry> exportBackup(
    BackupKind kind, {
    bool includeMedia = false,
    DownloadProgress? onProgress,
  }) {
    calls.add('backup:${kind.name}:media=$includeMedia');
    return _log(
      kind == BackupKind.fullZip ? ExportKind.backupZip : ExportKind.dataCsv,
      kind == BackupKind.fullZip ? 'Full backup' : 'CSV data export',
    );
  }

  @override
  Future<BackupValidation> validate(String path) async {
    calls.add('validate:$path');
    return validation ??
        const BackupValidation(
          ok: true,
          errors: [],
          warnings: [],
          counts: {'workout_session': 2},
        );
  }

  @override
  Future<bool> fileExists(ExportLogEntry entry) async => true;

  @override
  Future<void> delete(ExportLogEntry entry) async {}
}

class _FixedSync extends SyncStatusNotifier {
  _FixedSync(this._value);
  final SyncStatus _value;
  @override
  SyncStatus build() => _value;
  @override
  Future<void> syncNow({bool force = false}) async {}
}

class _Sharer implements FileSharer {
  final List<String> shared = [];
  @override
  Future<void> share(String path, {String? mime, String? subject}) async =>
      shared.add(path);
}

class _Picker implements BackupFilePicker {
  _Picker(this.path);
  final String? path;
  @override
  Future<String?> pickBackupZip() async => path;
}

class _Setup {
  _Setup({this.sync, String? pick})
    : harness = Harness.ready(),
      gateway = FakeReportingGateway(),
      picker = _Picker(pick),
      sharer = _Sharer() {
    export = _FakeExportService(harness.local, gateway);
  }

  final SyncStatus? sync;
  final Harness harness;
  final FakeReportingGateway gateway;
  final _Picker picker;
  final _Sharer sharer;
  late final _FakeExportService export;

  List<Override> get overrides => [
    ...harness.overrides,
    reportingGatewayProvider.overrideWithValue(gateway),
    reportQueryProvider.overrideWith(
      (ref) => ReportQuery.monthly(2026, 11),
    ),
    exportServiceProvider.overrideWithValue(export),
    fileSharerProvider.overrideWithValue(sharer),
    backupFilePickerProvider.overrideWithValue(picker),
    if (sync != null) syncStatusProvider.overrideWith(() => _FixedSync(sync!)),
  ];
}

Future<void> _open(WidgetTester tester, _Setup s, String tab) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: ObjectKey(s),
      overrides: s.overrides,
      child: const ShaktiKramApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(Key('nav-$tab')),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('one screen: period pills, sections, readiness, format and files', (tester) async {
    final s = _Setup();
    await _open(tester, s, 'Reports');
    expect(find.text('Configure, generate, and manage data exports'), findsOneWidget);
    for (final t in ['7 Days', '30 Days', 'Quarter', 'Custom']) {
      expect(
        find.descendant(of: find.byType(PillTabs), matching: find.text(t)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(
        of: find.byKey(const Key('readiness-card')),
        matching: find.text('30 Days'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('date-range-card')), findsNothing, reason: 'collapsed unless Custom');
    expect(tester.widget<Switch>(find.descendant(of: find.byKey(const Key('scope-workouts')), matching: find.byType(Switch))).value, isTrue);
    expect(tester.widget<Switch>(find.descendant(of: find.byKey(const Key('scope-strength')), matching: find.byType(Switch))).value, isTrue);
    expect(tester.widget<Switch>(find.descendant(of: find.byKey(const Key('scope-body')), matching: find.byType(Switch))).value, isFalse);
    expect(tester.widget<Switch>(find.descendant(of: find.byKey(const Key('scope-lifestyle')), matching: find.byType(Switch))).value, isFalse);
    expect(find.byKey(const Key('ready-workouts')), findsOneWidget);
    expect(find.byKey(const Key('ready-body')), findsNothing);
    expect(find.text('Download Report (.xlsx)'), findsOneWidget);
    expect(find.text('Create Backup'), findsOneWidget);
    expect(find.text('Restore File'), findsOneWidget);
    expect(find.text('No files saved yet.'), findsOneWidget);
    expect(s.gateway.summaryCalls, isEmpty, reason: 'the hub no longer asks for summaries');
  });

  testWidgets('Custom opens the date range card; Select all and Reset change the sections', (tester) async {
    final s = _Setup();
    await _open(tester, s, 'Reports');
    await _tap(tester, find.text('Custom'));
    expect(find.byKey(const Key('date-range-card')), findsOneWidget);
    expect(find.byKey(const Key('chip-This Month')), findsOneWidget);
    expect(find.byKey(const Key('chip-All Time')), findsOneWidget);
    await _tap(tester, find.byKey(const Key('chip-All Time')));
    expect(find.text('All records'), findsNWidgets(2));
    await _tap(tester, find.byKey(const Key('scope-toggle-all')));
    expect(find.byKey(const Key('ready-lifestyle')), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('scope-toggle-all')));
    expect(find.byKey(const Key('ready-lifestyle')), findsNothing);
    await _tap(tester, find.text('7 Days'));
    expect(find.byKey(const Key('date-range-card')), findsNothing);
  });

  testWidgets('an empty period cannot be exported; ticking a section with records enables it', (tester) async {
    final s = _Setup();
    await s.harness.local.applyPulled([
      pulled('body_measurements', 1, {
        'id': uid(1),
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'local_date': '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}',
        'tz_offset_minutes': 0,
        'measurement_type': 'weight',
        'value': 78,
        'source': 'manual',
      }),
    ], 1);
    await _open(tester, s, 'Reports');
    expect(find.text('Nothing to export for these sections in this period.'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('download-report')));
    expect(s.export.calls, isEmpty);
    await _tap(tester, find.byType(Switch).at(2));
    expect(find.text('1 measurement'), findsOneWidget);
    expect(find.text('Nothing to export for these sections in this period.'), findsNothing);
  });

  testWidgets('Download sends the chosen format and sections and lists the saved file', (tester) async {
    final s = _Setup();
    await s.harness.local.applyPulled([
      pulled('body_measurements', 1, {
        'id': uid(1),
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'local_date': '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}',
        'tz_offset_minutes': 0,
        'measurement_type': 'weight',
        'value': 78,
        'source': 'manual',
      }),
    ], 1);
    await _open(tester, s, 'Reports');
    await _tap(tester, find.byType(Switch).at(2));
    await _tap(tester, find.byKey(const Key('format-pdf')));
    expect(find.text('Download Report (.pdf)'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('download-report')));
    expect(s.export.calls.single, startsWith('report:pdf:'));
    expect(s.export.lastSections, {'workouts', 'strength', 'body'});
    expect(find.byKey(const Key('export-done')), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('1 file'), findsOneWidget);
    await tester.tap(find.byKey(const Key('export-done')));
    await tester.pumpAndSettle();
    expect(s.sharer.shared.single, '/unused/report_pdf.bin');
  });

  testWidgets('Create Backup saves a full backup and lists it; Restore File opens the check screen', (tester) async {
    final s = _Setup();
    await _open(tester, s, 'Reports');
    await _tap(tester, find.byKey(const Key('create-backup')));
    expect(s.export.calls.single, 'backup:fullZip:media=false');
    expect(find.byKey(const Key('backup-done')), findsOneWidget);
    expect(find.text('ZIP'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('restore-file')));
    expect(find.text('Backup & data export'), findsWidgets);
    expect(find.text('Choose a file to check'), findsOneWidget);
  });

  testWidgets('changes that have not synced are called out', (tester) async {
    final s = _Setup(
      sync: const SyncStatus(SyncPhase.pending, pendingCount: 3),
    );
    await _open(tester, s, 'Reports');
    expect(
      find.text('On this phone: 3 changes not synced yet'),
      findsOneWidget,
    );
    expect(find.textContaining('do not include these changes'), findsOneWidget);
  });

  testWidgets('the notice has a working Sync now and a button to Sync issues', (tester) async {
    final s = _Setup(
      sync: const SyncStatus(SyncPhase.attention, pendingCount: 2, issueCount: 1),
    );
    await _open(tester, s, 'Reports');
    expect(find.byKey(const Key('reports-sync-now')), findsOneWidget);
    await _tap(tester, find.byKey(const Key('reports-sync-now')));
    // Something is said back, whatever the outcome.
    expect(find.byType(SnackBar), findsOneWidget);
    await _tap(tester, find.byKey(const Key('reports-sync-issues')));
    expect(find.text('Changes that need your attention'), findsOneWidget);
  });

  testWidgets('the Sync issues button only appears when the server refused something', (tester) async {
    final s = _Setup(sync: const SyncStatus(SyncPhase.pending, pendingCount: 2));
    await _open(tester, s, 'Reports');
    expect(find.byKey(const Key('reports-sync-now')), findsOneWidget);
    expect(find.byKey(const Key('reports-sync-issues')), findsNothing);
  });

  testWidgets('no notice when everything is synced', (tester) async {
    final s = _Setup();
    await _open(tester, s, 'Reports');
    expect(find.textContaining('not synced yet'), findsNothing);
  });

  testWidgets('an export that fails shows why and saves nothing', (tester) async {
    final s = _Setup();
    await s.harness.local.applyPulled([
      pulled('body_measurements', 1, {
        'id': uid(1),
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'local_date': '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}',
        'tz_offset_minutes': 0,
        'measurement_type': 'weight',
        'value': 78,
        'source': 'manual',
      }),
    ], 1);
    s.export.failWith = const ReportError(
      ReportErrorKind.serviceUnavailable,
      'The reporting service is not ready: Report generation failed',
    );
    await _open(tester, s, 'Reports');
    await _tap(tester, find.byType(Switch).at(2));
    await _tap(tester, find.byKey(const Key('download-report')));
    expect(find.byKey(const Key('export-error')), findsOneWidget);
    expect(find.textContaining('Report generation failed'), findsOneWidget);
    expect(find.text('No files saved yet.'), findsOneWidget);
  });

  testWidgets('Settings: honest backup wording and working links', (
    tester,
  ) async {
    final s = _Setup();
    await _open(tester, s, 'Settings');
    expect(find.textContaining('Local backup, not cloud sync'), findsNothing);
    expect(find.textContaining('Auto-backup'), findsNothing);
    expect(find.text('Restore…'), findsNothing);
    expect(find.text('Sign out'), findsNothing);
    expect(find.text('Danger zone'), findsNothing);

    await _tap(tester, find.text('Data & sync'));
    expect(find.textContaining('never made automatically'), findsOneWidget);
    await _tap(tester, find.text('Export data'));
    expect(find.text('Included sections'), findsOneWidget);
  });

  testWidgets(
    'Backup screen: full backup, CSV export and the restore explanation',
    (tester) async {
      final s = _Setup();
      await _open(tester, s, 'Settings');
      await _tap(tester, find.text('Data & sync'));
      await _tap(tester, find.text('Backup & data export'));

      expect(find.byKey(const Key('last-backup')), findsOneWidget);
      expect(
        find.text('No backup has been made from this phone yet.'),
        findsOneWidget,
      );
      expect(
        tester.widget<Switch>(find.byType(Switch)).value,
        isFalse,
        reason: 'media is off by default',
      );
      expect(find.textContaining('not confirmed to work'), findsOneWidget);
      expect(find.text('Restore…'), findsNothing);
      expect(find.textContaining('cannot restore a backup'), findsOneWidget);
      expect(find.textContaining('restore_backup.py'), findsOneWidget);
      expect(
        find.textContaining('not a backup: it cannot be restored'),
        findsOneWidget,
      );

      await _tap(tester, find.text('Make a full backup'));
      expect(s.export.calls, ['backup:fullZip:media=false']);
      expect(
        find.textContaining('Last backup made from this phone:'),
        findsOneWidget,
      );

      await _tap(tester, find.text('Export data as CSV'));
      expect(s.export.calls.last, 'backup:csvZip:media=false');
    },
  );

  testWidgets('Backup screen: turning media on is passed to the backup', (
    tester,
  ) async {
    final s = _Setup();
    await _open(tester, s, 'Settings');
    await _tap(tester, find.text('Data & sync'));
      await _tap(tester, find.text('Backup & data export'));
    await _tap(tester, find.byType(Switch));
    await _tap(tester, find.text('Make a full backup'));
    expect(s.export.calls.single, 'backup:fullZip:media=true');
  });

  testWidgets(
    'Backup screen: a checked file shows its verdict, warnings, errors and counts',
    (tester) async {
      final s = _Setup(pick: '/phone/fitness-backup.zip');
      s.export.validation = BackupValidation(
        ok: false,
        errors: const ['Missing table: exercise'],
        warnings: const ['Media not included'],
        counts: const {'workout_session': 3, 'exercise': 0},
        exportedAt: DateTime.utc(2026, 11, 14, 10),
        formatVersion: 1,
        mediaIncluded: false,
      );
      await _open(tester, s, 'Settings');
      await _tap(tester, find.text('Data & sync'));
      await _tap(tester, find.text('Backup & data export'));
      await _tap(tester, find.text('Choose a file to check'));

      expect(s.export.calls.single, 'validate:/phone/fitness-backup.zip');
      expect(find.text('This backup has problems'), findsOneWidget);
      expect(find.text('Missing table: exercise'), findsOneWidget);
      expect(find.text('Media not included'), findsOneWidget);
      expect(find.text('Workout session'), findsOneWidget);
      expect(find.textContaining('3 rows in 2 tables'), findsOneWidget);
      expect(find.textContaining('format 1'), findsOneWidget);
    },
  );

  testWidgets('Backup screen: cancelling the file picker does nothing', (
    tester,
  ) async {
    final s = _Setup();
    await _open(tester, s, 'Settings');
    await _tap(tester, find.text('Data & sync'));
      await _tap(tester, find.text('Backup & data export'));
    await _tap(tester, find.text('Choose a file to check'));
    expect(s.export.calls, isEmpty);
    expect(find.byKey(const Key('validation-verdict')), findsNothing);
  });
}
