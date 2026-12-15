# P4b — Strength charts for bodyweight work, and the "duplicate set number" sync issue

Not compiled or run here (no Flutter SDK). Checked against the phone database `shaktikram-phone-database-20261215021638.db`.

## 1. Strength charts empty for Chest dips / Pull-ups
**What the phone DB shows.** Both exercises have no `exercise_type` (so they are `weighted`) and every set was saved as
`weight_kg = 0.0` with reps (Chest dips 12 sets, Pull-ups 6). P4 added the types, but nothing told the app these old
exercises are bodyweight, and the Strength screen still had only the weighted cards (a 0 kg set earns no points or e1RM),
so all four cards stayed empty.

**Fix**
- `inferBodyweight` (training_metrics.dart): a weighted exercise whose completed sets all have no weight (null or 0) is read
  as bodyweight, in the repository logs used by Progress, PRs and "Best". Nothing stored changes. It stops applying as soon as a
  weight above 0 is logged. Other types are never touched.
- Strength screen: for bodyweight, assisted and timed exercises (and weighted bodyweight until it has two loaded workouts) the cards are
  *Exercise progress* (best set per workout: reps, time or assistance), *Work per workout* (total reps or time), *Rep ranges*,
  *Recent workouts*. Weighted exercises are unchanged.
- A "Looks like a bodyweight exercise" card with **Make it bodyweight** sets the type for real (`setExerciseType`, which sends only
  `exercise_type`), so logging then asks for reps only. Past sets are not rewritten.
- Until Claude B's migration is applied, that one type change is held as "waiting for the server" and retried (serverBehind).

## 2. New sync issue: `uq_sets_number`
**Evidence.** One refused change, seq 378: `sets` upsert, session exercise `01a2741f…`, set 3 (45 kg × 8), error
`duplicate key … uq_sets_number`. The earlier set 3 (40 kg × 5) of the same exercise was created and then deleted on the phone
before syncing (server: created 02:15:39, deleted 02:15:40).

**Root cause.** Deleting the last set frees its number, so the next set got number 3 again. When the phone synced, one
pass sends one change per record, so the old set's *create* went out in pass 1 while its *delete* had to wait for pass 2; the new set
(a different record) went out in pass 1 as well, so the server saw two live sets numbered 3. The unique index ignores deleted rows, so
the same change succeeds one pass later; the data was never wrong, only the order.

**Fix**
- Prevention (`splitPendingOps` + `setKeys`): a new set waits while the delete of an older set with the same exercise/type/number is itself waiting.
- Recovery: the refusal is its own kind (`IssueKind.ordering`, "A set you deleted was still on the server…") and is re-sent by
  itself (up to the usual retry limit); manual Retry and Discard still exist. Your stuck op needs no action: the next sync re-sends it.
- Rules unchanged: nothing is discarded, no refused op id is reused, the server needs no change.

## Tests
`exercise_types_test.dart` (inference), `sync_repairs_test.dart` (kind, ordering rule), `store_contract.dart` (both stores: ordering and automatic retry).

## Manual checks
1. Progress → Strength → Chest dips / Pull-ups, 12W: four cards with data; the hint card appears; tap **Make it bodyweight**, the hint goes and logging shows reps only.
2. A weighted exercise (Lat pulldown) shows the same cards as before.
3. Log set 3, delete it, log another set 3 while offline, then sync: no "duplicate set number" issue; the new set is sent one pass later.
4. Sync Status shows 0 issues after the next sync on the phone that holds seq 378.
