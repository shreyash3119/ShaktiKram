# v1.0.0 reliability: P1 logging smoothness

## Root cause (confirmed from the code)
Every training provider watches `dataRevisionProvider`, which is bumped by every local write (and by a sync that pulls
data). `activeSessionProvider` and `sessionDetailProvider` are therefore rebuilt after each set. The session screen
drew them with `AsyncValue.when(...)` whose `loading:` branch is a full-screen `CircularProgressIndicator` inside a new
`Scaffold`. A rebuild caused by a changed dependency is a "reload", which `when` does not skip by default, so each
confirmed set swapped the whole workout screen for a spinner and back. That also threw away the scroll position.

## Change
- `workout_session_screen.dart`: the three `.when(...)` calls use `skipLoadingOnReload: true`. The first load still shows
  the spinner; later reloads keep the screen (and its scroll position) and swap in the new data.
- `_confirmSet` no longer goes through `_run`/`_busy` (which greyed the tick button and rebuilt the screen twice). It uses a
  plain `_logging` flag: a second tap while a set is being saved is ignored, so a quick double tap saves one set.
- After saving, it waits for the screen's own data to include the new set, then changes the list, the next draft and the
  rest timer in a single frame (no flash of the old list, and the draft row is not rebuilt twice).
- If the keyboard was open when the set was confirmed, the reps field of the next draft takes the focus, so logging
  the next set needs no extra tap. If the keyboard was closed it stays closed.
- A failed write shows "The set was not saved: ..." instead of being ignored.
- `FieldBox` gained an optional `autofocus` (default false, no other screen changes).

## Not changed
Database, schema, sync, the services, set numbering, the rest timer (P3), the per-second clock redraw (P2/P3).
