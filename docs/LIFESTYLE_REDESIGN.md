# Lifestyle redesign

Screen: `features/lifestyle/presentation/lifestyle_screen.dart` (+ `lifestyle_redesign_part.dart`). No backend or schema change, no migration.

## What changed
- Header: subtitle "Recovery, nutrition & daily habits" and a **Targets** pill (global sheet: protein, calories, water, steps).
- Overview: Health Connect strip with **Sync All** (sleep/cardio import + step import), read-only 2x2 tiles (Sleep, Hydration, Steps, Readiness), Quick Log 2x2 launcher. The body-fat card is removed (body composition lives in Progress > Body).
- Recovery: check-in with readiness % (presets 4/5, **Adjust** matrix, Reset, Save, last 3 days), pain & injury watchlist (3-step flare-up sheet; Update / Move to watchlist / Fully healed), Injuries and Restrictions rows, read-only Sleep card.
- Nutrition: calories + protein with remaining, saved meals with 1-tap **+ Log** and Manage, today's meals with **+ Add meal** sheet (Save to presets | Log meal).
- Supplements: checklist with status bar and Taken | Skip | Snooze, **+ Add** sheet (dose + unit g/mg/scoop/capsule, 1x-4x, timing), 3-day adherence, Manage stack (pause/resume).
- Activity: steps card (7-day bars, unchanged), read-only 3-day cardio and hydration with "View full history".
- Removed: manual sleep form and delete, manual steps button, cardio form, water delete.

## Decisions (the spec left these open)
- **Scale:** every factor in the matrix is "5 = best". Soreness, fatigue and stress are **stored flipped (6 - v)** because the server `calc_readiness` reads them as higher = worse. Loading flips them back. Old check-ins therefore display correctly only if they were entered with that server meaning (the old screen said "1 low, 5 high" without flipping).
- **Readiness %** = mean(sleep quality, five factors) / 5. Sleep quality = share of the 8 h goal x 5 (7h24m -> 4.6). Without sleep only the five factors count. Computed on the phone (`lifestyle_readiness.dart`); the server briefing is untouched and still feeds Training.
- **Snooze** is in-memory only (1 hour); the backend has no such outcome (taken / missed / skipped).
- **Supplement timing** is stored in the supplement notes as `Timing: Morning`.
- **Sleep goal** is a fixed 8 h constant (no stored sleep target).
- Defaults are shown, not saved: a check-in is written only on Save.

## Deep links for the Home patch
`lifestyleTabRequestProvider` (0-4) and `lifestyleFocusProvider` (`readinessCheckin` scrolls to the check-in and expands it; `mealLogger` scrolls to Today's meals and opens Add meal). Both reset to null once consumed.

## Known limits
- Health Connect **hydration** import does not exist (only sleep, cardio, workouts, steps), so a small "+ Add manually" link stays on the Hydration card until it is built.
- Sleep stages are not imported, so no stages bar.
- Nothing has been compiled or run.

## Sleep attribution
The Sleep tile, the Sleep card and the readiness sleep-quality input use `lastNightSleep`: non-nap sessions whose **wake time** falls between yesterday 18:00 and now (not sessions starting today); if none, the most recent completed overnight session from the last 3 days.

## Saved meals
Manage (Nutrition > Saved meals) has a Delete per meal with a confirmation. It is a soft delete; meals already logged keep their calories and protein because plan lookups use `mealLookupProvider`, which includes deleted meals.
