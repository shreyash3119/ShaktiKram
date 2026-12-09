import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/backend/backend_error.dart';
import '../../../core/backend/backend_gateway.dart';
import '../../../core/db/local_store.dart';
import '../../../core/db/store_logic.dart';
import '../../../core/db/sync_models.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cards.dart';
import 'settings_common.dart';

/// Changes that were refused, lost a conflict, or are held back behind one. Read only until the owner picks an action.
final syncIssuesProvider = FutureProvider<({List<OutboxOp> issues, List<OutboxOp> held, IssueCounts counts})>((ref) async {
  ref.watch(dataRevisionProvider);
  ref.watch(syncStatusProvider);
  final store = ref.read(localStoreProvider);
  return (issues: await store.issues(), held: await store.heldOps(), counts: await store.issueCounts());
});

String _title(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).replaceAll('_', ' ')}';

String _actionText(String a) => switch (a) {
  'upsert' => 'Save',
  'delete' => 'Delete',
  'new_version' => 'New version',
  _ => a,
};

String _stateText(OutboxOp o) => o.state == OpState.conflict ? 'Conflict' : 'Refused';

String _pretty(Object? v) => const JsonEncoder.withIndent('  ').convert(v);

class SyncIssuesPage extends ConsumerWidget {
  const SyncIssuesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final data = ref.watch(syncIssuesProvider).valueOrNull;
    final counts = data?.counts ?? const IssueCounts();
    return SettingsPage(
      title: 'Sync issues',
      subtitle: 'Changes that need your attention',
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: StatBlock('${counts.pending}', 'Waiting', size: 26)),
                  Expanded(child: StatBlock('${counts.held}', 'Held back', size: 26)),
                  Expanded(child: StatBlock('${counts.rejected}', 'Refused', size: 26)),
                  Expanded(child: StatBlock('${counts.conflict}', 'Conflicts', size: 26)),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                counts.issues == 0
                    ? 'Nothing needs your attention. Your data is safe on this phone.'
                    : 'Your data is still on this phone. Nothing here is deleted unless you choose to discard it.',
                key: const Key('issues-summary'),
                style: TextStyle(color: p.muted, fontSize: 15, height: 1.35),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const Key('issues-copy'),
                    onPressed: data == null ? null : () => _copyDetails(context, ref, data.issues),
                    child: const Text('Copy details'),
                  ),
                  OutlinedButton(
                    key: const Key('issues-backup'),
                    onPressed: () => _backup(context, ref),
                    child: const Text('Save a copy of the phone database'),
                  ),
                ],
              ),
            ],
          ),
        ),
        for (final o in data?.issues ?? const <OutboxOp>[]) _IssueCard(o),
        if ((data?.held ?? const <OutboxOp>[]).isNotEmpty)
          AppCard(
            child: Text(
              '${data!.held.length} later change${data.held.length == 1 ? ' is' : 's are'} held back until the issue above is settled. '
              'Nothing is lost; they will be sent afterwards.',
              key: const Key('issues-held'),
              style: TextStyle(color: p.muted, fontSize: 15, height: 1.35),
            ),
          ),
      ],
    );
  }

  Future<void> _copyDetails(BuildContext context, WidgetRef ref, List<OutboxOp> issues) async {
    final store = ref.read(localStoreProvider);
    final out = <Map<String, dynamic>>[];
    for (final o in issues) {
      final d = await store.issueDetail(o.opId);
      out.add({
        'op_id': o.opId,
        'seq': o.seq,
        'entity': o.entity,
        'action': o.action,
        'record_id': o.recordId,
        'state': o.state.name,
        'attempts': o.attempts,
        'error_code': o.errorCode,
        'message': o.message,
        'base_rev': o.baseRev,
        'created': o.clientUpdatedAt.toUtc().toIso8601String(),
        'replaces_op_id': o.replacesOpId,
        'payload': o.payload,
        'local_record_on_phone': d?.local != null,
        'server_copy_cached': d?.cachedServer != null,
        'server_copy_rev': d?.cachedServerRev,
        'held_changes': d?.laterOps.length,
        'missing_links': d?.missingRefs,
      });
    }
    await Clipboard.setData(ClipboardData(text: _pretty(out)));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied. It holds no sign-in or keys.')));
    }
  }

  Future<void> _backup(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await ref.read(localStoreProvider).backupDatabase();
      if (path == null) {
        messenger.showSnackBar(const SnackBar(content: Text('This build cannot save a database copy.')));
        return;
      }
      await Share.shareXFiles([XFile(path)], text: 'ShaktiKram phone database copy');
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not save the copy. Nothing was changed.')));
    }
  }
}

