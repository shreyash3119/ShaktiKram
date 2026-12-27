# Skills entities (contract v1)

Written through `api_apply_operations` (see `stage1_functions.md`) and read through Supabase REST under row level security.
Record classes follow `docs/TECHNICAL_CONTRACT.md` section 10.
Skill definitions (stages, checkpoints, rules, thresholds) are **not** stored in the database; they are bundled JSON assets in `application/assets/skills/`.

## Writable entities

| Entity | Class | Event | Notes |
| --- | --- | --- | --- |
| `skill_activations` | editable | no | One live non-stopped row per `skill_key`. Stopping keeps the row as history (`status = 'stopped'`); restarting inserts a new activation row with a fresh `baseline`. |
| `skill_events` | append_only | yes (`local_date` matches `occurred_at` + `tz_offset_minutes`) | Owner attestations, overrides, one-time milestone audit/notification dedupe records (deterministic UUID id), and recommendation decisions (`dismissed` / `approved`). |
| `skill_exercise_links` | editable | no | Owner-confirmed mapping from KB `exercise_key` (optionally scoped by `skill_key`) to an existing `exercises.id`. |

## Columns

### `skill_activations`
- `id` uuid (PK, UUIDv7)
- `skill_key` text (non-blank, cannot start with `_`)
- `status` text (`active` | `paused` | `stopped` | `mastered`)
- `started_on` date
- `kb_version` text (non-blank; exact KB string recorded at Start Skill)
- `baseline` jsonb object (initial assessment snapshot; never modified after start)
- `notes` text (nullable)
- Common sync columns (`created_at`, `updated_at`, `deleted_at`, `rev`, `device_id`)
- Partial unique index: `(skill_key) where deleted_at is null and status <> 'stopped'`

### `skill_events`
- `id` uuid (PK; deterministic SHA-256-derived UUID for `milestone` events)
- `activation_id` uuid (FK → `skill_activations.id`)
- `kind` text (`attested` | `override` | `milestone` | `recommendation_decision`)
- `stage_key` text (nullable)
- `checkpoint_key` text (nullable)
- `payload` jsonb object:
  - `attested`: `{ "confirmed_on": "YYYY-MM-DD" }`
  - `override`: `{ "kind": "start_at|skip|reset", "on": "YYYY-MM-DD" }`
  - `milestone`: `{ "milestone_kind": "first_achievement|stage_reached|proficiency|mastery|maintenance_lapse", "milestone_key": "...", "silent": bool, "skill_key": "...", "title": "...", "body": "..." }`
  - `recommendation_decision`: `{ "dismissal_key": "...", "decision": "dismissed|approved", "decided_on": "YYYY-MM-DD", "activation_ids": [...], "skill_keys": [...], "reason_codes": [...], "stage_context": { ... } }`
- `occurred_at` timestamptz (UTC)
- `local_date` date (checked against `occurred_at` + `tz_offset_minutes`)
- `tz_offset_minutes` smallint (`-840..840`)
- Common sync columns

### `skill_exercise_links`
- `id` uuid (PK)
- `skill_key` text (nullable; null = applies to all skills)
- `exercise_key` text (non-blank, cannot start with `_`)
- `exercise_id` uuid (FK → `exercises.id`)
- Common sync columns
- Partial unique index: `(coalesce(skill_key, ''), exercise_key) where deleted_at is null`

## Equipment additions (O5)
Added via `20261224000200_skills_tables.sql` (`is_custom = false`, deterministic `md5('equipment:' || key)::uuid` id):
`parallettes`, `rings`, `wall`, `box_step`, `suspension_trainer`.

## Exercise seed
`backend/supabase/seed_skills_exercises.sql` (idempotent; skips existing exact keys and case-insensitive live name clashes; never deletes or modifies existing exercises).
