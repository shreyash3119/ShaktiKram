/// SQLite schema of the phone database, with one list of statements per version.
///
/// Rules: a new version only ever adds a new list here and a step in `SqfliteLocalStore._upgrade`.
/// Existing statements are never edited, and no migration deletes user data.
const databaseVersion = 6;

/// Version 1 (step 4): records, the outbox and the sync cursor.
const schemaV1 = <String>[
  '''
CREATE TABLE records (
  entity TEXT NOT NULL,
  id TEXT NOT NULL,
  server_rev INTEGER,
  server_data TEXT,
  data TEXT NOT NULL,
  dirty INTEGER NOT NULL DEFAULT 0,
  deleted INTEGER NOT NULL DEFAULT 0,
  local_date TEXT,
  PRIMARY KEY (entity, id)
)''',
  'CREATE INDEX records_by_date ON records (entity, deleted, local_date)',
  '''
CREATE TABLE outbox (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  op_id TEXT NOT NULL UNIQUE,
  entity TEXT NOT NULL,
  action TEXT NOT NULL,
  record_id TEXT,
  base_rev INTEGER,
  client_updated_at TEXT NOT NULL,
  reason TEXT,
  payload TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'pending',
  attempts INTEGER NOT NULL DEFAULT 0,
  error_code TEXT,
  message TEXT
)''',
  'CREATE TABLE sync_state (key TEXT PRIMARY KEY, value TEXT)',
];

/// Version 2 (phase 3): indexed columns for the queries the feature screens need.
/// - `occurred_at` orders event records (sets, check-ins, measurements) newest first without reading every row.
/// - `record_refs` lists the links from a record to other records (`session_id`, `exercise_id`, ...), so "all sets
///   of this session" or "all versions of this plan" is an index lookup.
const migrationV2 = <String>[
  'ALTER TABLE records ADD COLUMN occurred_at TEXT',
  'CREATE INDEX records_by_time ON records (entity, deleted, occurred_at)',
  '''
CREATE TABLE record_refs (
  entity TEXT NOT NULL,
  id TEXT NOT NULL,
  field TEXT NOT NULL,
  ref TEXT NOT NULL,
  PRIMARY KEY (entity, id, field)
)''',
  'CREATE INDEX record_refs_by_ref ON record_refs (entity, field, ref)',
];

/// Version 3 (phase 7): the cache for insights the server calculates (daily briefing, trends, goal progress, ...).
/// One row per cached answer. It holds copies only: dropping a row loses nothing that is not on the server, and it is
/// never part of sync. `payload` is the server's JSON; `fetched_at` is when this phone received it.
const migrationV3 = <String>[
  '''
CREATE TABLE insight_cache (
  key TEXT PRIMARY KEY,
  payload TEXT NOT NULL,
  fetched_at TEXT NOT NULL
)''',
];

/// Version 4 (Stage 5): the files this phone saved from report exports and backups. Local only, never synced.
/// The table holds file names and facts about the files, not their contents; deleting a row never touches the file.
const migrationV4 = <String>[
  '''
CREATE TABLE export_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  label TEXT NOT NULL,
  file_path TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  detail TEXT
)''',
  'CREATE INDEX idx_export_log_created_at ON export_log (created_at)',
];

/// Version 5 (sync recovery): history for refused changes. All additions; no row is changed or removed.
/// - `replaces_op_id`: a retry of a refused change is a new row that points at the refused one, which stays as history.
/// - `resolved_at` / `resolution`: an issue that was settled (accepted, server version kept, or discarded) stops
///   counting but stays on the phone with its original payload.
const migrationV5 = <String>[
  'ALTER TABLE outbox ADD COLUMN replaces_op_id TEXT',
  'ALTER TABLE outbox ADD COLUMN resolved_at TEXT',
  'ALTER TABLE outbox ADD COLUMN resolution TEXT',
  'CREATE INDEX outbox_by_record ON outbox (entity, record_id)',
  'CREATE INDEX outbox_by_replaces ON outbox (replaces_op_id)',
];

/// Version 6 (v1.0.0 reliability): what the workout screen needs to pick up exactly where it was after the app was
/// closed, killed or the phone restarted. One row per running workout. Local only: it is never synced and never part of
/// the outbox. It holds screen state, not workout records (sets and exercises stay in `records`), so losing a row only
/// loses the rest countdown, an unconfirmed draft and the pause start, never a logged set.
const migrationV6 = <String>[
  '''
CREATE TABLE live_workout (
  session_id TEXT PRIMARY KEY,
  current_exercise_id TEXT,
  paused_at TEXT,
  rest_end_at TEXT,
  rest_total_s INTEGER,
  draft_kg TEXT,
  draft_reps TEXT,
  draft_warmup INTEGER,
  note TEXT,
  updated_at TEXT NOT NULL
)''',
];
