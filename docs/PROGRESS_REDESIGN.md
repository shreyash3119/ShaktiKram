# Progress redesign: how the numbers are worked out, migration, rollback

Everything on the Progress screen is calculated **on the phone** from the logs it holds, so it works offline and
matches Training. The server-side insight views are no longer used for the Overview, Strength, Body, Muscles and
Goals charts (the older Muscle ratings, Weak points, PR history, Measurements and Goals editor are kept below them).

## Rules (pure code in `features/progress/data/progress_math.dart`, covered by `test/progress_math_test.dart`)

- **Exercise progress** uses ALL completed sets, warm-ups included. A set earns `weight x reps x (weight / best e1RM in the period)^2` points.
- **Exercise strength** uses working sets. A set is a warm-up if it was logged as one or comes before the first set at 85% of the heaviest weight. Sets over 12 reps, or under 92% of the session's best e1RM, are dropped. **Working e1RM** is the average of the two best remaining sets (Epley `w x (1 + reps / 30)`).
- **Strength change (30 days)**: for each followed lift, the last two sessions' Working e1RM against the first two (with 2 or 3 sessions: the last against the first). Gaining above +1.0%, Holding from -0.5% to +1.0%, Slipping below -0.5%. The card shows the median. Momentum compares the rolling 30-day median now with 4 weeks earlier.
- **Muscles**: effective sets over 28 days = working sets with the group as primary (1.0) + as secondary only (0.5). A set counts once per body-map group. Tiers: under 50% of the minimum, 50 to 99% (building), 100% or more (on target). A group set to "Not a goal" is left out of the radar, counts and gaps.
- **Rep ranges** 1-5, 6-8, 9-12, 13+, share of working sets per Monday-based week. **Session load** flags a workout 25% above or below the average of the 4 before it.
- **Weight**: 7-day average of the weigh-ins; weekly rate needs 14 days of data. Corridor: cutting -0.25 to -0.75 kg/week, gaining +0.25 to +0.5.
- **Goal pace**: `(start - now) / (start - target)` against the share of the time used. The projection continues your last week's pace, with a cone at 70% and 130% of it.
- **Body fat (tape)**: U.S. Navy formula; women also enter hip. Saved as a `body_fat` reading with method `circumference_estimate`, plus the waist.

## Where settings live

- **Followed lifts**: on this phone only (SharedPreferences `progress_tracked_lifts`).
- **Muscle targets and modes**: saved with the personal targets as a new version (`personal_targets.muscle_targets`, JSON). Defaults are the values in `assets/anatomy/muscles.json` (`targetSets4Wk`).

## Migration (one additive column)

`backend/supabase/migrations/20261211000200_muscle_targets.sql` adds a nullable `muscle_targets jsonb` to `personal_targets`. Nothing is dropped or rewritten; existing rows read as "use the defaults". Targets saved from Lifestyle carry the muscle targets forward.

**Before running it:** back up the database, and the phone from Settings, Backup.
**Rollback:** `alter table personal_targets drop column if exists muscle_targets;` (loses only saved muscle targets and modes).
Until the migration is run, saving a muscle target is refused by the server and stays queued on the phone; nothing is lost.

## Body screen update (after Lifestyle)
- Weight card: helper paragraph removed; the selected-point line only shows after tapping a point.
- Body composition card: minimal copy; with readings it shows body fat %, a change pill over the chosen range, `Fat x kg · Lean y kg`, 1M/3M/6M/1Y pills, a trend chart and `+ Measure` / `Measure body fat`.
- Measure dialog: centered (not a sheet). Male U.S. Navy only (no sex toggle, no hip). Height from the profile, weight from the latest weight entry, Neck and Waist typed, then **Calculate** (updates the BODY FAT % pill and Fat/Lean tiles) and **Save measurement** (does nothing until Calculate has run). Neck and waist are kept in the reading's note as `neck:..;waist:..`; a waist measurement is also logged as before.
- Bottom rows: `Body fat history` and `Weight history` replace the old `Body composition · Add in Lifestyle` rows. Body-fat history rows show date/time, %, fat/lean mass, neck and waist. Readings stay immutable, so there is no delete.
