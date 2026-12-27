import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/backend/report_error.dart';
import '../../../core/backend/reporting_gateway.dart'
    show BackupKind, ReportFormat, reportingConfiguredProvider;
import '../../../core/db/export_log.dart';
import '../../../core/db/local_store.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import '../../../core/widgets/controls.dart';
import '../../intelligence/data/intelligence_composer_providers.dart';
import '../../intelligence/data/intelligence_providers.dart';
import '../../intelligence/engine/common/analytic_result.dart';
import '../../intelligence/insights/intelligence_composer.dart';
import '../../intelligence/presentation/intelligence_widgets.dart';
import '../../../core/widgets/section_widgets.dart';
import '../../training/presentation/training_dialogs.dart' show ModalCard;
import '../data/export_readiness.dart';
import '../data/export_service.dart';
import '../data/intelligence_report_snapshot.dart';
import '../data/report_period.dart';
import '../data/report_repository.dart'
    show reportQueryProvider, reportRequestProvider;
import 'export_tab.dart';
import 'report_format.dart';

/// Reports: one screen to set a period and sections, check what is there, export Excel or PDF, make a backup and
/// reopen the files saved on this phone. The figures in the files are worked out by the reporting service.
class ReportsScreen extends ConsumerStatefulWidget {
  /// [initialTab] is kept so old links such as `/reports?tab=export` still open this screen.
  const ReportsScreen({super.key, this.initialTab});

