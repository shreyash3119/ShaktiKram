# v1.0.0 reliability: P2 persisted workout state, P3 background rest timer

## Root cause (confirmed from the code)
The logged sets and exercises were already saved the moment they were confirmed. What lived only in the memory of the
session screen was everything around them: which exercise was open, when a pause began (the `paused` status was saved but
its start time was not), the rest countdown (a counter taken down once a second by a Dart timer), and the weight and reps
typed but not yet confirmed. When Android ended the app process, or the phone was locked long enough for the timer to stop,
the screen came back with the clock still running, the rest gone and the drafts empty, and a workout saved as `paused`
was simply resumed with its paused time lost. The rest-over sound and vibration only ran while the screen was alive.

## What changed
**Saved state (P2).** New local table `live_workout` (schema v6, additive, never synced, not in the outbox): one row per
running workout with the open exercise (its id, so a reorder cannot point it at the wrong one), the pause start, the rest
end time, the rest length and the typed draft. `LiveWorkoutService` (new, `features/training/data/live_workout.dart`)
reads and writes it. The screen applies it once when it opens: exercise, pause, rest, draft. It writes only on change (open
exercise, pause/resume, set confirmed, rest changed, draft 0.6 s after the last key and when the app goes to the
background). A failed save of this state never interrupts logging. Finishing or discarding removes the row and the rest alert.
The workout clock was already computed from `started_at` minus `paused_seconds`; it now also uses the saved pause start, so
a pause survives a restart and resuming adds the true paused time.

**Rest timer (P3).** The rest is a saved end time. The display is `end - now`, recomputed from the clock on every tick and
when the app returns, so it is right after any absence. +15 s moves the end time and Skip clears it. Pausing freezes it; Resume
moves the end by the length of the pause. When a rest starts, an exact Android alarm is scheduled for the end
(`NotificationGateway.scheduleRestEnd`, notification id 9101, channel by your sound/vibration choice in Settings). It rings
with the app closed or the screen locked. With the app in front, the app removes the alert 1.5 s early and plays the sound
itself, so it is not heard twice. Skip, +15 s, a new set, pause, finish and discard replace or cancel the alert, so an old
one never rings. If both sound and vibration are off, no alert is scheduled.

**Reminders no longer cancel it.** `replaceAll` used `cancelAll()`, which also removed the rest alert whenever the app went
to the background (the reminders are re-planned then). It now cancels only the pending notifications below id 9000 (reminders
use 1000-6xxx). Ids from 9000 are reserved for the app's own live notifications (this alert now, the workout notification in P6).

## Database change
Local schema 5 -> 6: `CREATE TABLE live_workout (...)` (see `schema.dart`, `migrationV6`). Nothing existing is touched; an
interrupted upgrade runs again. It is local only: no server change, nothing in the outbox. Backups (`VACUUM INTO`) include it;
restoring an older backup simply upgrades to v6. P4 needs no local schema change (records are JSON), so v6 belongs to this work.

## Not changed / limits
- The Home active-workout card clock still runs through a pause (existing behaviour; the pause is shown on the workout screen).
- "Save & exit" still ends a pause (existing behaviour); closing the app while paused keeps it.
- Without the "Alarms & reminders" permission Android may delay the rest alert by minutes (Doze). Settings already offers
  the permission; the P7 status section will show it.
- After a force-stop Android cancels all alarms, so a rest running at that moment will not ring; the state is still
  restored when the app is opened and a rest that already ended is cleared.
- A persistent "workout in progress" notification and its actions are P6.
