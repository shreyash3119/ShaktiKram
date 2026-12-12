import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/export_log.dart';
import '../../../core/errors/user_facing_error.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../data/export_service.dart';
import 'report_format.dart';

String errorText(Object e) =>
    e is UserFacingError ? e.message : 'Something went wrong: $e';

String whenText(DateTime t) {
  final d = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

/// Short label for the file-type pill.
String exportBadge(ExportKind k) {
  switch (k) {
    case ExportKind.reportXlsx:
      return 'XLS';
    case ExportKind.reportPdf:
      return 'PDF';
    case ExportKind.backupZip:
      return 'ZIP';
    case ExportKind.dataCsv:
      return 'CSV';
  }
}

Future<void> shareEntry(
  BuildContext context,
  WidgetRef ref,
  ExportLogEntry entry,
) async {
  final messenger = ScaffoldMessenger.of(context);

  try {
    final exists = await ref.read(exportServiceProvider).fileExists(entry);

    if (!context.mounted) return;

    if (!exists) {
      messenger.showSnackBar(
        const SnackBar(content: Text('That file is no longer on this phone.')),
      );
      return;
    }

    await ref.read(fileSharerProvider).share(entry.path, subject: entry.label);
  } catch (e) {
    if (!context.mounted) return;

    messenger.showSnackBar(
      SnackBar(content: Text('Could not share the file: $e')),
    );
  }
}

/// Files the app has saved: reports (`reportsOnly`) or backups and CSV exports.
class ExportHistoryList extends ConsumerWidget {
  const ExportHistoryList({super.key, required this.reportsOnly});
  final bool reportsOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final async = ref.watch(exportHistoryProvider);
    return async.when(
      loading:
          () => const Padding(
            padding: EdgeInsets.all(8),
            child: Center(child: CircularProgressIndicator()),
          ),
      error:
          (e, _) =>
              MutedText('Could not read the saved files: ${errorText(e)}'),
      data: (all) {
        final items = [
          for (final e in all)
            if (e.kind.isReport == reportsOnly) e,
        ];
        if (items.isEmpty) {
          return MutedText(
            reportsOnly
                ? 'No reports saved yet.'
                : 'No backups or data exports saved yet.',
          );
        }
        return RowList([
          for (final e in items)
            InkWell(
              onTap: () => showFileOptions(context, ref, e),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.tile,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        exportBadge(e.kind),
                        style: TextStyle(
                          color: p.link,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.label,
                            style: TextStyle(
                              color: p.text,
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${whenText(e.createdAt).substring(0, 10)} · ${fmtBytes(e.sizeBytes)}',
                            style: TextStyle(color: p.muted, fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.more_vert,
                      key: Key('file-options-${e.fileName}'),
                      color: p.muted,
                    ),
                  ],
                ),
              ),
            ),
        ]);
      },
    );
  }
}

/// Share / open / delete choices for a saved file.
Future<void> showFileOptions(
  BuildContext context,
  WidgetRef ref,
  ExportLogEntry entry,
) async {
  final exists = await ref.read(exportServiceProvider).fileExists(entry);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    builder:
        (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.fileName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                MutedText(
                  exists
                      ? 'Saved inside the app on this phone.'
                      : 'The file is no longer on this phone. You can remove the record.',
                ),
                const SizedBox(height: 14),
                if (exists) ...[
                  AppButton.primary(
                    'Share or open',
                    onPressed: () {
                      Navigator.of(sheet).pop();
                      shareEntry(context, ref, entry);
                    },
                  ),
                  const SizedBox(height: 10),
                ],
                AppButton(
                  exists ? 'Delete file' : 'Remove record',
                  kind: ButtonKind.danger,
                  onPressed: () async {
                    Navigator.of(sheet).pop();
                    await ref.read(exportServiceProvider).delete(entry);
                    ref.invalidate(exportHistoryProvider);
                  },
                ),
              ],
            ),
          ),
        ),
  );
}
