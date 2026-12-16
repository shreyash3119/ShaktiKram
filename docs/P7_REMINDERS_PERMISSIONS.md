# P7: Reliable reminders, and the permissions / background section in Settings

Not compiled or run here (no Flutter SDK, no device). Checked only by reading the code and by unit tests written for the pure logic.

## 1. What the reminders were built on (review)
- Not Dart timers and not lifecycle events: every reminder is a repeating Android alarm set through `flutter_local_notifications`
  (`zonedSchedule` with `matchDateTimeComponents`), with the plugin's boot receiver in the manifest. They do not need the
  laptop, the backend or internet. That part was sound and is unchanged.
- `ReminderRunner` re-plans when the app opens, goes to the background, a reminder setting changes, or changes start/stop waiting to sync.

## 2. Root causes found (reminders stopping when the app is not opened for a day or more)
1. **Cancel everything, then add it all back.** `replaceAll` cancelled every reminder and then set them one platform call at a
   time, and it ran on every pause. On many phones Android freezes or kills the app right after you leave it; if that lands
   in the middle, the reminders are left cancelled until the app is opened again. This is the most likely cause of "they stop
   after about a day": each time the app was left, there was a window in which they were missing.
2. **A refused exact alarm lost the reminder.** If the exact alarm permission was taken away a moment before scheduling, the
   call failed, was only logged, and that reminder was not set at all.
3. **Time zone read once.** A repeating reminder means "this clock time in the phone's zone"; the zone was read at the first
   start only, so after travel or a daylight-saving change reminders kept the old zone until the app was restarted.
4. **No way to see any of it.** Nothing told the owner whether notifications were blocked, exact timing was off, or the
   phone had restricted the app.

## 3. What changed
- `reminder_planner.dart`: `reminderSignature` (what identifies an alarm: channel, repeat, time of day, weekday, exact or not,
  time zone, wording; not the first-ring date, which moves every day), `diffReminders` (only the difference), `reminderStatusText`.
- `notification_gateway.dart`:
  - `replaceAll` now reads the phone's pending alarms, compares signatures (stored as each alarm's payload) and sets only what is
    missing or different, and cancels only reminder ids that are no longer wanted. Alarms that are right are never touched, so the
    window is gone and refreshing as often as needed is harmless. An alarm set by an older app version (no stored signature) is
    set once more under the same id (it replaces, it does not duplicate).
  - If the exact alarm is refused, the reminder is set as an inexact one instead, and its signature says so, so the next refresh
    tries the exact one again.
  - The time zone is re-read on every refresh; a changed zone changes the signatures, so reminders are set again for the new zone.
  - New: `notificationsAllowed()`, `scheduledReminderCount()`.
  - Ids from 9000 (rest alert, later the workout notification) are never part of the diff. This is the cancel-all rule the plan
    required to be corrected before P6.
- `AndroidManifest.xml`: the boot receiver also listens to the two quick-boot broadcasts some makers send (harmless elsewhere).
- Kotlin `MainActivity.kt`: a small channel `shaktikram/background` that only reads (battery optimisation, background restriction,
  app standby group) and opens system screens (battery list, app details, notification settings). It requests no permission and
  changes no setting.
- `background_settings.dart` (+ override in `main.dart`): the Dart side, and `describeBackground` (plain wording).
- `reliability_card.dart`: Settings > Notifications > **Reliability**, replacing the old static card:
  Notifications (On / Blocked; tap to allow, else opens the app's notification settings), Exact reminder timing (as before),
  Battery and background (Unrestricted / Standard / Restricted, with the standby group; tap opens the battery list, or the app
  settings when background activity is restricted), Reminders on this phone (set / expected; tap sets them again),
  Workout and rest alerts (ready / late / needs notifications), Send a test notification. It reads again when you come back
  from a system screen.
- `reminder_runner.dart`: `reminderRefreshProvider`, so Settings can ask for a check without changing a setting.

## 4. Deliberately not done
- No battery-optimisation exemption is requested (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` is not added); the owner is only shown the
  phone's own screen. No new permission was added.
- No always-running service and no WorkManager job. A job inside the app cannot survive a "force stop" or an aggressive maker's
  task killer either, so it would add battery cost without closing that gap.
- No native receiver that re-arms alarms when the exact-alarm permission is granted while the app is closed. Android only lets
  the system send the boot broadcasts, and I could not verify what the plugin's own receiver accepts, so I did not guess.
  The reminders are set again the next time the app is opened (and the Reliability card does it with one tap).
- Time-zone change while the app stays closed: corrected the next time the app opens (the zone is read at every refresh).

## 5. Known limits
- A phone that force-stops the app (swipe-away on some makers, "Restricted" battery mode) removes its alarms; no app code can
  prevent that. The Reliability card names it ("Restricted") and links to the right screen. Alarms come back when the app is opened.
- Whether the plugin re-arms every alarm after a restart is its behaviour (its boot receiver); this patch does not change it and
  it was not tested on a device.

## 6. Test on the phone
1. Notifications > Reliability shows real values. Block notifications in system settings, return: "Blocked"; tap, allow, return: "On".
2. Reminders row reads "N / N". Turn a reminder off and on: still "N / N", no duplicate notifications at the next ring.
3. Add a reminder a few minutes ahead (set the workout time), close the app (swipe away from recents), lock the phone, wait: it rings once.
4. Restart the phone, do not open the app: the next reminder still rings.
5. Leave the app for a day or more with reminders on: they keep ringing. If not, note the Battery row value and the phone maker.
6. Change the phone's time zone, open the app: reminders ring at the new local clock time.
7. Start a workout rest timer, press Home: the rest alert still rings (it is untouched by the refresh).
8. Battery row: tap opens the phone's battery list (or app settings when Restricted).
9. `flutter analyze && flutter test` (new tests: `reminder_planner_test.dart` additions, `background_settings_test.dart`).
