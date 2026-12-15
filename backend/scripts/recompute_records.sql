-- Recompute personal records after changing an exercise's type. Run in the Supabase SQL Editor (database owner).
-- Safe and repeatable: it only ADDS records that are new or better. It never changes a set or a session and never deletes a record.
-- Records made earlier under the old type stay as history. Run it once per change; a second run returns 0.

-- One exercise, by name:
select pfs_recompute_records(array(select id from exercises where name = 'Pull-ups' and deleted_at is null));

-- Several exercises, by name:
-- select pfs_recompute_records(array(select id from exercises where name in ('Pull-ups', 'Plank', 'Dips') and deleted_at is null));

-- Every exercise (slow on a large history, rarely needed):
-- select pfs_recompute_records();

-- The result is the number of records added or improved. The app can do the same for the signed-in owner with
-- api_recompute_records(p_device_id, p_exercise_ids), then it should refresh its cached progress.
