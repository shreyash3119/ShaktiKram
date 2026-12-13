# Home redesign

Scope: Home screen, its two quick-log sheets, and the Settings profile card (weight source).

## What changed
- **Today card**: title 24 px; with a plan, shows target-muscle pills and the planned working sets (same providers as
  Training > Overview).
- **Dock**: Log weight, Log meal (opens Lifestyle > Add meal), Quick note, History (opens Training > History).
  Add water moved to the Water tile of Lifestyle today.
- **Readiness**: the phone's own score, identical to Lifestyle > Recovery (last night's sleep plus the five factors,
  presets until checked in). Optimal 75+, Moderate 50-74, Low below 50. Tap the dial for the breakdown; *Check in* /
  *Update check-in* opens the Lifestyle check-in. Server briefing no longer drives this card.
- **Consistency**: Mon-Sun strip (done = green, missed = red, today = blue ring), This week done/planned, Streak
  (weeks, same rule and dates as Training > History) and Working sets this week.
- **Lifestyle today**: Supps, Meals, Water, Steps tiles with progress bars (0 when nothing logged); latest weight
  (with date and time) and body fat shown read-only, tapping them opens Progress > Body.
- **Insights**: the raw "Could not load this yet" footer is gone; the freshness line shows only when data exists.
- **Log weight sheet**: weight only, stamped with now, shows "Last: ..." with the change; writes the same
  `body_measurements` rows as Progress > Body.
- **Quick note sheet**: date pill (default today, back 90 days / forward 14), the day's workout name, tags, 140
  characters. The note is stored in the workout's own `notes` (so the Workout Calendar shows it). The existing note
  is loaded for editing. Tags are stored as a first line `Tags: a, b`.
  - Day with a finished or running workout: saved on that workout.
  - Day with only a plan entry: saved on the entry (`schedule_entries.notes`; the Calendar now shows it).
  - Today or later with nothing: a plan entry (not rest, planned) is created to hold the note.
  - Past day with nothing: nowhere to keep it; Save is off and says so.
- **Settings > Profile**: weight is no longer typed; the card shows the latest weigh-in with its date and links to
  Progress > Body. Profile height, name, date of birth and level are still edited there. The old stored profile
  weight is left untouched.
- **Deep links** (Lifestyle and Training now also read a pending request when they are first created).

## Data
No migration, no new tables or columns (`notes` already exist on both tables). Nothing is deleted.

## Decisions
- Readiness words on Home follow the Home spec (Optimal / Moderate / Low); Lifestyle keeps its own wording.
- Sleep descriptor ("Fresh") not shown: only the duration, from Health Connect.
- Sheets use the app's editor sheet; the date picker is the standard one.
- Water tile tap opens the existing add-water dialog.

## Not done
Health Connect hydration import; the Workout Calendar does not yet show a readiness score per day.

## Colour correction (Readiness and Consistency)
Botanical Slate: completed and optimal `#229A5B`, moderate `#C28122`, missed and low `#C94A4A`, unfilled days and the
dial track `#243242`. Used only on those two cards. Home has three readiness levels, so the rust orange `#C25424` for a
"sub-optimal" band is not used.

## Settings design fixes
- Profile card: Age, Height and Weight are equal columns on one top line (12 dp gaps); the weight's date sits under
  its number ("Weight · Dec 12"); a divider, then a footer row with Level on the left and "View in Progress ›" on the
  right ("Log in Progress ›" when no weight yet).
- Data & sync > Server address: collapsed by default (Configure URLs ▾/▴); expanded shows both addresses masked with an
  eye toggle each, Save, Use built-in; Test connection and Check sign-in sit side by side with ONE status box
  underneath ("• Data server: Reachable", "• Reports server: ...", "• Sign-in: Valid session"; "No connection check
  run yet." before any check). The "(checked against ...)" suffix is gone.
- Copy: the repeated "Fully synced ..." line is removed from the sync card, the Sync check text is one line, and the
  backup card says "Last: 10 Dec 2026, 16:35 (Manual)".
