-- Progress > Muscles: per-muscle-group 4-week set targets and mode (normal / priority / not_a_goal), kept with the
-- personal targets so they are versioned and synced like protein, water and steps.
-- Additive: one nullable column. Existing rows keep NULL, which the app reads as "use the built-in defaults".
-- Shape: {"chest": {"min": 40, "max": 64, "mode": "normal"}, ...} keyed by body-map group id.
alter table personal_targets add column if not exists muscle_targets jsonb;

-- Rollback (loses only the saved muscle targets and modes):
--   alter table personal_targets drop column if exists muscle_targets;
