# v1.0.0 release: signing key, rehearsal and measurements (P10)

Nothing here was run: this was written without a Flutter or Android SDK. The Gradle change is small but unbuilt, and the signing-rotation
commands follow Google's `apksigner` documentation and **must be rehearsed on an emulator first** (section 5).
Rule for the whole page: **never uninstall the app, clear its storage or use "Clear data" on the phone until this page says it is safe (section 8, and only with your explicit approval).**

## 1. The one real problem
The app on your phone is signed with the **debug key** (the old release build used it). Android refuses to update an app whose signature
differs ("signatures do not match", `INSTALL_FAILED_UPDATE_INCOMPATIBLE`). The usual way out is uninstalling, which deletes everything the
app keeps only on the phone:
- changes not yet synced, and sync issues kept as history;
- settings: reminders, training preferences, theme, the app-lock PIN and fingerprint choice;
- the running-workout state, the export history and the report/backup files saved inside the app, cached figures.
Synced records (workouts, sets, templates, personal records, history, check-ins) would come back from the server, but the list above would not.

So the plan uses **key rotation** (APK Signature Scheme v3): the new release APK carries a certificate lineage "debug key -> release key".
Android 9 and newer accept it as an update over the debug-signed install, **keeping all data, no uninstall**. (`minSdk` is 26; on Android 8
the old key is used and it still updates.) The release key then becomes the app's signer from then on.

## 2. Before touching anything (on the current install)
1. Sync Status: no pending changes, no sync issues. Fix or settle any first (do not discard refused changes).
2. Settings > Data & sync > Storage: note the records count. Sync Status and Training history: note a few numbers (workout count, a personal record, one template).
3. Backup > Full backup (server), then Backup > check the file. Copy that zip off the phone. Optionally also a database copy (Backup > phone database copy) and copy it off.
4. Save any report files you want to keep out of the app (they live in app storage).
5. Screenshot Settings > Notifications and Security, so settings can be compared afterwards.
6. Find the installed version: `adb shell dumpsys package com.shaktikram.shaktikram | findstr /i "versionCode versionName"`.
   The new build is `1.0.0+100` in `pubspec.yaml`: its versionCode (100) must be higher than that number. Raise the number after `+` if not.
7. Keep the application id `com.shaktikram.shaktikram` (it is not changed).

## 3. Create the release key (once) and keep it safe
```
keytool -genkeypair -v -storetype JKS -keystore C:\keys\shaktikram-release.jks -alias shaktikram -keyalg RSA -keysize 4096 -validity 10000
```
- Keep the file **outside** the project folder. Put two copies in two places (for example an encrypted drive and a password-manager attachment) and the
  passwords in a password manager. If the key is lost, an installed app can never be updated again (only reinstalled, losing phone-only data).
- Create `android/key.properties` (already git-ignored; so are `*.jks`, `*.p12`, `*.pfx`, `*.lineage`):
```
storeFile=C:\\keys\\shaktikram-release.jks
storePassword=...
keyAlias=shaktikram
keyPassword=...
```
- Never commit, paste or send the keystore, the passwords or `key.properties`. The repository has a test that fails if a signing file is tracked or a password is written into `build.gradle.kts`.
Without `key.properties` the release build stays debug-signed (as today) and Gradle prints a WARNING, so nothing changes until you opt in.

## 4. Build and make the rotated APK
```
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
That APK is signed by the release key only; on its own it is **refused** over the debug-signed install. Make the lineage and re-sign
(`apksigner` is in `%ANDROID_HOME%\build-tools\<version>\`; the debug key is `%USERPROFILE%\.android\debug.keystore`, alias `androiddebugkey`, password `android`):
```
apksigner rotate --out C:\keys\shaktikram.lineage ^
  --old-signer --ks %USERPROFILE%\.android\debug.keystore --ks-key-alias androiddebugkey --ks-pass pass:android ^
  --new-signer --ks C:\keys\shaktikram-release.jks --ks-key-alias shaktikram

