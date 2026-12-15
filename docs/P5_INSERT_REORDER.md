# P5 — Insert and reorder exercises during a workout

Not compiled or run here (no Flutter SDK). No server or local-schema change.

## What you get
- **Add exercise** card (in the workout) now has `Before this / After this / At start / At end`. **After this** is the default
  and the choice is kept while the screen is open. You stay on the exercise you were on (except *Before this*, which opens the
  new one, since that means "do it now"). Several exercises chosen together keep the order you picked them in.
- **Do this later** (under the exercise): moves the open exercise behind the next one (machine taken) and opens the next one.
- **Change order**: a sheet with all exercises to drag. The open exercise stays open.
- **Save this order to the template** (in that sheet, only for workouts that started from a template): explicit, asks first,
  saves a **new template version** with the workout's exercises in the new order. Targets of exercises that were in the template
  are kept; added ones get the defaults. Older versions and finished workouts are untouched. Without pressing it, every change is
  this workout only.
- Moving keeps the same record: its sets, weights, reps, status (done/skipped), the workout clock, the pause and the rest timer
  are not touched. Only `session_exercises.position` is written.

## The catch that shaped the design
The server allows one live exercise per position in a workout (`uq_session_exercises_position`). "Insert and shift the rest down"
or "swap two" would send changes that each ask for a position still taken — the same kind of ordering clash as the duplicate set
number. So positions are never shifted:
- a new or moved exercise takes a **free position between its two neighbours** (one change, one record);
- the first time a 1, 2, 3 workout needs room in the middle, every exercise is numbered again, 1000 apart and **above everything
  in use** (including what the server still holds for unsent changes), so those changes cannot collide in any order;
- "free" also excludes positions the server still has for rows whose change has not been sent (`serverCopiesByRef`).
Appending at the end of a workout nobody reordered still counts 1, 2, 3 as before.

## Files
`exercise_order.dart` (planner), `workout_session_service.dart` (`addExercisesAt`, `moveExercise`; `addExercise` uses it),
`training_management_service.dart` (`saveSessionToTemplate`), `training_repository.dart` (`takenExercisePositions`),
`local_store.dart` + both stores (`serverCopiesByRef`), `workout_session_screen.dart` (chips, links, order sheet).

## Tests
`exercise_order_test.dart` (planner), `management_test.dart` group "insert and reorder" (every insert/move is synced through the
fake server that enforces the position index, 40 random operations with syncs in between, records and sets preserved, template
unchanged unless asked, new version in the new order), `store_contract.dart` (`serverCopiesByRef`).

## Manual checks
1. Start a workout of 4 exercises. On exercise 2 choose *After this*, add one: **Next:** shows it, you stay on exercise 2.
2. *Before this*: the new exercise opens. *At start* and *At end* land where named.
3. *Do this later* on exercise 1: exercise 2 opens, and *Prev* goes back to the moved one with its sets intact.
4. *Change order*: drag, close, the open exercise is still the same one; rest timer keeps running.
5. Sync (or go offline first, then online): Sync Status shows 0 issues.
6. The template is unchanged until *Save this order to the template* (check Training → Templates shows a new version).
7. Kill and reopen the app mid-workout: the order and the open exercise are as you left them.
Known limit: re-saving the template keeps only what the template editor keeps (targets, reps, rest, start weight, notes).
