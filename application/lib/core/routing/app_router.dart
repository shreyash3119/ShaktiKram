import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/connecting_screen.dart';
import '../../features/auth/presentation/revoked_screen.dart';
import '../../features/auth/presentation/sign_in_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/lifestyle/presentation/lifestyle_screen.dart';
import '../../features/lifestyle/presentation/steps_history_screen.dart';
import '../../features/progress/presentation/progress_screen.dart';
import '../../features/reports/presentation/backup_screen.dart';
import '../../features/reports/presentation/reports_screen.dart';
import '../../features/settings/presentation/about_licenses_page.dart';
import '../../features/settings/presentation/devices_screen.dart';
import '../../features/skills/presentation/skills_routes.dart';
import '../../features/training/presentation/workout_session_screen.dart';
import '../../features/settings/presentation/security_page.dart';
import '../../features/settings/presentation/settings_pages.dart';
import '../../features/settings/presentation/storage_page.dart';
import '../../features/settings/presentation/sync_issues_page.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/training/presentation/training_screen.dart';
import '../../features/training/presentation/workout_calendar_screen.dart';
import '../auth/session_controller.dart';
import 'app_shell.dart';
import 'branch_pager.dart';

/// Route paths in one place. Feature screens add nested routes under their own branch later.
class AppRoutes {
  AppRoutes._();
  static const home = '/home';
  static const training = '/training';
  static const trainingCalendar = '/training/calendar';
  static const skills = '/skills';
  static const skillsLibrary = '/skills/library';
  static const skillsRecommendations = '/skills/recommendations';
  static const skillsAchievements = '/skills/achievements';
  static String skillDetail(String key) => '/skills/skill/$key';
  static const progress = '/progress';
  static const lifestyle = '/lifestyle';
  static const steps = '/lifestyle/steps';
  static const reports = '/reports';
  static const settings = '/settings';
  static const devices = '/settings/devices';
  static const backup = '/settings/backup';
  static const settingsTraining = '/settings/training';
  static const settingsNotifications = '/settings/notifications';
  static const settingsAppearance = '/settings/appearance';
  static const settingsData = '/settings/data';
  static const settingsAccount = '/settings/account';
  static const settingsSecurity = '/settings/security';
  static const settingsSyncIssues = '/settings/data/issues';
  static const settingsStorage = '/settings/data/storage';
  static const settingsAbout = '/settings/about';
  static const session = '/workout'; // full screen, outside the bottom bar

  // Outside the main navigation: shown while there is no usable session.
  static const checking = '/checking';
  static const signIn = '/sign-in';
  static const connecting = '/connecting';
  static const revoked = '/revoked';

  static const gateRoutes = {checking, signIn, connecting, revoked};
}

/// Decides where the owner must be for a given session phase. Returns null to stay where they are.
String? sessionRedirect(SessionPhase phase, String location) {
  switch (phase) {
    case SessionPhase.ready:
      return AppRoutes.gateRoutes.contains(location) ? AppRoutes.home : null;
    case SessionPhase.checking:
      return location == AppRoutes.checking ? null : AppRoutes.checking;
    case SessionPhase.signedOut:
      return location == AppRoutes.signIn ? null : AppRoutes.signIn;
    case SessionPhase.connecting:
      return location == AppRoutes.connecting ? null : AppRoutes.connecting;
    case SessionPhase.revoked:
      return location == AppRoutes.revoked ? null : AppRoutes.revoked;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run the redirect whenever the session phase changes.
  final phaseChanged = ValueNotifier<int>(0);
  ref.listen<SessionPhase>(
    sessionControllerProvider.select((s) => s.phase),
    (previous, next) => phaseChanged.value++,
  );
  ref.onDispose(phaseChanged.dispose);

  final router = GoRouter(
    initialLocation: AppRoutes.home,
    refreshListenable: phaseChanged,
    redirect:
        (context, state) => sessionRedirect(
          ref.read(sessionControllerProvider).phase,
          state.matchedLocation,
        ),
    routes: [
      GoRoute(
        // Only the place the session machine waits at while it reads what is stored on the phone. It draws nothing.
        path: AppRoutes.checking,
        builder: (context, state) => const Scaffold(body: SizedBox.shrink()),
      ),
      GoRoute(
        path: AppRoutes.signIn,
        builder: (context, state) => const SignInScreen(),
      ),
      GoRoute(
        path: AppRoutes.connecting,
        builder: (context, state) => const ConnectingScreen(),
      ),
      GoRoute(
        path: AppRoutes.revoked,
        builder: (context, state) => const RevokedScreen(),
      ),
      GoRoute(
        path: AppRoutes.session,
        builder:
            (context, state) =>
                WorkoutSessionScreen(args: state.extra as WorkoutLogArgs?),
      ),
      StatefulShellRoute(
        // Like an indexed stack, but the sections can slide side by side during a swipe (see BranchPager).
        navigatorContainerBuilder:
            (context, shell, children) =>
                BranchPager(shell: shell, children: children),
        builder:
            (
              BuildContext context,
              GoRouterState state,
              StatefulNavigationShell shell,
            ) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.training,
                builder: (context, state) => const TrainingScreen(),
                routes: [
                  GoRoute(
                    path: 'calendar',
                    builder: (context, state) => const WorkoutCalendarScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.skills,
                builder: (context, state) => const SkillsScreen(),
                routes: skillsSubRoutes,
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.progress,
                builder: (context, state) => const ProgressScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.lifestyle,
                builder: (context, state) => const LifestyleScreen(),
                routes: [
                  GoRoute(
                    path: 'steps',
                    builder: (context, state) => const StepsHistoryScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.reports,
                builder:
                    (context, state) => ReportsScreen(
                      initialTab: state.uri.queryParameters['tab'],
                    ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (context, state) => const SettingsScreen(),
                routes: [
                  GoRoute(
                    path: 'devices',
                    builder: (context, state) => const DevicesScreen(),
                  ),
                  GoRoute(
                    path: 'training',
                    builder: (context, state) => const TrainingSettingsPage(),
                  ),
                  GoRoute(
                    path: 'notifications',
                    builder: (context, state) => const NotificationsPage(),
                  ),
                  GoRoute(
                    path: 'appearance',
                    builder: (context, state) => const AppearancePage(),
                  ),
                  GoRoute(
                    path: 'data',
                    builder: (context, state) => const DataSyncPage(),
                    routes: [
                      GoRoute(
                        path: 'issues',
                        builder: (context, state) => const SyncIssuesPage(),
                      ),
                      GoRoute(
                        path: 'storage',
                        builder: (context, state) => const StoragePage(),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'account',
                    builder: (context, state) => const AccountPage(),
                  ),
                  GoRoute(
                    path: 'about',
                    builder: (context, state) => const AboutLicensesPage(),
                  ),
                  GoRoute(
                    path: 'security',
                    builder: (context, state) => const SecurityPage(),
                  ),
                  GoRoute(
                    path: 'backup',
                    builder: (context, state) => const BackupScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
