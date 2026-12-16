# P6: Ongoing workout notification (foreground service) and the background rest timer

Not compiled or run here (no Flutter or Android SDK, no device). The Kotlin in particular has never been built: expect to fix a
compile detail or two on the first build. The pure Dart logic has unit tests.

## 1. What it is
While a workout is open there is one silent, ongoing notification:
- **Running:** "Workout in progress", the open exercise, `workout name · 3 of 6 exercises · 9 sets`, a progress bar, and the
  workout clock. Actions: **Pause**, **Finish**.
- **Resting:** the clock becomes the rest countdown ("Resting"). Actions: **+15 s**, **+30 s**, **Skip rest**.
- **Paused:** "Workout paused", static clock, "Paused at 0:34:12". Actions: **Resume**, **Finish**.
- Tap the notification: **Open** the workout screen.
The clock is Android's own chronometer, so nothing in the app ticks every second. The rest-over sound and vibration are still the
existing rest alert (notification id 9101, your sound/vibration settings); this notification is separate and silent.
On a locked screen only a plain version shows (no workout or exercise names), with the same actions.
Discard is deliberately not an action: it is only possible inside the app, with its confirmation.

## 2. Foreground service type (validated)
`WorkoutService` runs only during a workout. Type `specialUse` with the required subtype property and the
`FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_SPECIAL_USE` permissions (normal permissions, no prompt).
- `health`: needs a runtime sensor/health permission to start and the service reads no sensors. Rejected.
- `shortService`: ends after about three minutes. Rejected. `dataSync`, `mediaPlayback`, `location`: do not describe this use. Rejected.
- `specialUse`: exists from Android 14 (API 34, where a type is mandatory); `compileSdk` is 36. On Android 8 to 13 the manifest type is
  accepted and not enforced. It has no time limit on Android 15. For a Play Store release it needs a written justification (the
  subtype text in the manifest is that justification); for the sideloaded v1.0.0 APK nothing is needed. Revisit in P10.
Start and stop: started by the app when the workout begins or is reopened (the app is in front, which Android requires), stopped when
the workout is finished or discarded, `START_NOT_STICKY` (never restarts itself), and a 12-hour safety stop if nothing changed.
It does no work of its own except one wake-up when a rest ends (to swap the rest actions back).
It never runs without a workout. Persisted workout state stays the source of truth: if Android kills the process the service and the
notification go with it, and reopening the app starts them again from the saved workout.

## 3. How the actions work (hybrid: B first, A as the fallback)
- **Pause, Resume, +15 s, +30 s, Skip rest** (Option B): a broadcast to the running app. No screen opens.
  - If the workout screen is open, it performs the action itself, with the same code as its buttons.
  - If not, the action is applied to the saved state by `LiveWorkoutActions`: the same writes the screen makes (the live row, the
    session's paused status and paused seconds, the rest-over alert). Each checks the saved state first, so a repeated tap creates
    no second change. The screen restores exactly that state when it opens.
- **When the app is not running** (Option A): Android does not let a background receiver open screens, so the notification is rebuilt
  with actions that open the app instead, and the app performs the action on opening and shows the workout. The notification switches
  between the two by itself (`WorkoutBridge.ready`).
- **Open / Finish** always open the app. Finish shows the usual "Confirm: finish workout?" dialog; nothing is finished by the tap.
- **App lock:** opening the app shows the lock first as always. Pause, Resume and the rest buttons work from the notification
  without opening the app (that is the point), so they are not behind the app lock; they change only the pause and the rest. The
  locked-screen version hides names. If you would rather have them require unlocking, the actions can all become "open the app" in
  one place (`WorkoutNotifier.quick`).

## 4. Files
- Kotlin: `WorkoutState`, `WorkoutNotifier` (builds and posts), `WorkoutService`, `WorkoutActionReceiver`, `WorkoutBridge` (channel
  `shaktikram/workout_notification`), `MainActivity` (attaches the bridge, passes launch actions), `res/drawable/ic_stat_workout.xml`,
  `AndroidManifest.xml` (two permissions, the service, the receiver).
- Dart: `training/data/workout_notification.dart` (state builder, gateway, screen registry), `training/data/live_workout_actions.dart`,
  `live_workout.dart` (a change signal), `training/presentation/workout_notification_runner.dart` (publishes the state and handles actions),
  small hooks in `workout_session_screen.dart` and `main.dart`.
- Tests: `test/workout_notification_test.dart`. Nothing in the database or sync changes (no migration, no new outbox operations beyond
  the ones the screen's own pause/resume already make).

## 5. Rest timer (section 6 of the brief)
Already in P2/P3: the rest end is saved and the display is end minus now. P6 adds the notification countdown and the quick actions,
which change that same saved end and re-set the one rest-over alert (so skipping, extending or restarting leaves no stale alert).
The reminder refresh from P7 never touches ids from 9000.

## 6. Known limits and decisions
- Not compiled. The Kotlin may need small fixes on the first build.
- During a rest the notification shows the rest countdown instead of the workout clock (one notification has one clock).
- Only three actions fit while resting, so Pause and Finish are not offered then; they return when the rest ends or is skipped.
- Android 13+ lets the owner swipe the notification away; the workout continues, and it comes back at the next change.
- If notifications are blocked the service still runs (Android requires it), but nothing is shown. Settings > Notifications > Reliability says so.
- A quick action pressed in the instant the app is switching between "running" and "not running" can be lost once; press again.
- Quick actions need the app's process; if the process is killed, the whole notification goes (see section 2).
- Notification wording is fixed English.

## 7. Test on the phone
1. Start a workout: the notification appears at once; Home and lock the phone; it stays, the clock counts.
2. Log a set: the rest countdown shows in the notification. +15 s and +30 s change it and the rest alert time. Skip rest stops the countdown and the alert.
3. Pause from the notification with the app in the background, then open the app: it shows paused, the clock stopped, the rest (if any) frozen. Resume from the notification: the clock continues, the rest moved on by the pause. Check Sync Status: one change per tap, no duplicates.
4. Same with the workout screen open in front: the buttons in the notification and in the screen agree.
5. Finish from the notification: the app opens on the workout with the confirm dialog. "Keep going" leaves it running. "Finish" ends it: the notification disappears.
6. Discard in the app: the notification disappears.
7. Swipe the app away from recents during a workout: the notification stays; tap Pause: the app opens (fallback) and pauses.
8. Force-stop the app: the notification goes; reopen: the workout is still open and the notification returns.
9. With the app lock on, tap the notification: the lock screen shows first.
10. Block notifications for the app: the workout still works; Settings > Notifications > Reliability reports Blocked.
11. Battery: a 30-minute workout should show no notable battery use for ShaktiKram (the service does nothing between updates).
