import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/auth/auth_service.dart';
import 'core/auth/device_store.dart';
import 'core/auth/supabase_auth_service.dart';
import 'core/backend/backend_gateway.dart';
import 'core/backend/supabase_backend_gateway.dart';
import 'core/config/app_config.dart';
import 'core/config/server_settings.dart';
import 'core/security/biometric_gateway.dart';
import 'core/db/local_store.dart';
import 'core/db/sqflite_local_store.dart';
import 'core/notifications/background_settings.dart';
import 'core/notifications/notification_gateway.dart';
import 'core/notifications/reminder_runner.dart';
import 'core/notifications/reminder_settings.dart';
import 'core/sync/sync_runner.dart';
import 'features/auth/presentation/startup_problem_app.dart';
import 'features/intelligence/data/intelligence_composer_providers.dart'
    show intelligenceFeatureFlagsProvider, loadPersistedIntelligenceFlags;
import 'features/lifestyle/data/health_connect_step_source.dart';
import 'features/lifestyle/data/health_connect_records_source.dart';
import 'features/lifestyle/data/health_import_marks.dart';
import 'features/lifestyle/data/health_records_source.dart';
import 'features/lifestyle/data/step_source.dart';
import 'features/lifestyle/presentation/step_import_runner.dart';
import 'features/skills/data/skills_runner.dart';
import 'features/training/data/workout_notification.dart';
import 'features/training/presentation/workout_notification_runner.dart';

const _launchColor = Color(0xFF0B111D);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final problem = AppConfig.problem;
  if (problem != null) {
    runApp(StartupProblemApp(title: 'App is not configured', message: problem));
    return;
  }
  // The set-up below runs while a plain background of the launch colour is on screen. There is no launch picture and
  // no fixed wait: the app appears as soon as the set-up has really finished.
  runApp(const _Launch());
}

/// Runs the set-up, then starts the app. Nothing is drawn over the app and nothing waits for a timer: the router shows
/// Home (or sign-in) as soon as the session check, which reads only what is stored on the phone, has answered.
class _Launch extends StatefulWidget {
  const _Launch();

  @override
  State<_Launch> createState() => _LaunchState();
}

class _LaunchState extends State<_Launch> {
  List<Override>? _overrides;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      // The three set-up steps do not depend on each other, so they run together. Each does what it did before.
      final prefs = await SharedPreferences.getInstance();
      // The owner can change the data address in Settings (for example to the laptop's Tailscale address); it is used
      // from the next start. The saved sign-in is kept under a fixed name made from the built-in address, so changing
      // the address never signs the owner out.
      final reminderStore = SharedPrefsReminderStore(prefs);
      final url = savedSupabaseUrl(reminderStore);
      final savedIntelFlags = loadPersistedIntelligenceFlags(reminderStore);
      final sessionKey = 'sb-${Uri.parse(AppConfig.supabaseUrl).host.split('.').first}-auth-token';
      final ready = await Future.wait<Object?>([
        Supabase.initialize(
          url: url,
          publishableKey: AppConfig.supabasePublishableKey,
          authOptions: FlutterAuthClientOptions(
            localStorage: SharedPreferencesLocalStorage(persistSessionKey: sessionKey),
          ),
        ),
        SqfliteLocalStore.open(),
      ]);
      final client = Supabase.instance.client;
      final localStore = ready[1] as SqfliteLocalStore;
      if (!mounted) return;
      setState(() {
        _overrides = [
          authServiceProvider.overrideWithValue(
            SupabaseAuthService(client.auth),
          ),
          backendGatewayProvider.overrideWithValue(
            SupabaseBackendGateway(client),
          ),
          deviceStoreProvider.overrideWithValue(SharedPrefsDeviceStore(prefs)),
          localStoreProvider.overrideWithValue(localStore),
          reminderStoreProvider.overrideWithValue(reminderStore),
          intelligenceFeatureFlagsProvider.overrideWith(
            (ref) => savedIntelFlags,
          ),
          notificationGatewayProvider.overrideWithValue(LocalNotificationGateway()),
          backgroundSettingsProvider.overrideWithValue(MethodChannelBackgroundSettings()),
          workoutNotificationGatewayProvider.overrideWithValue(MethodChannelWorkoutNotificationGateway()),
          biometricGatewayProvider.overrideWithValue(LocalAuthBiometricGateway()),
          startedSupabaseUrlProvider.overrideWithValue(url),
          stepSourceProvider.overrideWithValue(HealthConnectStepSource()),
          healthRecordsSourceProvider.overrideWithValue(HealthConnectRecordsSource()),
          importMarksProvider.overrideWithValue(PrefsImportMarks(prefs)),
        ];
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return StartupProblemApp(title: 'The app could not start', message: '$error');
    }
    final overrides = _overrides;
    if (overrides == null) return const ColoredBox(color: _launchColor);
    return ProviderScope(
      overrides: overrides,
      child: const SyncRunner(
        child: ReminderRunner(
          child: SkillsRunner(
            child: StepImportRunner(
              child: WorkoutNotificationRunner(child: ShaktiKramApp()),
            ),
          ),
        ),
      ),
    );
  }
}
