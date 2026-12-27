-- Skills feature (v1): additive equipment rows (O5) and synced state tables (skill_activations, skill_events, skill_exercise_links).
-- Contract: shared/api_contracts/skills_entities.md.
-- Applies after 20261224000100_intelligence_additive_columns.sql (and 20261215000100_exercise_types.sql).
-- Non-destructive and re-runnable: creates no duplicate data and does not alter sets, sessions, splits or templates.
-- Skill definitions (stages, checkpoints, rules) are NOT stored here; they are bundled app assets.

-- ===== 1. Approved equipment additions (O5 / A1 Q7) ===================================================================
insert into equipment (id, key, label, is_custom) values
  (md5('equipment:parallettes')::uuid, 'parallettes', 'Parallettes', false),
  (md5('equipment:rings')::uuid, 'rings', 'Rings', false),
  (md5('equipment:wall')::uuid, 'wall', 'Wall', false),
  (md5('equipment:box_step')::uuid, 'box_step', 'Box / step', false),
  (md5('equipment:suspension_trainer')::uuid, 'suspension_trainer', 'Suspension trainer', false)
on conflict (key) do nothing;

-- ===== 2. Skill activations (editable) ================================================================================
-- One live row per skill_key. Start = insert; pause/resume/stop/mastered = status change. Restart = new row after prior row
-- is stopped (soft-deleting or marking stopped: unique partial index covers live active/paused/mastered rows so stopped
-- activation history is preserved without blocking a restart!).
create table if not exists skill_activations (
  id uuid primary key default uuid_v7(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  rev bigint not null default 0,
  device_id uuid,
  skill_key text not null,
  status text not null default 'active',
  started_on date not null,
  kb_version text not null,
  baseline jsonb not null default '{}'::jsonb,
  notes text,
  constraint ck_skill_activations_key_not_blank check (length(trim(skill_key)) > 0 and left(skill_key, 1) <> '_'),
  constraint ck_skill_activations_status_values check (status in ('active', 'paused', 'stopped', 'mastered')),
  constraint ck_skill_activations_kb_version_not_blank check (length(trim(kb_version)) > 0),
  constraint ck_skill_activations_baseline_object check (jsonb_typeof(baseline) = 'object')
);

create unique index if not exists uq_skill_activations_live_skill
  on skill_activations (skill_key)
  where deleted_at is null and status <> 'stopped';

create index if not exists idx_skill_activations_skill_key
  on skill_activations (skill_key, started_on desc);

select pfs_attach('skill_activations', 'editable');

-- ===== 3. Skill events (append-only audit, attestations, overrides, milestones, decisions) ============================
-- Deterministic UUID ids for milestones ensure retries/re-evaluations never duplicate.
-- Derived stage/checkpoint status is always recomputed from sets; events never override set truth.
create table if not exists skill_events (
  id uuid primary key default uuid_v7(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  rev bigint not null default 0,
  device_id uuid,
  activation_id uuid not null references skill_activations (id),
  kind text not null,
  stage_key text,
  checkpoint_key text,
  payload jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null,
  local_date date not null,
  tz_offset_minutes smallint not null,
  constraint ck_skill_events_kind_values check (kind in ('attested', 'override', 'milestone', 'recommendation_decision')),
  constraint ck_skill_events_payload_object check (jsonb_typeof(payload) = 'object'),
  constraint ck_skill_events_tz_offset check (tz_offset_minutes between -840 and 840)
);

create index if not exists idx_skill_events_activation_id
  on skill_events (activation_id, occurred_at);

create index if not exists idx_skill_events_kind
  on skill_events (activation_id, kind);

select pfs_attach('skill_events', 'append_only', false, true);

-- ===== 4. Skill exercise links (editable) =============================================================================
-- Owner-confirmed mapping from a KB exercise_key (optionally scoped to one skill_key) to an exercise row.
-- Used only when catalogue stable id and exact name/alias match (same exercise_type) do not resolve.
create table if not exists skill_exercise_links (
  id uuid primary key default uuid_v7(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  rev bigint not null default 0,
  device_id uuid,
  skill_key text,
  exercise_key text not null,
  exercise_id uuid not null references exercises (id),
  constraint ck_skill_exercise_links_key_not_blank check (length(trim(exercise_key)) > 0 and left(exercise_key, 1) <> '_')
);

create unique index if not exists uq_skill_exercise_links_live
  on skill_exercise_links (coalesce(skill_key, ''), exercise_key)
  where deleted_at is null;

create index if not exists idx_skill_exercise_links_exercise_id
  on skill_exercise_links (exercise_id);

select pfs_attach('skill_exercise_links', 'editable');

-- Let the read-only reporting/backup role see the new tables.
select pfs_grant_reader();