  final String? initialTab;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

/// Which quick period pill is on: 0 = 7 Days, 1 = 30 Days, 2 = Quarter, 3 = Custom.
final exportPeriodPillProvider = StateProvider<int>((ref) => 1);

/// The sections ticked for the export. Workouts and Strength start on, the other two off.
final exportSectionsProvider = StateProvider<Set<ExportSection>>(
  (ref) => {ExportSection.workouts, ExportSection.strength},
);

const _periodLabels = ['7 Days', '30 Days', 'Quarter', 'Custom'];

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// The query for a quick period pill. Custom keeps whatever range is already chosen.
ReportQuery queryForPill(int pill, ReportQuery current, DateTime today) {
  switch (pill) {
    case 0:
      return ReportQuery.custom(today.subtract(const Duration(days: 6)), today);
    case 1:
      return ReportQuery.custom(today.subtract(const Duration(days: 29)), today);
    case 2:
      return ReportQuery.current(ReportKind.quarterly, today);
    default:
      return current;
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `Nov 01, 2026`.
String fieldDate(DateTime d) =>
    '${_months[d.month - 1]} ${d.day.toString().padLeft(2, '0')}, ${d.year}';

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  @override
  void initState() {
    super.initState();
    // Start on the remembered pill (30 Days the first time) instead of the old monthly default.
    Future.microtask(() {
      if (!mounted) return;
      final pill = ref.read(exportPeriodPillProvider);
      if (pill != 3) {
        ref.read(reportQueryProvider.notifier).state =
            queryForPill(pill, ref.read(reportQueryProvider), _today());
      }
    });
  }

  void _setPill(int i) {
    ref.read(exportPeriodPillProvider.notifier).state = i;
    final q = ref.read(reportQueryProvider);
    ref.read(reportQueryProvider.notifier).state = queryForPill(i, q, _today());
  }

  @override
  Widget build(BuildContext context) {
    final pill = ref.watch(exportPeriodPillProvider);
    final request = ref.watch(reportRequestProvider);
    return ScreenFrame(
      title: 'Reports',
      subtitle: 'Configure, generate, and manage data exports',
      trailing: HeaderIconButton(
        key: const Key('reports-info'),
        icon: Icons.info_outline,
        tooltip: 'About reports',
        onTap:
            () => showDialog<void>(
              context: context,
              builder: (_) => const _AboutDialog(),
            ),
      ),
      children: [
        const SizedBox(height: 14),
        PillTabs(
          labels: _periodLabels,
          index: pill,
          container: true,
          onChanged: _setPill,
        ),
        const SizedBox(height: 10),
        if (pill == 3) ...[
          _DateRangeCard(query: request.query),
          const SizedBox(height: 12),
        ],
        const _UnsyncedNotice(),
        const _ScopeCard(),
        const SizedBox(height: 12),
        _ReadinessCard(query: request.query, spanLabel: pill == 3 ? request.query.label : _periodLabels[pill]),
        const IntelligenceObservationsCard(
          screen: IntelligenceScreen.reports,
          title: 'Local Intelligence summary',
        ),
        const SizedBox(height: 12),
        _ExportCard(request: request),
        const SizedBox(height: 12),
        const _BackupCard(),
        const SizedBox(height: 12),
        const _SavedFilesCard(),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// What the files are and where they come from.
class _AboutDialog extends StatelessWidget {
  const _AboutDialog();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ModalCard(
      title: 'About reports',
      child: Text(
        'Files are made by the reporting service from your records that have synced, so changes still waiting on this phone are not included. The counts under Ready to export come from this phone.\n\nNot medical advice.',
        style: TextStyle(color: p.muted, fontSize: 16, height: 1.4),
      ),
    );
  }
}

/// Shown when changes made on this phone have not reached the server yet. Reports are worked out on the server.
class _UnsyncedNotice extends ConsumerStatefulWidget {
  const _UnsyncedNotice();

  @override
  ConsumerState<_UnsyncedNotice> createState() => _UnsyncedNoticeState();
}

class _UnsyncedNoticeState extends ConsumerState<_UnsyncedNotice> {
  bool _busy = false;

  Future<void> _syncNow() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(syncStatusProvider.notifier).syncNow(force: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final s = ref.read(syncStatusProvider);
    final left = s.pendingCount + s.issueCount;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          left == 0
              ? 'Everything is synced.'
              : s.issueCount > 0
              ? 'Synced what the server accepts. ${s.issueCount} change${s.issueCount == 1 ? '' : 's'} need attention in Sync issues.'
              : '$left change${left == 1 ? '' : 's'} still waiting. Check the connection and try again.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(syncStatusProvider.select((s) => s.pendingCount));
    // Refused and conflicting changes are not in pending (held ones are), so the two never overlap.
    final refused = ref.watch(syncStatusProvider.select((s) => s.issueCount));
    if (pending == 0 && refused == 0) return const SizedBox.shrink();
    final p = context.pal;
    String n(int c, String one, String many) => '$c ${c == 1 ? one : many}';
    final parts = [
      if (pending > 0) '${n(pending, 'change', 'changes')} not synced yet',
      if (refused > 0) '${n(refused, 'change', 'changes')} the server did not accept',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'On this phone: ${parts.join(' and ')}',
              style: TextStyle(
                color: p.amber,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            const MutedText(
              'Reports and server exports are calculated on the server, so they do not include these changes.',
              size: 13,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    _busy ? 'Syncing…' : 'Sync now',
                    key: const Key('reports-sync-now'),
                    height: 44,
                    onPressed: _syncNow,
                  ),
                ),
                if (refused > 0) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppButton(
                      'Sync issues',
                      key: const Key('reports-sync-issues'),
                      height: 44,
                      onPressed: () => context.push(AppRoutes.settingsSyncIssues),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Widget _label(BuildContext context, String text) => Text(
  text.toUpperCase(),
  style: TextStyle(
    color: context.pal.muted,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.8,
  ),
);

/// From / To fields and quick range chips. Shown only while Custom is on.
class _DateRangeCard extends ConsumerWidget {
  const _DateRangeCard({required this.query});

  final ReportQuery query;

  Future<void> _pick(BuildContext context, WidgetRef ref, bool from) async {
    final r = query.range ?? (_today().subtract(const Duration(days: 29)), _today());
    final initial = from ? r.$1 : r.$2;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
    );
    if (picked == null) return;
    final a = from ? picked : r.$1;
    final b = from ? r.$2 : picked;
    ref.read(reportQueryProvider.notifier).state =
        a.isAfter(b) ? ReportQuery.custom(picked, picked) : ReportQuery.custom(a, b);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final r = query.range;
    final now = _today();
    final qNow = ReportQuery.current(ReportKind.quarterly, now);
    final chips = <(String, ReportQuery)>[
      ('This Month', ReportQuery.monthly(now.year, now.month)),
      ('Last Month', ReportQuery.monthly(now.month == 1 ? now.year - 1 : now.year, now.month == 1 ? 12 : now.month - 1)),
      ('Q${qNow.quarter} ${qNow.year}', qNow),
      ('All Time', const ReportQuery.complete()),
    ];
    Widget field(String label, String value, VoidCallback onTap, Key key) => Expanded(
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: p.tile,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
    final problem = query.validate();
    return AppCard(
      key: const Key('date-range-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              field('From', r == null ? 'All records' : fieldDate(r.$1), () => _pick(context, ref, true), const Key('range-from')),
              const SizedBox(width: 10),
              field('To', r == null ? 'All records' : fieldDate(r.$2), () => _pick(context, ref, false), const Key('range-to')),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in chips)
                InkWell(
                  key: Key('chip-${c.$1}'),
                  onTap: () => ref.read(reportQueryProvider.notifier).state = c.$2,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      border: Border.all(color: p.divider),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(c.$1, style: TextStyle(color: p.text, fontSize: 13)),
                  ),
                ),
            ],
          ),
          if (problem != null) ...[
            const SizedBox(height: 10),
            Text(problem, style: TextStyle(color: p.amber, fontSize: 13)),
          ],
        ],
      ),
    );
  }
}

/// Included sections with Select All / Reset.
class _ScopeCard extends ConsumerWidget {
  const _ScopeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final on = ref.watch(exportSectionsProvider);
    final all = on.length == ExportSection.values.length;
    void set(Set<ExportSection> v) => ref.read(exportSectionsProvider.notifier).state = v;
    return AppCard(
      key: const Key('scope-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Included sections',
                  style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              LinkText(
                all ? 'Reset' : 'Select all',
                key: const Key('scope-toggle-all'),
                onTap: () => set(
                  all
                      ? {ExportSection.workouts, ExportSection.strength}
                      : {...ExportSection.values},
                ),
              ),
            ],
          ),
          for (final s in ExportSection.values)
            ToggleRow(
              key: Key('scope-${s.wire}'),
              title: s.title,
              subtitle: s.subtitle,
              value: on.contains(s),
              onChanged: (v) => set(v ? {...on, s} : ({...on}..remove(s))),
            ),
        ],
      ),
    );
  }
}

