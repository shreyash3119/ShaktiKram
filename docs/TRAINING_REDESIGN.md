# Training redesign: migration, backup and rollback

## Database change (one additive migration)

`backend/supabase/migrations/20261211000100_split_schedule_rules.sql` adds three columns to `split_versions`:

| Column | Default | Meaning |
|---|---|---|
| `always_off_sunday` | `false` | Sunday is a locked rest day; nothing is planned or shifted onto it |
| `missed_policy` | `'ask'` | `ask`, `auto_shift` or `keep_missed` |
| `stop_shifts_at_week_end` | `true` | A shift may not carry a workout into the next week |

Nothing is dropped or rewritten. Existing splits keep working with the defaults. The sync server is generic, so no
other server change is needed. Apply the migration **before** using the new split rules on the phone; until then the
phone keeps the values locally and the server refuses the new columns for those splits (they stay queued, nothing is lost).

## Before you run it

1. Back up the database (`pg_dump` of the Supabase database, or your usual backup script).
2. Back up the phone from Settings, Backup.

## Rollback

The migration file ends with a commented `alter table ... drop column` block. Dropping the columns only forgets the
three rules; no workout, schedule or session data depends on them.

## Behaviour notes

- Missed day = a planned, non-rest schedule entry in the last 14 days that is still `planned`.
- "Keep missed" is remembered on the phone only (SharedPreferences key `missed_days_dismissed`).
- A shift keeps the missed day as `rescheduled` (with `rescheduled_to`); workouts that were pushed along are deleted and
  recreated on their new dates (the unique index on `local_date` requires it). Finished days are never moved.
- Calendar icons: water and steps use the saved targets; sleep uses a fixed 7 hours. No heart-rate icon is shown
  because no heart-rate zone data is stored on the phone. Heart rate in the day dialog comes from cardio sessions.
- Personal records are calculated on the phone (Epley e1RM), so they work offline.
- Anatomy art: `assets/anatomy/muscles.json` is from vulovix/body-muscles (Apache-2.0). Add the upstream LICENSE text
  next to `assets/anatomy/NOTICE.md`.