class _IssueCard extends ConsumerWidget {
  const _IssueCard(this.op);
  final OutboxOp op;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    return AppCard(
      child: InkWell(
        key: Key('issue-${op.opId}'),
        onTap: () => showIssueDetail(context, op.opId),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_title(op.entity)} · ${_actionText(op.action)}',
                    style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(_stateText(op), style: TextStyle(color: p.amber, fontSize: 14, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 4),
            Text(dateTimeText(op.clientUpdatedAt.toLocal()), style: TextStyle(color: p.muted, fontSize: 14)),
            const SizedBox(height: 8),
            Text(issueExplanation(op), style: TextStyle(color: p.text, fontSize: 15, height: 1.35)),
            if (op.message != null) ...[
              const SizedBox(height: 4),
              Text('Server said: ${op.message}', style: TextStyle(color: p.muted, fontSize: 14, height: 1.35)),
            ],
            const SizedBox(height: 6),
            Text('Tap for details and options', style: TextStyle(color: p.link, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

Future<void> showIssueDetail(BuildContext context, String opId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (context, controller) => _IssueDetail(opId, controller),
    ),
  );
}

class _IssueDetail extends ConsumerStatefulWidget {
  const _IssueDetail(this.opId, this.controller);
  final String opId;
  final ScrollController controller;

  @override
  ConsumerState<_IssueDetail> createState() => _IssueDetailState();
}

class _IssueDetailState extends ConsumerState<_IssueDetail> {
  IssueDetail? _detail;
  bool _loaded = false;
  String? _message;
  bool _busy = false;
  Map<String, dynamic>? _live;
  String? _liveNote;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await ref.read(localStoreProvider).issueDetail(widget.opId);
    if (mounted){ setState(() {
      _detail = d;
      _loaded = true;
    });}
  }

  Future<void> _checkServer() async {
    final op = _detail!.op;
    if (op.recordId == null) return;
    setState(() => _liveNote = 'Checking…');
    try {
      final rows = await ref.read(backendGatewayProvider).readView(op.entity, equals: {'id': op.recordId!}, limit: 1);
      if (!mounted) return;
      setState(() {
        _live = rows.isEmpty ? null : rows.first;
        _liveNote = rows.isEmpty ? 'Live from the server just now: it has no record with this id.' : 'Live from the server just now.';
      });
    } on BackendError catch (e) {
      if (mounted) setState(() => _liveNote = e.isUnreachable ? 'Cannot reach the server right now.' : e.userMessage);
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
      ref.read(syncStatusProvider.notifier).refresh();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } on StateError catch (e) {
      if (mounted){ setState(() {
        _busy = false;
        _message = e.message;
      });}
    }
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(key: const Key('issue-confirm'), onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _retry({Map<String, dynamic>? payload}) async {
    final store = ref.read(localStoreProvider);
    await _run(() async {
      await store.resubmitIssue(widget.opId, payload: payload);
      ref.read(syncStatusProvider.notifier).syncNow(force: true);
    }, 'Queued again as a new change. It will send on the next sync.');
  }

  Future<void> _editAndRetry() async {
    final op = _detail!.op;
    final edited = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _PayloadEditor(op.payload));
    if (edited != null) await _retry(payload: edited);
  }

  Future<void> _discard(String resolution) async {
    final d = _detail!;
    final onServer = d.cachedServer != null;
    final later = d.laterOps.where((o) => o.recordId == d.op.recordId).length;
    final lines = <String>[
      onServer
          ? 'This record goes back to the server’s version. The values you entered here are not sent.'
          : 'The server never accepted this record. It will be removed from this phone. The values you entered are not sent.',
      if (later > 0) '$later later change${later == 1 ? '' : 's'} to this record waiting behind it will be dropped too.',
      'The details stay on this phone as history, but this cannot be undone from the app.',
    ];
    final ok = await _confirm(resolution == 'server_version' ? 'Keep the server version?' : 'Discard this change?', lines.join('\n\n'), resolution == 'server_version' ? 'Keep server version' : 'Discard');
    if (!ok) return;
    await _run(() => ref.read(localStoreProvider).discardIssue(widget.opId, resolution: resolution), 'Settled.');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    final d = _detail;
    if (d == null) return const Center(child: Text('This issue no longer exists.'));
    final op = d.op;
    final serverKnown = d.cachedServer != null;
    final actions = issueActions(op, serverCopyKnown: serverKnown);
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(t, style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w800)),
    );
    Widget mono(String t) => SelectableText(t, style: TextStyle(color: p.muted, fontSize: 13, fontFamily: 'monospace', height: 1.35));
    final shown = _live ?? d.cachedServer;
    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Text('${_title(op.entity)} · ${_actionText(op.action)}', style: TextStyle(color: p.text, fontSize: 21, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(issueExplanation(op), key: const Key('detail-explanation'), style: TextStyle(color: p.text, fontSize: 15, height: 1.35)),
        if (op.message != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Server said: ${op.message}', style: TextStyle(color: p.muted, fontSize: 14))),
        label('Where the data is'),
        Text(
          [
            d.local != null ? 'On this phone: yes (shown in the app).' : 'On this phone: not shown in the app (older versions removed it). The original values are kept below.',
            serverKnown ? 'Server copy from the last pull (saved on this phone, revision ${d.cachedServerRev}).' : 'Server copy from the last pull: none.',
            if (d.laterOps.isNotEmpty) '${d.laterOps.length} later change${d.laterOps.length == 1 ? '' : 's'} held back behind this.',
            if (d.missingRefs.isNotEmpty) '${d.missingRefs.length} linked record${d.missingRefs.length == 1 ? ' is' : 's are'} not on the server yet.',
          ].join('\n'),
          style: TextStyle(color: p.muted, fontSize: 14, height: 1.4),
        ),
        const SizedBox(height: 8),
        OutlinedButton(key: const Key('detail-check-server'), onPressed: op.recordId == null ? null : _checkServer, child: const Text('Check the server now')),
        if (_liveNote != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_liveNote!, style: TextStyle(color: p.muted, fontSize: 13))),
        label('Your values and the server’s'),
        _Compare(local: d.local ?? op.payload, server: shown, serverLabel: _live != null ? 'Server (live)' : 'Server (saved)'),
        label('Recovery'),
        if (_message != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_message!, key: const Key('detail-message'), style: TextStyle(color: p.red, fontSize: 14))),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (actions.contains(IssueAction.resubmit))
              FilledButton(key: const Key('act-resubmit'), onPressed: _busy ? null : () => _retry(), child: Text(issueKind(op) == IssueKind.conflict ? 'Keep my version' : 'Retry')),
            if (actions.contains(IssueAction.resubmitEdited))
              OutlinedButton(key: const Key('act-edit'), onPressed: _busy ? null : _editAndRetry, child: const Text('Correct and retry')),
            if (actions.contains(IssueAction.keepServer))
              OutlinedButton(key: const Key('act-server'), onPressed: _busy ? null : () => _discard('server_version'), child: const Text('Keep server version')),
            if (actions.contains(IssueAction.discard))
              TextButton(key: const Key('act-discard'), onPressed: _busy ? null : () => _discard('discarded'), child: Text('Discard', style: TextStyle(color: p.red))),
          ],
        ),
        label('Technical details'),
        ExpansionTile(
          key: const Key('detail-technical'),
          tilePadding: EdgeInsets.zero,
          title: Text('Show', style: TextStyle(color: p.link, fontSize: 14)),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: mono(
                'operation: ${op.opId}\nsequence: ${op.seq}\nrecord: ${op.recordId}\nstate: ${op.state.name}\nerror code: ${op.errorCode}\n'
                'attempts: ${op.attempts}\nbase revision: ${op.baseRev}\ncreated: ${op.clientUpdatedAt.toUtc().toIso8601String()}\n'
                'replaces: ${op.replacesOpId}\n\noriginal payload:\n${_pretty(op.payload)}',
              ),
            ),
            for (final h in d.history) mono('\nearlier attempt ${h.opId}: ${h.state.name} ${h.errorCode ?? ''} ${h.message ?? ''}'),
          ],
        ),
      ],
    );
  }
}

