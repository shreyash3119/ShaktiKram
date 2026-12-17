import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/db/export_log.dart';
import '../../../core/db/local_store.dart';
import '../../../core/db/sqflite_local_store.dart' show isTemporaryBackupCopy, removeTemporaryBackupCopies;
import '../../../core/db/storage_stats.dart';
import '../../reports/data/export_service.dart';
/// Where the full database copies made for sharing are written (the app's cache folder).
typedef TemporaryDirectory = Future<String> Function();

/// What the app keeps on the phone, split so the owner can see where the space goes.
class StorageReport {
  const StorageReport({
    required this.database,
    required this.reportFiles,
    required this.reportBytes,
    required this.backupFiles,
    required this.backupBytes,
    required this.tempCopyFiles,
    required this.tempCopyBytes,
  });

  /// Null when the store is not a file database.
  final DatabaseStats? database;

  /// Saved Excel / PDF reports and CSV exports that are still on the phone. They can be made again from the data.
  final int reportFiles;
  final int reportBytes;

  /// Full backups saved in the app. Never removed by the Storage page.
  final int backupFiles;
  final int backupBytes;

  /// Database copies left over from sharing. Safe to remove.
  final int tempCopyFiles;
  final int tempCopyBytes;

  int get cachedInsights => database?.rowsOf('insight_cache') ?? 0;
  int get totalBytes => (database?.totalBytes ?? 0) + reportBytes + backupBytes + tempCopyBytes;
}

/// What a "delete old reports" run would remove, shown before anything is deleted.
class OldReports {
  const OldReports(this.entries, this.bytes);
  final List<ExportLogEntry> entries;
  final int bytes;
  bool get isEmpty => entries.isEmpty;
}

/// Looks at, and tidies, the files and caches the app owns. Everything it removes can be made again (cached copies of
/// server figures, report files, shared database copies). It never touches records, pending changes, sync history or
/// full backups.
class StorageService {
  StorageService({
    required LocalStore store,
    required ExportService exports,
    required TemporaryDirectory temporaryDirectory,
  }) : _store = store,
       _exports = exports,
       _temp = temporaryDirectory;

  final LocalStore _store;
  final ExportService _exports;
  final TemporaryDirectory _temp;

  Future<StorageReport> report() async {
    final db = await _store.databaseStats();
    var reportFiles = 0, reportBytes = 0, backupFiles = 0, backupBytes = 0;
    for (final e in await _exports.history(limit: 1000)) {
      final f = File(e.path);
      if (!await f.exists()) continue;
      final size = await f.length();
      if (e.kind == ExportKind.backupZip) {
        backupFiles++;
        backupBytes += size;
      } else {
        reportFiles++;
        reportBytes += size;
      }
    }
    var tempFiles = 0, tempBytes = 0;
    final dir = Directory(await _temp());
    if (await dir.exists()) {
      await for (final f in dir.list(followLinks: false)) {
        if (f is File && isTemporaryBackupCopy(p.basename(f.path))) {
          tempFiles++;
          tempBytes += await f.length();
        }
      }
    }
    return StorageReport(
      database: db,
      reportFiles: reportFiles,
      reportBytes: reportBytes,
      backupFiles: backupFiles,
      backupBytes: backupBytes,
      tempCopyFiles: tempFiles,
      tempCopyBytes: tempBytes,
    );
  }

  /// Removes the shared database copies. Returns how many files went.
  Future<int> clearTemporaryCopies() async => removeTemporaryBackupCopies(await _temp());

  /// Forgets the cached server figures (daily briefing, trends, ...). They download again when online.
  Future<void> clearCachedInsights() => _store.clearInsights();

  /// Report and CSV files saved more than [days] days ago and still on the phone. Full backups are never listed.
  Future<OldReports> oldReports({int days = 30, DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: days));
    final old = <ExportLogEntry>[];
    var bytes = 0;
    for (final e in await _exports.history(limit: 1000)) {
      if (e.kind == ExportKind.backupZip || !e.createdAt.isBefore(cutoff)) continue;
      final f = File(e.path);
      if (!await f.exists()) continue;
      old.add(e);
      bytes += await f.length();
    }
    return OldReports(old, bytes);
  }

  /// Deletes exactly the files [oldReports] listed (the person has seen the count and size). Returns how many.
  Future<int> deleteReports(List<ExportLogEntry> entries) async {
    var n = 0;
    for (final e in entries) {
      if (e.kind == ExportKind.backupZip) continue; // belt and braces: backups are never deleted here
      await _exports.delete(e);
      n++;
    }
    return n;
  }

  Future<CompactResult> compactDatabase() => _store.compactDatabase();
}

final temporaryDirectoryProvider = Provider<TemporaryDirectory>((ref) => () async => (await getTemporaryDirectory()).path);

final storageServiceProvider = Provider<StorageService>(
  (ref) => StorageService(
    store: ref.read(localStoreProvider),
    exports: ref.read(exportServiceProvider),
    temporaryDirectory: ref.read(temporaryDirectoryProvider),
  ),
);

final storageReportProvider = FutureProvider.autoDispose<StorageReport>((ref) => ref.read(storageServiceProvider).report());
