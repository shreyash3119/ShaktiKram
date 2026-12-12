# Reports redesign (single-screen export hub)

Screen: `features/reports/presentation/reports_screen.dart`. The seven analytics tabs are gone; Reports is now one screen.

## Flow
1. Quick period pills: 7 Days | 30 Days | Quarter (current calendar quarter) | Custom. Custom expands the date range card (From/To pickers, chips This Month / Last Month / current quarter / All Time).
2. Included sections: Workouts & Volume (on), Strength & PRs (on), Body & Measurements (off), Lifestyle & Recovery (off); Select all / Reset.
3. Ready to export: one line per ticked section with counts from this phone's records (green dot) or "No records in this period". Download is blocked when every ticked section is empty.
4. Format (Excel / PDF) and **Download Report**; progress bar while the service compiles; the file appears in Saved on this phone.
5. Full app backup: **Create Backup** (full ZIP, no media) and **Restore File** (opens the existing backup check screen: the app cannot restore; that is done on a computer with `backend/scripts/restore_backup.py`).
6. Saved on this phone: every saved file (reports, backups, CSV) with a type pill, date, size, Share | Open (both use the share sheet). Press and hold a file to delete it.

## Backend change (additive)
`GET /api/v1/reports/export` accepts optional `sections=workouts,strength,body,lifestyle`. Missing means everything (unchanged behaviour); unknown or empty values return 422.
- Excel: worksheets are limited by section (`SECTION_OF` in `app/reports/excel.py`; Goals and Milestones go with `body`). The Summary sheet is always present.
- PDF: Overview and Key observations are always present; Training consistency and Plan changes follow `workouts`, Strength follows `strength`, Body, Muscles and Goals follow `body`, Recovery and lifestyle, Injury and Supplements follow `lifestyle`.
- Deploy: restart the FastAPI reporting service. No database change.

## Not done
- "Filter by exercise, muscle group or tags": the service has no such filter, so the row is not shown.
- The old analytics views (`report_sections.dart`, the summary provider) are no longer reachable from Reports; the files are left in place.
- Nothing has been compiled or run.

## Sync fixes (after the first test round)

Seen on the phone: "Workout sessions · Save: null value in column occurred_at", "Session exercises · Save: null value
in column session_id" (payload only `status`, `skip_reason`, `id`) and "Sets · Delete: not_found".

Cause: the server applies an `upsert` for an id it does not have as an INSERT of exactly the fields sent. A partial
change (for example the auto-skip of untouched exercises when a session is finished) whose create was refused or never
confirmed therefore hits the NOT NULL columns. A delete of a row the server never received has nothing to delete.

Client changes (no server or schema change, nothing is discarded):

- `SyncEngine._complete`: an `upsert` with no base revision (never confirmed by the server) is sent as the whole local
  row with the change on top, minus server-owned columns. Changes to confirmed records stay small.
- A refused `delete` with `not_found` is treated as done. Other refused deletes still appear in Sync issues.
- Reports notice: **Sync now** shows "Syncing…" and says what happened; a **Sync issues** button opens
  Settings > Data & sync > Sync issues when the server refused something.

Changes already stuck on the phone: open Settings > Data & sync > Sync issues and Retry each (a retry is a new
operation, which now carries the whole row). Do not discard them. A stuck "Sets · Delete not_found" clears on retry.
A session exercise whose parent row is truly gone can still fail; the message then names the real problem.

Not covered: why the create was missing in the first place. If it recurs, the detail of the OLDEST refused operation
in Sync issues is what to look at.
