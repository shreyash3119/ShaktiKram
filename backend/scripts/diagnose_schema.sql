-- Read-only. Shows whether the running database has what the redesigned app sends. Changes nothing.
-- Run:  Get-Content -Raw backend\scripts\diagnose_schema.sql | docker exec -i supabase_db_shaktikram psql -U postgres -d postgres

\echo '1. Which database is this?'
select current_database() as database, inet_server_port() as port, current_setting('server_version') as postgres;

\echo '2. The columns the Training and Lifestyle redesign need (each should be listed: 4 rows)'
select table_name, column_name, data_type, column_default
from information_schema.columns
where table_schema = 'public'
  and ((table_name = 'split_versions' and column_name in ('always_off_sunday', 'missed_policy', 'stop_shifts_at_week_end'))
    or (table_name = 'personal_targets' and column_name = 'muscle_targets'))
order by table_name, column_name;

\echo '3. Does the field check read the live columns, as the repository version does? (expect t)'
select position('pg_attribute' in pg_get_functiondef('pfs_check_payload_keys(text,jsonb)'::regprocedure)) > 0 as checks_live_columns;

\echo '4. Migrations the Supabase CLI recorded (empty or an error here is normal when files were run by hand)'
select version, name from supabase_migrations.schema_migrations order by version desc limit 6;

\echo '5. The last attempts for split versions'
select seq, action, result, error_code, left(detail::text, 140) as detail, created_at
from sync_operations where entity = 'split_versions' order by created_at desc limit 5;
