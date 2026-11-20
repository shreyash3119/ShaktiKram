# Life Cycle and Progress fixes

Not compiled or run. Run `flutter pub get && dart format . && flutter analyze && flutter test`.

## Root causes found
- **Blank "Where" chips and area names:** `BodyRegion` read `name`, but the reference table stores `label`. It now reads label, then name, then a readable form of the key.
- **Home showed no check-in:** the Home tile only read the server briefing. It now also reads the check-ins saved on the phone.
- **Latest record showed volume:** it took the newest record of any kind. It now takes the newest `max_weight` record (heaviest weight for one exercise). Volume records stay in the Strength records list.
- **Resolved injuries and ended restrictions disappeared:** the lists filtered them out. They now have their own sections.
- **"Saved" without proof:** check-in, injury, pain and restriction saves now read the record back and fail loudly if it is missing.

## What changed
1. Check-ins: one per date, "Check-in history" card (Today / Yesterday / date), Home status.
2. Injuries: Active and Resolved sections, detail with status, notes and dated history (`injury_updates`). Restrictions: In force and Ended, reason, linked injury, start date.
3. Pain: "Where does it hurt?" with helper text, side, effect help text, recent entries and all entries.
4. Sleep: Health Connect sync (permission, last sync, auto-sync on open/resume/every 5 min) and a manual form (date, bedtime, wake time, automatic duration, notes). Manual vs Health Connect shown per entry.
5. Cardio: Health Connect workouts with distance, calories and heart rate when provided (`source = device_import`); manual form with date, calories, notes. Nothing is estimated; calories from a device are labelled.
6. Body fat: card on Lifestyle > Overview (latest + date, previous + change, trend, history, add, correct). Progress > Body reads the same `body_measurements` records.
7. Latest record: see above.

## Limits (no database change was made)
- `sleep_logs` has no source column, so "Health Connect" on a sleep entry is remembered on this phone only. Sleep stages are not stored.
- `body_measurements` and `cardio_sessions` cannot be edited. A body-fat correction is a new reading with the note `corrects:<id>`; the old one stays stored and is hidden from lists.
- Heart rate for a workout is the average and maximum of readings inside the workout time.
- Duplicates: a Health Connect item is skipped when a saved entry covers the same time (sleep overlap, or workout start within 10 min and duration within 20%).
