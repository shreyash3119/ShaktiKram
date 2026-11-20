import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/insight_status.dart' show ageText;
import '../data/health_sync_providers.dart';

/// A compact Health Connect line for the Sleep and Cardio cards: what is connected, when it last synced, and a tap to
/// connect or sync now. [kind] is `sleep` or `cardio`.
class HealthSyncTile extends ConsumerStatefulWidget {
  const HealthSyncTile({super.key, required this.kind, required this.what});

  final String kind;
  final String what;

  @override
  ConsumerState<HealthSyncTile> createState() => _HealthSyncTileState();
}

class _HealthSyncTileState extends ConsumerState<HealthSyncTile> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(healthSyncProvider.notifier).check();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = ref.watch(healthSyncProvider);
    final c = ref.read(healthSyncProvider.notifier);
    final last = ref.watch(healthLastSyncProvider(widget.kind));
    String status;
    VoidCallback? action;
    var busy = false;
    var icon = Icons.link;
    switch (s.phase) {
      case HealthSyncPhase.checking:
        status = 'Checking…';
        busy = true;
      case HealthSyncPhase.unsupported:
        status = 'Health Connect is not available on this phone. Enter ${widget.what} by hand.';
        icon = Icons.block;
      case HealthSyncPhase.notInstalled:
        status = 'Install Health Connect to import ${widget.what}';
        action = () => unawaited(c.connect());
      case HealthSyncPhase.needsAccess:
        status = 'Not connected · tap to allow reading ${widget.what}';
        action = () => unawaited(c.connect());
      case HealthSyncPhase.syncing:
        status = 'Reading ${widget.what}…';
        busy = true;
      case HealthSyncPhase.error:
        status = s.message ?? 'Could not sync · tap to retry';
        icon = Icons.refresh;
        action = () => unawaited(c.connect());
      case HealthSyncPhase.ready:
        status = last == null ? 'Connected · tap to sync' : 'Synced ${ageText(last)} · tap to sync now';
        icon = Icons.sync;
        action = () => unawaited(c.sync());
    }
    return Material(
      color: p.tile,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: InkWell(
        key: Key('health-sync-${widget.kind}'),
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.favorite, size: 20, color: s.phase == HealthSyncPhase.ready ? p.green : p.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Health Connect', style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(status, key: Key('health-sync-status-${widget.kind}'), style: TextStyle(color: p.muted, fontSize: 13)),
                  ],
                ),
              ),
              busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(icon, size: 20, color: action == null ? p.faint : p.link),
            ],
          ),
        ),
      ),
    );
  }
}
