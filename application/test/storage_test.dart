import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shaktikram/core/db/export_log.dart';
import 'package:shaktikram/core/db/sqflite_local_store.dart';
import 'package:shaktikram/core/db/storage_stats.dart';
import 'package:shaktikram/features/reports/data/export_service.dart';
import 'package:shaktikram/features/settings/data/storage_service.dart';

import 'support/memory_local_store.dart';
import 'support/report_fixtures.dart';

DatabaseStats _stats({int pageSize = 4096, int pages = 1000, int free = 0}) =>
    DatabaseStats(fileBytes: pageSize * pages, walBytes: 0, pageSize: pageSize, pageCount: pages, freePages: free, rows: const {'records': 5});

void main() {
  group('sizes and the compact rule', () {
    test('formatBytes', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1023), '1023 B');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(250 * 1024 * 1024), '250 MB');
    });

    test('compacting is offered only when a meaningful share is unused', () {
      expect(_stats(free: 0).worthCompacting, isFalse);
      // 100 free of 1000 pages = 400 KB and 10 %: too little.
      expect(_stats(free: 100).worthCompacting, isFalse);
      // 300 free of 1000 pages = 1.2 MB and 30 %.
      expect(_stats(free: 300).worthCompacting, isTrue);
      // Lots of bytes but a tiny share of a big file.
      expect(_stats(pages: 100000, free: 5000).worthCompacting, isFalse);
      expect(_stats(free: 300).reclaimableBytes, 300 * 4096);
    });
  });

  group('temporary database copies', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('skx-storage-test'));
    tearDown(() async => dir.delete(recursive: true));

    test('only the files made by the database copy are recognised', () {
      expect(isTemporaryBackupCopy('shaktikram-phone-database-20261216101500.db'), isTrue);
      expect(isTemporaryBackupCopy('shaktikram-phone-database-20261216101500.db-wal'), isTrue);
      expect(isTemporaryBackupCopy('shaktikram.db'), isFalse);
      expect(isTemporaryBackupCopy('shaktikram-phone-database-notes.db'), isFalse);
      expect(isTemporaryBackupCopy('backup.zip'), isFalse);
    });

    test('removeTemporaryBackupCopies deletes the copies and nothing else', () async {
      final copy = File(p.join(dir.path, 'shaktikram-phone-database-20261216101500.db'))..writeAsStringSync('x');
      final wal = File(p.join(dir.path, 'shaktikram-phone-database-20261216101500.db-wal'))..writeAsStringSync('x');
      final live = File(p.join(dir.path, 'shaktikram.db'))..writeAsStringSync('keep');
      final other = File(p.join(dir.path, 'report.pdf'))..writeAsStringSync('keep');
      expect(await removeTemporaryBackupCopies(dir.path), 2);
      expect(copy.existsSync(), isFalse);
      expect(wal.existsSync(), isFalse);
      expect(live.existsSync(), isTrue);
      expect(other.existsSync(), isTrue);
      expect(await removeTemporaryBackupCopies(p.join(dir.path, 'missing')), 0);
    });
  });

  group('StorageService', () {
    late Directory dir;
    late Directory temp;
    late MemoryLocalStore store;
    late StorageService service;
    final now = DateTime(2026, 12, 16, 12);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('skx-storage-svc');
      temp = Directory(p.join(dir.path, 'cache'))..createSync();
      store = MemoryLocalStore();
      final exports = ExportService(store: store, gateway: FakeReportingGateway(), directory: () async => dir.path);
      service = StorageService(store: store, exports: exports, temporaryDirectory: () async => temp.path);
    });
    tearDown(() async => dir.delete(recursive: true));

    Future<ExportLogEntry> add(ExportKind kind, int ageDays, String name, {int bytes = 10}) async {
      final f = File(p.join(dir.path, name))..writeAsBytesSync(List.filled(bytes, 1));
      return store.addExportLog(
        ExportLogEntry(kind: kind, label: name, path: f.path, sizeBytes: bytes, createdAt: now.subtract(Duration(days: ageDays))),
      );
    }

    test('the report splits reports, backups and temporary copies', () async {
      await add(ExportKind.reportPdf, 1, 'a.pdf', bytes: 100);
      await add(ExportKind.dataCsv, 40, 'b.csv', bytes: 50);
      await add(ExportKind.backupZip, 90, 'c.zip', bytes: 1000);
      File(p.join(temp.path, 'shaktikram-phone-database-20261216101500.db')).writeAsBytesSync(List.filled(70, 1));
      final r = await service.report();
      expect((r.reportFiles, r.reportBytes), (2, 150));
      expect((r.backupFiles, r.backupBytes), (1, 1000));
      expect((r.tempCopyFiles, r.tempCopyBytes), (1, 70));
      expect(r.database, isNull);
      expect(r.totalBytes, 1220);
    });

    test('a file removed outside the app is not counted', () async {
      final e = await add(ExportKind.reportPdf, 1, 'gone.pdf');
      File(e.path).deleteSync();
      expect((await service.report()).reportFiles, 0);
    });

    test('old reports: only reports older than the cutoff, never backups', () async {
      await add(ExportKind.reportPdf, 5, 'new.pdf');
      final oldPdf = await add(ExportKind.reportPdf, 31, 'old.pdf', bytes: 20);
      final oldCsv = await add(ExportKind.dataCsv, 60, 'old.csv', bytes: 30);
      await add(ExportKind.backupZip, 400, 'old.zip');
      final old = await service.oldReports(now: now);
      expect(old.entries.map((e) => e.fileName).toSet(), {'old.pdf', 'old.csv'});
      expect(old.bytes, 50);
      expect(await service.deleteReports(old.entries), 2);
      expect(File(oldPdf.path).existsSync(), isFalse);
      expect(File(oldCsv.path).existsSync(), isFalse);
      expect(File(p.join(dir.path, 'new.pdf')).existsSync(), isTrue);
      expect(File(p.join(dir.path, 'old.zip')).existsSync(), isTrue);
      expect((await store.exportLog()).length, 2);
    });

    test('deleteReports refuses a backup even if handed one', () async {
      final b = await add(ExportKind.backupZip, 400, 'b.zip');
      expect(await service.deleteReports([b]), 0);
      expect(File(b.path).existsSync(), isTrue);
    });

    test('clearTemporaryCopies leaves other cache files', () async {
      File(p.join(temp.path, 'shaktikram-phone-database-20261216101500.db')).writeAsStringSync('x');
      File(p.join(temp.path, 'other.tmp')).writeAsStringSync('x');
      expect(await service.clearTemporaryCopies(), 1);
      expect(File(p.join(temp.path, 'other.tmp')).existsSync(), isTrue);
    });
  });
}
