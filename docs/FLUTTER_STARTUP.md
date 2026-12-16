# Startup (P8: no custom splash, no artificial delay)

Not compiled or run here (no Flutter SDK, no device). Measure on a release build (see the end).

## What the launch is now
1. Android's own launch window: a plain navy (`#0B111D`) background. On Android 12 and newer the system always shows its own
   launch screen first; it is configured as navy with a fully transparent icon (`splash_blank.xml`), which is the least Android allows.
2. `main()` runs the set-up that has to happen: `AppConfig` check, then `Supabase.initialize`, `SharedPreferences` and
   `SqfliteLocalStore.open` together (`Future.wait`). While that runs, a plain navy `ColoredBox` is on screen: no picture, text or spinner.
3. The app starts. The session controller reads only the device store (no network when a session and registration are stored)
   and the router moves to Home, sign-in, connecting or revoked as soon as it has answered.
4. Sync, reminders and the Health Connect import start after that, as before.

## What was removed
- The full-screen launch picture (`LaunchPicture`) and the cover that held it over the app (`_LaunchCover`), including its 3-second safety timer.
- `splash_screen.dart`; the gate route is now `AppRoutes.checking` (`/checking`) and draws nothing.
- `branding/splash_img.png`, `branding/splash_img_android12.png`, `branding/README.md`, `tools/prepare_splash.py` and the generated
  `splash.png` / `android12splash.png` in every `drawable-*` folder; the `splash_img` entry under `assets:`.
- The `flutter_native_splash` dev dependency and its config. `flutter_launcher_icons` and the app logo are unchanged.
  Run `flutter pub get` so `pubspec.lock` drops the package.

## What is kept (essential)
- Config check (`AppConfig.problem`) and the start-up error screen (`StartupProblemApp`).
- Supabase, local database and preferences set-up; the session check and device registration rules; the router's redirects.
- The app lock (`AppLockGate` in `app.dart` wraps every screen, so a PIN / fingerprint lock still covers the app from the first frame).
- Android `LaunchTheme` and `NormalTheme` (solid background, no white flash).

## Behaviour to expect
- Cold start goes native window -> navy -> Home. For a frame or two between the set-up finishing and the router's redirect the
  app draws its plain background; nothing is drawn on top of it and nothing waits for a timer.
- If the session check were ever slow, the app now shows the empty background instead of the picture; nothing was added to
  hide it. The check itself is local, so it should not be.

## Not changed
Database, schema, sync, backend, providers, every screen and theme, `sessionRedirect` rules (only the route's name changed).

## Measure (before and after, same phone, release build)
- Time to first frame: `flutter run --release --trace-startup --profile` then `timeToFirstFrameMicros` in `build/start_up_info.json`.
- Cold start: `adb shell am force-stop <package>` then `adb shell am start -W -n <package>/.MainActivity` (`TotalTime`, `WaitTime`).
- Size: `flutter build apk --release --split-per-abi --analyze-size`; the removed picture alone was about 455 KB.

## What could still be slow (not touched)
`Supabase.initialize` restores the stored session and may try to refresh an expired token over the network. Measure that first
if startup is still slow.
