import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/storage_stats.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../reports/data/export_service.dart';
import '../data/storage_service.dart';
import 'settings_common.dart';

/// Settings > Data & sync > Storage: where the space goes and a few safe clean-ups. Nothing here removes records,
/// pending changes, sync history or full backups.
class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  bool _busy = false;
  String? _message;

  Future<void> _run(Future<String> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String message;
    try {
      message = await work();
    } catch (_) {
      message = 'That did not work. Nothing was changed.';
    }
    ref.invalidate(storageReportProvider);
    ref.invalidate(exportHistoryProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _deleteOldReports() async {
    final service = ref.read(storageServiceProvider);
    final old = await service.oldReports();
    if (!mounted) return;
    if (old.isEmpty) {
      setState(() => _message = 'No report files older than 30 days.');
      return;
    }
    final yes = await _confirm(
      'Delete old reports?',
      '${old.entries.length} report or CSV file(s) older than 30 days, ${formatBytes(old.bytes)} in all. '
          'You can make them again from your data. Full backups are not touched.',
      'Delete',
    );
    if (!yes) return;
    await _run(() async {
      final n = await service.deleteReports(old.entries);
      return 'Deleted $n file(s).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final report = ref.watch(storageReportProvider);
    final service = ref.read(storageServiceProvider);
    Widget row(String label, String value, {String? sub}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: p.text, fontSize: 17)),
                if (sub != null) Text(sub, style: TextStyle(color: p.muted, fontSize: 14)),
              ],
            ),
          ),
          Text(value, style: TextStyle(color: p.muted, fontSize: 17)),
        ],
      ),
    );
    final r = report.valueOrNull;
    final db = r?.database;
    return SettingsPage(
      title: 'Storage',
      subtitle: 'What the app keeps on this phone',
      children: [
        SettingsCard(
          title: 'Used by ShaktiKram',
          children: [
            if (r == null)
              Text(report.hasError ? 'Could not read the storage figures.' : 'Reading…', style: TextStyle(color: p.muted, fontSize: 16))
            else
              RowList([
                row(
                  'Database',
                  formatBytes(db?.totalBytes ?? 0),
                  sub: db == null ? null : '${db.rowsOf('records')} records · ${formatBytes(db.reclaimableBytes)} unused inside',
                ),
                row('Saved reports and CSV files', formatBytes(r.reportBytes), sub: '${r.reportFiles} file(s), can be made again'),
                row('Full backups', formatBytes(r.backupBytes), sub: '${r.backupFiles} file(s), never removed here'),
                row('Temporary database copies', formatBytes(r.tempCopyBytes), sub: '${r.tempCopyFiles} file(s) left from sharing'),
                row('Cached figures', '${r.cachedInsights}', sub: 'Copies of server summaries'),
                row('Total', formatBytes(r.totalBytes)),
              ]),
          ],
        ),
        SettingsCard(
          title: 'Clean up',
          children: [
            RowList([
              PlainRow(
                'Remove temporary database copies',
                sub: 'Copies made for sharing. Your live data and saved backups stay.',
                chevron: true,
                onTap: _busy
                    ? null
                    : () => _run(() async {
                        final n = await service.clearTemporaryCopies();
                        return n == 0 ? 'No temporary copies to remove.' : 'Removed $n file(s).';
                      }),
              ),
              PlainRow(
                'Clear cached figures',
                sub: 'Download again when online. Nothing you logged is affected.',
                chevron: true,
                onTap: _busy
                    ? null
                    : () => _run(() async {
                        await service.clearCachedInsights();
                        return 'Cached figures cleared.';
                      }),
              ),
              PlainRow(
                'Delete reports older than 30 days',
                sub: 'Excel, PDF and CSV files only. Asks first.',
                chevron: true,
                onTap: _busy ? null : _deleteOldReports,
              ),
              PlainRow(
                'Compact database',
                sub: db == null
                    ? 'Gives unused space back to the phone'
                    : (db.worthCompacting
                          ? '${formatBytes(db.reclaimableBytes)} can be returned. Checks your data before and after.'
                          : 'Already compact'),
                chevron: true,
                onTap: _busy
                    ? null
                    : () => _run(() async {
                        final res = await service.compactDatabase();
                        return res.ran && res.savedBytes > 0 ? '${res.message} Saved ${formatBytes(res.savedBytes)}.' : res.message;
                      }),
              ),
            ]),
          ],
        ),
        if (_busy) const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())),
        if (_message != null)
          Text(_message!, key: const Key('storage-message'), style: TextStyle(color: p.muted, fontSize: 16)),
        Text(
          'Records, pending changes, sync history and full backups are never removed from this page. '
          'For a safety copy of the whole database use Backup & data export.',
          style: TextStyle(color: p.muted, fontSize: 14),
        ),
      ],
    );
  }
}
