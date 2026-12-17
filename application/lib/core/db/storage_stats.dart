/// Facts about the phone database file, and the rules for when compacting it is worth doing.
class DatabaseStats {
  const DatabaseStats({
    required this.fileBytes,
    required this.walBytes,
    required this.pageSize,
    required this.pageCount,
    required this.freePages,
    required this.rows,
    this.settledHistory = 0,
  });

  /// The main database file.
  final int fileBytes;

  /// The write-ahead log next to it (usually small; emptied by a checkpoint).
  final int walBytes;
  final int pageSize;
  final int pageCount;

  /// Pages inside the file that hold nothing (left by deleted rows). Compacting returns them to the phone.
  final int freePages;

  /// Row count per table, for example `{'records': 4210, 'outbox': 12}`.
  final Map<String, int> rows;

  /// Settled sync-issue rows kept as history. Shown for information only; nothing here ever removes them.
  final int settledHistory;

  int get totalBytes => fileBytes + walBytes;
  int get reclaimableBytes => freePages * pageSize;
  int rowsOf(String table) => rows[table] ?? 0;

  /// Compacting rewrites the whole file, so it is only offered when it gives back a meaningful share.
  bool get worthCompacting => reclaimableBytes >= minReclaimBytes && freePages * 5 >= pageCount;

  /// At least this much must be free inside the file (and be a fifth of it) before compacting is worth the rewrite.
  static const minReclaimBytes = 512 * 1024;
}

/// What a compaction did. [ran] is false when it was skipped or stopped before changing anything.
class CompactResult {
  const CompactResult({required this.ran, required this.message, this.bytesBefore = 0, this.bytesAfter = 0});

  final bool ran;
  final String message;
  final int bytesBefore;
  final int bytesAfter;

  int get savedBytes => bytesBefore > bytesAfter ? bytesBefore - bytesAfter : 0;
}

/// "1.4 MB" style size for the Storage page.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB'];
  var v = bytes / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} ${units[i]}';
}
