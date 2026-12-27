import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/auth/session_controller.dart';
import 'core/notifications/notification_gateway.dart';
import 'core/routing/app_router.dart';
import 'core/security/lock_widgets.dart';
import 'core/theme/app_theme.dart';

class ShaktiKramApp extends ConsumerWidget {
  const ShaktiKramApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'ShaktiKram',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
      // The PIN / fingerprint screen covers the app while it is locked (never, unless a PIN has been set).
      builder: (context, child) => AppLockGate(child: _NotificationTapRouter(router: router, child: child ?? const SizedBox.shrink())),
    );
  }
}

/// Opens the Skills tab (and the skill, when the payload names one) when a Skills notification is tapped.
/// Waits until [SessionPhase.ready] so cold-start taps are not lost while the session check redirects to `/checking`.
class _NotificationTapRouter extends ConsumerStatefulWidget {
  const _NotificationTapRouter({required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<_NotificationTapRouter> createState() => _NotificationTapRouterState();
}

class _NotificationTapRouterState extends ConsumerState<_NotificationTapRouter> {
  @override
  void initState() {
    super.initState();
    tappedNotificationPayload.addListener(_open);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    tappedNotificationPayload.removeListener(_open);
    super.dispose();
  }

  void _open() {
    if (!mounted) return;
    final payload = tappedNotificationPayload.value;
    if (payload == null || !isSkillsNotificationPayload(payload)) return;
    if (ref.read(sessionControllerProvider).phase != SessionPhase.ready) return;
    tappedNotificationPayload.value = null;
    final key = payload.startsWith('skills:') ? payload.substring('skills:'.length) : '';
    // skill/:key is nested under /skills, so go() places SkillDetailScreen above the Skills overview for Back.
    if (key.isNotEmpty) {
      widget.router.go(AppRoutes.skillDetail(key));
    } else {
      widget.router.go(AppRoutes.skills);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SessionPhase>(
      sessionControllerProvider.select((s) => s.phase),
      (_, next) {
        if (next == SessionPhase.ready) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _open());
        }
      },
    );
    return widget.child;
  }
}