class _Compare extends StatelessWidget {
  const _Compare({required this.local, required this.server, required this.serverLabel});
  final Map<String, dynamic> local;
  final Map<String, dynamic>? server;
  final String serverLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final keys = {...local.keys, ...?server?.keys}.where((k) => !const {'rev', 'created_at', 'updated_at', 'device_id'}.contains(k)).toList()..sort();
    if (server == null) {
      return Text('The server has no copy to compare with.', style: TextStyle(color: p.muted, fontSize: 14));
    }
    final rows = <Widget>[];
    for (final k in keys) {
      final a = local[k];
      final b = server![k];
      if ('$a' == '$b') continue;
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: Text(k, style: TextStyle(color: p.muted, fontSize: 13))),
            Expanded(flex: 4, child: Text('$a', style: TextStyle(color: p.text, fontSize: 13))),
            Expanded(flex: 4, child: Text('$b', style: TextStyle(color: p.link, fontSize: 13))),
          ],
        ),
      ));
    }
    if (rows.isEmpty) return Text('No differences in the values shown.', style: TextStyle(color: p.muted, fontSize: 14));
    return Column(
      children: [
        Row(children: [
          const Expanded(flex: 3, child: SizedBox()),
          Expanded(flex: 4, child: Text('Yours', style: TextStyle(color: p.text, fontSize: 13, fontWeight: FontWeight.w700))),
          Expanded(flex: 4, child: Text(serverLabel, style: TextStyle(color: p.link, fontSize: 13, fontWeight: FontWeight.w700))),
        ]),
        ...rows,
      ],
    );
  }
}