/// Pre-export check: one line per ticked section with what the phone has for the period.
class _ReadinessCard extends ConsumerWidget {
  const _ReadinessCard({required this.query, required this.spanLabel});

  final ReportQuery query;
  final String spanLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final on = ref.watch(exportSectionsProvider);
    final counts = ref.watch(exportCountsProvider(query));
    final ok = query.validate() == null;
    return AppCard(
      key: const Key('readiness-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Ready to export',
                  style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: p.tile, borderRadius: BorderRadius.circular(999)),
                child: Text(spanLabel, style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (on.isEmpty)
            const MutedText('Pick at least one section above.')
          else if (!ok)
            MutedText(query.validate()!)
          else
            counts.when(
              loading: () => const MutedText('Checking this phone…'),
              error: (e, _) => MutedText('Could not count records: $e'),
              data: (c) => Column(
                children: [
                  for (final s in ExportSection.values)
                    if (on.contains(s))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          key: Key('ready-${s.wire}'),
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: c.forSection(s) > 0 ? p.green : null,
                                border: c.forSection(s) > 0 ? null : Border.all(color: p.faint, width: 1.5),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(s.title.split(' &').first, style: TextStyle(color: p.text, fontSize: 15)),
                            const Spacer(),
                            Flexible(
                              child: Text(
                                c.describe(s) ?? 'No records in this period',
                                textAlign: TextAlign.end,
                                style: TextStyle(color: p.muted, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Format choice and the Download button.
class _ExportCard extends ConsumerStatefulWidget {
  const _ExportCard({required this.request});

  final ReportRequest request;

  @override
  ConsumerState<_ExportCard> createState() => _ExportCardState();
}

class _ExportCardState extends ConsumerState<_ExportCard> {
  ReportFormat _format = ReportFormat.xlsx;
  bool _includeIntelligence = false;
  bool _busy = false;
  double? _progress;
  String? _error;
  ExportLogEntry? _done;

  Future<Map<String, dynamic>?> _buildSnapshotIfRequested() async {
    if (!_includeIntelligence) return null;
    final flags = ref.read(intelligenceFeatureFlagsProvider);
    final range = widget.request.query.range;
    if (range == null) {
      throw const ReportError(
        ReportErrorKind.invalidRequest,
        'Choose a bounded report period to include an Intelligence snapshot.',
      );
    }
    final nowUtc = DateTime.now().toUtc();
    // End of the selected local day converted to UTC (avoids overshooting into next local day in UTC+ zones).
    final endLocalUtc = DateTime(range.$2.year, range.$2.month, range.$2.day, 23, 59, 59).toUtc();
    final asOfUtc = endLocalUtc.isAfter(nowUtc) ? nowUtc : endLocalUtc;
    final config = await ref.read(intelligenceConfigProvider.future);
    final collected = <AnalyticResult>[];
    if (flags.anyEnabledForModel('m2')) {
      collected.addAll(await ref.read(intelligenceM2ResultsProvider(asOfUtc).future));
    }
    if (flags.anyEnabledForModel('m3')) {
      collected.addAll(await ref.read(intelligenceM3ResultsProvider(asOfUtc).future));
    }
    if (flags.anyEnabledForModel('m4')) {
      collected.addAll(await ref.read(intelligenceM4ResultsProvider(asOfUtc).future));
    }
    final sync = ref.read(syncStatusProvider);
    final lastFull = await ref.read(localStoreProvider).lastFullSyncAt();
    final snapshot = buildIntelligenceReportSnapshot(
      results: collected,
      flags: flags,
      registry: config.registry,
      restrictions: config.restrictions,
      periodStart: range.$1,
      periodEnd: range.$2,
      asOfUtc: asOfUtc,
      calculatedAtUtc: nowUtc,
      pendingChanges: sync.pendingCount,
      lastFullSyncUtc: lastFull,
      syncIncomplete: sync.pendingCount > 0 || sync.issueCount > 0,
    );
    if (snapshot == null) {
      throw const ReportError(
        ReportErrorKind.invalidRequest,
        'No permitted Intelligence outputs are currently eligible for export.',
      );
    }
    return snapshot;
  }

  Future<void> _export(Set<ExportSection> sections) async {
    setState(() {
      _busy = true;
      _progress = null;
      _error = null;
      _done = null;
    });
    try {
      final snapshot = await _buildSnapshotIfRequested();
      final entry = await ref
          .read(exportServiceProvider)
          .exportReport(
            widget.request,
            _format,
            sections: {for (final s in sections) s.wire},
            intelligenceSnapshot: snapshot,
            onProgress: (got, total) {
              if (mounted && total != null && total > 0) {
                setState(() => _progress = got / total);
              }
            },
          );
      ref.invalidate(exportHistoryProvider);
      if (mounted) setState(() => _done = entry);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final sections = ref.watch(exportSectionsProvider);
    final configured = ref.watch(reportingConfiguredProvider);
    final counts = ref.watch(exportCountsProvider(widget.request.query)).valueOrNull;
    final problem = widget.request.query.validate();
    final empty = counts != null &&
        sections.isNotEmpty &&
        sections.every((s) => counts.forSection(s) == 0);
    final blocked = !configured || problem != null || sections.isEmpty || empty;
    final why = !configured
        ? 'Exports need the reporting service. This build has no REPORT_API_URL.'
        : problem ?? (sections.isEmpty ? 'Pick at least one section.' : (empty ? 'Nothing to export for these sections in this period.' : null));
    final ext = _format == ReportFormat.xlsx ? '.xlsx' : '.pdf';

    Widget option(ReportFormat f, String title, String sub, Key key) {
      final on = _format == f;
      return Expanded(
        child: InkWell(
          key: key,
          onTap: _busy ? null : () => setState(() => _format = f),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: on ? p.primary.withValues(alpha: 0.18) : p.tile,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? p.primary : Colors.transparent),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
        ),
      );
    }

    return AppCard(
      key: const Key('export-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(context, 'Export format'),
          const SizedBox(height: 10),
          Row(
            children: [
              option(ReportFormat.xlsx, 'Excel (.xlsx)', 'Raw tables & multi-sheet data', const Key('format-xlsx')),
              const SizedBox(width: 10),
              option(ReportFormat.pdf, 'PDF Document', 'Formatted summary report', const Key('format-pdf')),
            ],
          ),
          Builder(
            builder: (context) {
              final flags = ref.watch(intelligenceFeatureFlagsProvider);
              final anyOn =
                  flags.anyEnabledForModel('m1') ||
                  flags.anyEnabledForModel('m2') ||
                  flags.anyEnabledForModel('m3') ||
                  flags.anyEnabledForModel('m4');
              if (!anyOn) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: ToggleRow(
                  key: const Key('include-intelligence-snapshot'),
                  title: 'Include Intelligence snapshot',
                  subtitle: 'Client-calculated outputs (requires POST support)',
                  value: _includeIntelligence,
                  onChanged: (v) => setState(() => _includeIntelligence = v),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          if (_busy) ...[
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 6),
            MutedText(
              counts != null && counts.sessions > 0 && sections.contains(ExportSection.workouts)
                  ? 'Compiling ${counts.sessions} ${counts.sessions == 1 ? 'workout' : 'workouts'}… large periods can take a minute.'
                  : 'Compiling your report… large periods can take a minute.',
              size: 13,
            ),
          ] else
            AppButton.primary(
              'Download Report ($ext)',
              key: const Key('download-report'),
              height: 48,
              onPressed: blocked ? null : () => _export(sections),
            ),
          if (!_busy && why != null) ...[
            const SizedBox(height: 8),
            MutedText(why, size: 13),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, key: const Key('export-error'), style: TextStyle(color: p.red, fontSize: 14)),
          ],
          if (_done != null) ...[
            const SizedBox(height: 10),
            RowList([
              RowItem(
                key: const Key('export-done'),
                title: 'Saved ${_done!.fileName}',
                subtitle: fmtBytes(_done!.sizeBytes),
                trailing: 'Share',
                onTap: () => shareEntry(context, ref, _done!),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Full app backup: Create Backup downloads the full ZIP; Restore File opens the backup check.
class _BackupCard extends ConsumerStatefulWidget {
  const _BackupCard();

  @override
  ConsumerState<_BackupCard> createState() => _BackupCardState();
}

class _BackupCardState extends ConsumerState<_BackupCard> {
  bool _busy = false;
  double? _progress;
  String? _error;
  ExportLogEntry? _done;

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _progress = null;
      _error = null;
      _done = null;
    });
    try {
      final entry = await ref.read(exportServiceProvider).exportBackup(
        BackupKind.fullZip,
        onProgress: (got, total) {
          if (mounted && total != null && total > 0) setState(() => _progress = got / total);
        },
      );
      ref.invalidate(exportHistoryProvider);
      if (mounted) setState(() => _done = entry);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final configured = ref.watch(reportingConfiguredProvider);
    return AppCard(
      key: const Key('backup-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Full app backup', style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text('Save or restore complete local database', style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  _busy ? 'Creating…' : 'Create Backup',
                  key: const Key('create-backup'),
                  height: 46,
                  onPressed: _busy || !configured ? null : _create,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  'Restore File',
                  key: const Key('restore-file'),
                  height: 46,
                  onPressed: () => context.push(AppRoutes.backup),
                ),
              ),
            ],
          ),
          if (_busy) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: _progress),
          ],
          if (!configured) ...[
            const SizedBox(height: 8),
            const MutedText('Backups need the reporting service. This build has no REPORT_API_URL.', size: 13),
          ] else ...[
            const SizedBox(height: 8),
            const MutedText(
              'Restore File checks a backup. The app cannot restore it; that is done on a computer (see the check screen).',
              size: 13,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, key: const Key('backup-error'), style: TextStyle(color: p.red, fontSize: 14)),
          ],
          if (_done != null) ...[
            const SizedBox(height: 8),
            RowList([
              RowItem(
                key: const Key('backup-done'),
                title: 'Saved ${_done!.fileName}',
                subtitle: fmtBytes(_done!.sizeBytes),
                trailing: 'Share',
                onTap: () => shareEntry(context, ref, _done!),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Everything saved on this phone (reports, backups, data exports): type pill, name, date and size, Share | Open.
class _SavedFilesCard extends ConsumerWidget {
  const _SavedFilesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final files = ref.watch(exportHistoryProvider).valueOrNull ?? const <ExportLogEntry>[];
    Color tint(ExportKind k) => switch (k) {
      ExportKind.reportXlsx => p.green,
      ExportKind.reportPdf => p.link,
      _ => p.muted,
    };
    return AppCard(
      key: const Key('saved-files-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Saved on this phone', style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w600))),
              Text('${files.length} ${files.length == 1 ? 'file' : 'files'}', style: TextStyle(color: p.muted, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 8),
          if (files.isEmpty)
            const MutedText('No files saved yet.')
          else
            for (final e in files)
              InkWell(
                key: Key('saved-${e.fileName}'),
                onLongPress: () => showFileOptions(context, ref, e),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: tint(e.kind).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          exportBadge(e.kind) == 'XLS' ? 'XLSX' : exportBadge(e.kind),
                          style: TextStyle(color: tint(e.kind), fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w600)),
                            Text('${fieldDate(e.createdAt.toLocal())} · ${fmtBytes(e.sizeBytes)}', style: TextStyle(color: p.muted, fontSize: 12)),
                          ],
                        ),
                      ),
                      LinkText('Share', onTap: () => shareEntry(context, ref, e)),
                      const SizedBox(width: 12),
                      LinkText('Open', onTap: () => shareEntry(context, ref, e)),
                    ],
                  ),
                ),
              ),
          if (files.isNotEmpty) ...[
            const SizedBox(height: 4),
            const MutedText('Open uses the phone\'s share sheet. Press and hold a file to delete it.', size: 12),
          ],
        ],
      ),
    );
  }
}