apksigner sign --lineage C:\keys\shaktikram.lineage ^
  --ks %USERPROFILE%\.android\debug.keystore --ks-key-alias androiddebugkey --ks-pass pass:android ^
  --next-signer --ks C:\keys\shaktikram-release.jks --ks-key-alias shaktikram ^
  --out ShaktiKram-1.0.0-rotated.apk build\app\outputs\flutter-apk\app-release.apk

apksigner verify --verbose --print-certs ShaktiKram-1.0.0-rotated.apk
```
(Give each `--ks` its password with `--ks-pass` as asked for it, or let it prompt.) `verify` should show Scheme v3 true and both certificate digests.
Keep the lineage file with the key. For every later release repeat the `sign` step, so any phone still on the old key can also update.
**The debug key is the key of an existing install, so keep `debug.keystore` too (copy it next to the release key).** If it is lost, the lineage cannot be made.

## 5. Rehearse on an emulator or a spare phone (not the main phone)
1. Install the **current debug-signed** build, create some data, set an app-lock PIN, change a setting.
2. `adb install -r app-release.apk` (new key only): expect `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. That proves the problem is real and nothing was changed.
3. `adb install -r ShaktiKram-1.0.0-rotated.apk`: expect `Success`.
4. Open the app: the data, PIN, settings, reminders (Settings > Notifications > Reliability) are all still there; sync is clean.
5. `adb shell dumpsys package com.shaktikram.shaktikram | findstr /i "versionCode signatures"` shows 100 and the new certificate.
If step 3 or 4 fails, stop and send me the message; use section 8 instead.

## 6. Install on the phone
Only after sections 2 and 5 passed: `adb install -r ShaktiKram-1.0.0-rotated.apk` (or copy the file and open it). Never "uninstall first".
Then check, against the notes from section 2: record counts, Training history and personal records, templates, settings, app lock, reminders armed, Sync Status clean,
a workout starts and shows the ongoing notification, Backup > check still works.

## 7. When it is safe to remove anything
Not needed in this plan. Do not delete the old backup zip until you have used v1.0.0 for a while.

## 8. Fallback if rotation cannot be used (needs your explicit approval before any uninstall)
Do section 2 fully, make a second server backup and run `backend/scripts/restore_backup.py --check-only` against it on the laptop (the app never restores; restore is the
command-line script, into a clean database, which is the route the project documents). Re-enter settings by hand afterwards. Synced data returns on the first sync.
Not recommended while the rotated APK can be tried first.

## 9. Final checks and measurements
- `apksigner verify --print-certs` on the file you install; `aapt dump badging` (or the Android Studio APK Analyzer) shows package `com.shaktikram.shaktikram`, versionCode 100, versionName 1.0.0.
- No signing file is tracked: `git ls-files | findstr /i "jks keystore key.properties lineage"` prints nothing.
- APK size: `flutter build apk --release` (note the printed size); smaller per-device files: `--split-per-abi`. Breakdown: `flutter build apk --release --analyze-size`.
- Installed size: Settings > Apps > ShaktiKram > Storage (app / data / cache), and the app's own Settings > Data & sync > Storage.
- Startup: force-stop the app, then `adb shell am start -W -n com.shaktikram.shaktikram/.MainActivity` (read `TotalTime`; run 5 times, discard the first). Use the release build.
  Compare with `FLUTTER_STARTUP.md`. Profile with `flutter run --profile` only if the number looks high.

## 10. Open decisions (I changed none of these)
- `android:allowBackup` is not set in the manifest, so Android's cloud auto-backup is on by default. For a private health app you may want it off or limited; tell me and I'll change it (note it can restore an app database without the matching secure-storage keys).
- `FOREGROUND_SERVICE_SPECIAL_USE`: fine for a sideloaded APK; a Play Store release would need a written justification.
- The "Personal Fitness Manager v1.0.0" line in Settings is fixed text; it matches this version now.
