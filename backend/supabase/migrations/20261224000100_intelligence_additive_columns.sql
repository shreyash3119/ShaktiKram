-- DRAFT ONLY (v2, idempotent revision). NOT A MIGRATION.
-- Original draft preserved at: docs/drafts/phase_f/intelligence_additive_columns.sql.draft
-- Do NOT move into backend/supabase/migrations/ until:
--   1. Owner confirms off-machine backup (OD-10) with verified SHA-256.
--   2. Scratch PostgreSQL 17 validation passes (see BATCH9_BACKEND_RUNBOOK.md H3).
--   3. Free migration timestamp chosen after 20261215000100_exercise_types.sql
--      and any pending Skills V7 migration.
-- Verified compatible with dynamic pfs_check_payload_keys / pfs_insert_json /
-- pfs_update_json / api_pull_changes (to_jsonb(t)) — zero RPC rewrite needed.
-- Local SQLite databaseVersion stays 6; no derived-result tables added.

alter table exercises
  add column if not exists type_confirmed_at timestamptz;
comment on column exercises.type_confirmed_at is
  'When the owner explicitly confirmed exercise_type. Null = unconfirmed (all historical rows).';

alter table daily_checkins
  add column if not exists occurred_at timestamptz,
  add column if not exists tz_offset_minutes smallint;

alter table daily_checkins drop constraint if exists ck_daily_checkins_occurred_pair;
alter table daily_checkins add constraint ck_daily_checkins_occurred_pair
  check ((occurred_at is null) = (tz_offset_minutes is null));

alter table daily_checkins drop constraint if exists ck_daily_checkins_tz_offset;
alter table daily_checkins add constraint ck_daily_checkins_tz_offset
  check (tz_offset_minutes is null or (tz_offset_minutes between -840 and 840));

comment on column daily_checkins.occurred_at is
  'Instant the check-in describes, new rows only. Never backfilled from created_at.';
comment on column daily_checkins.tz_offset_minutes is
  'Minutes east of UTC at occurred_at (-840..840). Paired with occurred_at.';

-- Recovery policy (non-destructive):
-- Leave additive columns in place and revert client ServerCapabilities to legacy.
-- Never drop columns containing newly recorded owner data.
