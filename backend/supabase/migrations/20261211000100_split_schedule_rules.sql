-- Split scheduling rules (Training redesign). Additive and backward compatible: three columns with defaults, so every
-- existing split version, every row already synced from a phone and every older app build keeps working unchanged.
--   always_off_sunday        Sunday is always a rest day for this split; nothing is ever shifted onto it.
--   missed_policy            what to do when a planned workout day passes with nothing logged:
--                            'ask' (offer choices), 'auto_shift' (move it to the next open day), 'keep_missed' (leave it).
--   stop_shifts_at_week_end  a shift may not move a workout into the next week.
-- Safe to run more than once (add column if not exists, constraint added only when missing), so it can be applied with
-- `supabase migration up` or directly with psql, in any state, without an error and without touching existing rows.
alter table split_versions
  add column if not exists always_off_sunday boolean not null default false,
  add column if not exists missed_policy text not null default 'ask',
  add column if not exists stop_shifts_at_week_end boolean not null default true;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'ck_split_versions_missed_policy' and conrelid = 'public.split_versions'::regclass) then
    alter table split_versions
      add constraint ck_split_versions_missed_policy check (missed_policy in ('ask', 'auto_shift', 'keep_missed'));
  end if;
end $$;

-- Rollback (only if nothing has used the columns; dropping them discards the saved choices, never workouts or splits):
--   alter table split_versions drop constraint ck_split_versions_missed_policy,
--     drop column always_off_sunday, drop column missed_policy, drop column stop_shifts_at_week_end;