/// Edit the existing values of a refused change. Only fields the change already has; each keeps its kind.
class _PayloadEditor extends StatefulWidget {
  const _PayloadEditor(this.payload);
  final Map<String, dynamic> payload;

  @override
  State<_PayloadEditor> createState() => _PayloadEditorState();
}

class _PayloadEditorState extends State<_PayloadEditor> {
  late final Map<String, TextEditingController> _c = {
    for (final e in widget.payload.entries)
      if (e.value is String || e.value is num || e.value is bool) e.key: TextEditingController(text: '${e.value}'),
  };
  String? _error;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    final out = Map<String, dynamic>.from(widget.payload);
    for (final e in _c.entries) {
      final old = widget.payload[e.key];
      final text = e.value.text.trim();
      if (old is num) {
        final n = num.tryParse(text);
        if (n == null) {
          setState(() => _error = '"${e.key}" must be a number.');
          return;
        }
        out[e.key] = old is int && n == n.roundToDouble() ? n.toInt() : n;
      } else if (old is bool) {
        if (text != 'true' && text != 'false') {
          setState(() => _error = '"${e.key}" must be true or false.');
          return;
        }
        out[e.key] = text == 'true';
      } else {
        out[e.key] = e.value.text;
      }
    }
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Correct values'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in _c.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(key: Key('edit-${e.key}'), controller: e.value, decoration: InputDecoration(labelText: e.key)),
              ),
            if (_error != null) Text(_error!, key: const Key('edit-error'), style: TextStyle(color: context.pal.red, fontSize: 14)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(key: const Key('edit-save'), onPressed: _done, child: const Text('Retry with these')),
      ],
    );
  }
}
