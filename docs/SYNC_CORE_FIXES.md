# Sync core fixes (found in the phone database of 13 Dec)

## What the database showed
- 221 outbox rows: 19 sets pending, 7 refused (session_exercises, schedule_entries) all `reference_missing`, the rest
  settled history.
- The 12 Dec workout session (`01a269d6-3815…`) was **not on the server and not on the phone**. Its create (op 245) was
  never sent (attempts 0) and was settled as `discarded_with_parent` at 23:06 on 12 Dec, together with its exercises.
  Every exercise and set under it was then refused ("session_id / session_exercise_id not present").

## Root cause (three faults that combine)
1. **A refused later edit held back the earlier create.** `heldReason` held a pending change when ANY active issue
   existed for the same record. The notes edit (op 265) was sent ahead of the still-waiting create and refused
   (`occurred_at` null); that refusal then held the create (245) back for good. Nothing could fix it.
2. **Discard destroyed the create.** Discarding that refused edit dropped every pending change of the record (the
   create included) and removed the local record, because the server never had it. The whole workout vanished.
3. **A later change could pass an earlier one of the same record** when the earlier one was waiting (not ready) while
   the later one had no links of its own.

## Fixes (client only; no migration, nothing deleted)
- `heldReason`: only an EARLIER refused change holds a later one.
- Splitting the queue: a later change of a record now waits (or is held) with an earlier one that waits (or is held).
- `discardIssue`: when the issue is not the oldest unsettled change of its record, only that change is settled; the
  earlier unsent create stays queued and the record stays on the phone. Discarding the oldest change keeps its old
  behaviour (the owner chose to give the record up).
- `rebuildMissingRecords` (new, runs at the start of every sync): a record that unsent or refused changes still point
  at, but the phone no longer holds, is rebuilt from the saved history of its changes, and so are the records that were
  dropped together with it (exercises of a lost session). It never revives something the owner discarded on purpose
  or deleted. Run on the 13 Dec database it rebuilds exactly the 12 Dec session and its three skipped exercises; the
  19 sets and 6 refused exercises then go out in the right order (session, exercises, sets) with the existing
  automatic reference recovery.
- Earlier patch (kept): whole-row send for never-confirmed records; delete `not_found` counts as done.

## After applying
Open the app and let it sync once. Nothing needs to be discarded or retried by hand. If Sync issues still lists items,
open one and read its message before discarding anything.
