# ShaktiKram — Batch 9 Backend Execution Runbook (preparation and execution record)

> **Current checkpoint:** Batch 9A-R1 is recorded below. Reuse the verified archive. The uppercase stack is stopped. OD10 and the Batch 9B approval gate remain open.
>
> **DO NOT EXECUTE** any command below without explicit owner authorization for that stage.
> **Docker status during preparation:** stopped. Zero live commands were executed.
> **Project config verified:** `backend/supabase/config.toml` → `project_id = "shaktikram"`, DB port `55432`, PostgreSQL `major_version = 17`, container name `supabase_db_shaktikram`.
> **No credentials embedded.** Never commit backup files into Git.

---

## H2 — Backup & OD-10 Verification Procedure (Binary-Safe PowerShell)

**Coverage:** Logical `pg_dump -Fc` covers `public` schema, application tables, functions, triggers, constraints, and data. **NOT covered** by a DB-only dump: Supabase Storage `media` bucket (use `GET /api/v1/backup/export?include_media=true`), unsynced local phone SQLite records, `.env` secrets, and other Docker volumes.

```powershell
# [READ-ONLY] 1. Start existing Supabase stack only when authorized (outside sandbox)
docker inspect -f '{{.Name}} {{.Id}} {{.State.Status}}' 03dd51db2120
# Owner already started this retained database. Do not start the old stack as a group.

# [READ-ONLY] 2. Confirm exact container & PostgreSQL version (must be PG 17, shaktikram)
docker ps --filter "name=supabase_db_shaktikram" --format "{{.Names}} {{.Image}} {{.Status}}"
docker exec supabase_db_shaktikram psql -U postgres -d postgres -c "select current_database(), version(), (select count(*) from public.workout_sessions) as sessions;"

# [BACKUP — WRITES OUTSIDE REPO] 3. Create binary-safe custom-format dump inside container, then docker cp
$stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
$backupDir = 'D:\ShaktiKram_Backups'   # Adjust to owner-chosen non-Git path
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
$containerTmp = "/tmp/pfs_$stamp.dump"
$localDump = Join-Path $backupDir "pfs_$stamp.dump"

docker exec supabase_db_shaktikram pg_dump -Fc --no-owner --schema=public -U postgres -d postgres -f $containerTmp
if ($LASTEXITCODE -ne 0) { throw "pg_dump failed: exit=$LASTEXITCODE" }
docker cp "supabase_db_shaktikram:$containerTmp" $localDump
if ($LASTEXITCODE -ne 0) { throw "docker cp failed: exit=$LASTEXITCODE" }
docker exec supabase_db_shaktikram rm -f $containerTmp

# [READ-ONLY] 4. Verify non-empty, inspect TOC, record SHA-256
(Get-Item $localDump).Length
docker cp $localDump "supabase_db_shaktikram:/tmp/verify.dump"
docker exec supabase_db_shaktikram pg_restore -l /tmp/verify.dump | Select-Object -First 30
if ($LASTEXITCODE -ne 0) { throw "pg_restore -l failed: exit=$LASTEXITCODE" }
docker exec supabase_db_shaktikram rm -f /tmp/verify.dump
$srcHash = (Get-FileHash -Algorithm SHA256 $localDump).Hash
"$srcHash  pfs_$stamp.dump" | Set-Content "$localDump.sha256"
Write-Host "BACKUP_SHA256=$srcHash"
```

### OD-10 Owner Confirmation Checklist (ALL required before live migration)
- [ ] Logical backup created (`pg_dump` exit `0`, file non-empty).
- [ ] Archive TOC readable (`pg_restore -l` exit `0`).
- [ ] Backup copied to **independent off-machine storage** (another partition on the same laptop does NOT satisfy OD-10).
- [ ] Destination SHA-256 matches `$srcHash`.
- [ ] Restore compatibility confirmed (`pg_restore` / PG 17).
- [ ] Owner confirms storage location is independently recoverable and authorized.
- [ ] Optional media/config backups confirmed separately (`?include_media=true` / phone SQLite sync).

---

## H3 — Isolated Scratch Migration Validation (No Personal Data)

Use a disposable PG 17 container (`skx_scratch_it09`, never touching `supabase_db_shaktikram` or live volumes).

```powershell
# [SCRATCH ONLY] 1. Verify target container name is distinct, start disposable PG 17
docker run -d --name skx_scratch_it09 -e POSTGRES_PASSWORD=scratch_local_only -e POSTGRES_DB=scratch_pfs postgres:17-alpine
# Wait until ready
docker exec skx_scratch_it09 pg_isready -U postgres -d scratch_pfs

# [SCRATCH ONLY] 2. Apply schema (existing migrations in order) + candidate draft
# Copy docs/drafts/phase_f/intelligence_additive_columns_v2.sql.draft -> /tmp/mig.sql
docker cp 'F:\Projects\ShaktiKram\docs\drafts\phase_f\intelligence_additive_columns_v2.sql.draft' skx_scratch_it09:/tmp/mig.sql
# After initializing baseline schema (not live data!):
docker exec skx_scratch_it09 psql -U postgres -d scratch_pfs -v ON_ERROR_STOP=1 -f /tmp/mig.sql
# Run twice to verify idempotency:
docker exec skx_scratch_it09 psql -U postgres -d scratch_pfs -v ON_ERROR_STOP=1 -f /tmp/mig.sql
```

### Scratch SQL Assertions (controlled synthetic rows only)
```sql
-- 1. Columns exist with expected types & nullability
select table_name, column_name, data_type, is_nullable
  from information_schema.columns
 where table_schema = 'public'
   and ((table_name = 'exercises' and column_name = 'type_confirmed_at')
     or (table_name = 'daily_checkins' and column_name in ('occurred_at', 'tz_offset_minutes')));

-- 2. Valid null/null and boundary offsets (-840, +840) succeed; half-pairs and -841/+841 fail
--    (run inside rollback transactions in scratch!)
--    Expected: null/null OK, set/-840 OK, set/+840 OK, set/null FAIL (23514), null/0 FAIL (23514), set/841 FAIL (23514).

-- 3. Dynamic payload check & pull serialization accept new keys AND legacy payloads
select pfs_check_payload_keys('exercises', '{"name":"x","type_confirmed_at":"2026-12-24T00:00:00Z"}'::jsonb);
select pfs_check_payload_keys('daily_checkins', '{"local_date":"2026-12-24","occurred_at":"2026-12-24T00:00:00Z","tz_offset_minutes":330}'::jsonb);
select pfs_check_payload_keys('daily_checkins', '{"local_date":"2026-12-24","energy":4}'::jsonb); -- legacy OK
```

```powershell
# [CLEANUP — SCRATCH ONLY] Never use broad docker prune!
docker stop skx_scratch_it09  # preserve the container and volume
```

---

## H4 ? Batch 9B production procedure (owner approval required)

Batch 9A technical rehearsal is complete. The owner reports the USB transfer complete. OD10 verification is pending destination path, byte count and matching SHA-256. Use the existing A3 archive and recorded digest below. Schedule a maintenance window, pause every writer and phone sync, record pending queue state and retain legacy capabilities. Obtain explicit approval for both migrations. The following blocks are for that future window only. Use the same PowerShell session.

```powershell
$ErrorActionPreference = 'Stop'
Set-Location 'F:\Projects\ShaktiKram\backend'
$live = '03dd51db2120d32ee0a5bb3b285b71ca6505955b559b96c7126851ff1a85b70d'
$c = (docker inspect $live | ConvertFrom-Json)[0]
if ($c.Name -cne '/supabase_db_shaktikram' -or $c.State.Status -ne 'running' -or
    $c.NetworkSettings.Ports.'5432/tcp'.HostPort -notcontains '55432' -or
    @($c.Mounts | Where-Object {$_.Name -ceq 'supabase_db_shaktikram' -and $_.Destination -eq '/var/lib/postgresql/data'}).Count -ne 1) { throw 'Target mismatch' }
function Read-Live([string]$query) {
    $rows = docker exec -e PGOPTIONS=-cdefault_transaction_read_only=on $live psql -XAt -v ON_ERROR_STOP=1 -U postgres -d postgres -c $query
    if ($LASTEXITCODE) { throw 'Read-only check failed' }
    $rows
}
$dir = 'supabase/migrations'
$types = '20261215000100'
$v2 = '20261224000100'
$draft = '../docs/drafts/phase_f/intelligence_additive_columns_v2.sql.draft'
$dest = Join-Path $dir ($v2 + '_intelligence_additive_columns.sql')
$hash = 'B53D208F1E7350D986C19761B453CD4F7EE0B5009EB0CBFDEFD5689DDDD7E3B3'
if ((Get-FileHash $draft).Hash -ne $hash -or (Get-FileHash "$dir/${types}_exercise_types.sql").Hash -ne '7FAB60FCF44E2DB6124B7D39E8F929094FADD437703ECBDE1127D1BB915DADEA') { throw 'Unrehearsed migration bytes' }
$ledger = @(Read-Live 'select version from supabase_migrations.schema_migrations order by version')
$repo = @(Get-ChildItem $dir -Filter *.sql | ForEach-Object {$_.Name.Split('_')[0]})
$difference = @(Compare-Object $ledger $repo)
if ($ledger.Count -ne 34 -or $ledger[-1] -ne '20261211000200' -or $difference.Count -ne 1 -or $difference[0].SideIndicator -ne '=>' -or $difference[0].InputObject -ne $types) { throw 'Reconcile inventory before proceeding' }
$counts = 'select (select count(*) from exercises),(select count(*) from daily_checkins),(select count(*) from sets),(select count(*) from workout_sessions),(select count(*) from personal_records),(select count(*) from exercise_muscles)'
$before = Read-Live $counts
[IO.File]::Copy((Resolve-Path $draft).Path, (Join-Path (Get-Location) $dest), $false)
if ((Get-FileHash $dest).Hash -ne $hash) { throw 'Staged checksum mismatch' }
supabase db push --workdir . --dry-run
if ($LASTEXITCODE) { throw 'Preview failed' }
```

Review the preview. It must list exactly the exercise-types migration followed by 20261224000100_intelligence_additive_columns.sql. A different ledger, reservation, staged file or preview requires reconciliation before applying. CLI v3.0.0 defaults to the local project. Do not use a linked target.

```powershell
supabase db push --workdir .
if ($LASTEXITCODE) { throw 'Keep writers paused and inspect actual ledger before any retry' }
$after = @(Read-Live 'select version from supabase_migrations.schema_migrations order by version')
if (@(Compare-Object $after ($ledger + @($types,$v2))).Count -or (Read-Live $counts) -ne $before) { throw 'Ledger or row-count mismatch' }
Read-Live "select count(*) filter(where exercise_type <> 'weighted' or type_confirmed_at is not null) from exercises"
Read-Live 'select count(*) from daily_checkins where occurred_at is not null or tz_offset_minutes is not null'
Read-Live "select table_name,column_name,data_type,is_nullable,column_default from information_schema.columns where table_schema='public' and (table_name,column_name) in (('exercises','exercise_type'),('exercises','type_confirmed_at'),('sets','duration_s'),('daily_checkins','occurred_at'),('daily_checkins','tz_offset_minutes')) order by 1,2"
Read-Live "select conname,pg_get_constraintdef(oid),convalidated from pg_constraint where connamespace='public'::regnamespace and conname in ('ck_exercises_exercise_type_values','ck_sets_duration_nonnegative','ck_personal_records_kind_values','ck_daily_checkins_occurred_pair','ck_daily_checkins_tz_offset') order by 1"
Read-Live "select proname,pg_get_function_identity_arguments(oid) from pg_proc where pronamespace='public'::regnamespace and proname in ('pfs_check_payload_keys','pfs_insert_json','pfs_update_json','api_pull_changes','api_apply_operations','api_recompute_records') order by 1"
```

Require zero for both historical anomaly counts. Check all five columns and validated constraints against the rehearsed SQL, and all six named RPC/helper entries. Keep the phone offline until these checks pass. Follow H5 and H6 for separately authorized sync and reporting. Pull advances device state; even a pull-only phone check requires synchronization authorization. During recovery keep legacy capabilities and flags disabled, pause writers, inspect ledger and schema, and record the failed stage. Preserve columns, records and archive. Resume only the outstanding approved stage after diagnosis. Escalate any repair or data restore separately.

## H5 — Live Synchronization Verification Plan

- **Phase 1 (Authorized synchronization, legacy client):** With `ServerCapabilities.legacy`, confirm existing pull/push works normally, new columns arrive as `null` without breaking JSON parsing, existing `profile_versions.preferences` keys preserved.
- **Phase 2 (Scratch round-trip — synthetic rows only):** Test explicit `type_confirmed_at`, paired `occurred_at`/`tz_offset_minutes`, standalone `waist`, optional `sex` in `preferences`, explicit `null`, deletion, and conflict versioning.
- **Phase 3 (Owner-authorized live write test — separate approval):** Confirm ONE test record round-trip only when explicitly approved (never bulk-confirm historical exercises, never fabricate check-in timestamps).

---

## H6 — Live Reporting Verification Plan (`GET` & `POST /api/v1/reports/export`)

**Deployment asset check (source-verified):**
- `SKX_INTELLIGENCE_ASSETS_DIR` defaults to `<repo>/application/assets/intelligence/` (frozen IT-02 v1.1).
- If running FastAPI in a container or relocated folder, set `SKX_INTELLIGENCE_ASSETS_DIR` explicitly to the mounted read-only directory containing `method_registry_v1.0.json`, `restriction_config_v1.0.json`, and `disclosures_v1.0.json`.

```powershell
# [REQUIRES LIVE TEST DB] Run existing FastAPI API + export regression tests
Set-Location 'F:\Projects\ShaktiKram\backend\fastapi'
pytest tests/test_api.py tests/test_exports.py -v
Write-Host "LIVE_PYTEST_EXIT=$LASTEXITCODE"
```
**Live smoke checks (after FastAPI starts with read-only `pfs_reader` role):**
1. Unauthenticated `GET` & `POST /api/v1/reports/export` → `401`.
2. Authenticated `GET /api/v1/reports/export?period=monthly&year=2026&month=11&format=pdf` & `xlsx` → `200`, readable PDF/XLSX.
3. Authenticated `POST /api/v1/reports/export` without `intelligence_snapshot` → `200`, equivalent legacy content.
4. Authenticated `POST /api/v1/reports/export` with restricted frozen v1.1 value (e.g. `f14_plateau_and_o3_hgbt` or `m2` `implemented:false`) → `422` (fail-closed!).
5. Malformed / oversized (`>256 KiB`) POST body → `422` / `413`.
6. Note: Populated eligible Intelligence snapshot rendering is verified in isolated test-only policy (`tests/test_intelligence_reporting.py`, already **5/5 passed**); never bypass production IT-02 v1.1 restrictions on live service.

**Batch 7 `as_of_utc` timezone note (flagged, no code change now):**
`reports_screen.dart` maps local `range.$2` directly to `23:59:59Z` and clamps to `nowUtc` only for in-progress periods. For completed historical periods in IST (`UTC+05:30`), `23:59:59Z` is 5.5 hours past local midnight; review before enabling historical Intelligence report exports.

## Batch 9A execution checkpoint (2026-12-24)

**Identity hold.** H2 and H3 above are historical preparation. Resume only after the owner identifies the authoritative application endpoint and volume or authorizes a separate read-only inspection of the stopped environment. Leave both volumes in place.

**Recovered Antigravity evidence.** The runbook and v2 draft exist. The inspected backup locations yielded historical archives and December 10 backup directories. No Batch 9A dump, checksum, successful restore transcript, scratch migration result or synchronization result was established. Prior Batch 6.3 application evidence remains available. The owner reported resolving Docker startup and creating no additional VHDX backup.

**Codex observations.** Docker context was desktop-linux. Both containers use Supabase PostgreSQL image 17.11.0.018. Each mounts its own same-case named volume at /var/lib/postgresql/data.

| Container | Container ID prefix | Observed state |
|---|---|---|
| supabase_db_ShaktiKram | 348d89ef5011 | Healthy, published 54322, SQL server 17.11 |
| supabase_db_shaktikram | 03dd51db2120 | Exited, configured project shaktikram and port 55432 |

Using default_transaction_read_only=on, postgres measured 11,695,795 database bytes and contained zero public tables. Across all three connectable databases (postgres, _supabase, storage_vectors), public table counts were 0, 2 and 0 respectively. No database had public.exercises, daily_checkins, profile_versions, workout_sessions or supabase_migrations.schema_migrations. The direct migration-history statement failed with undefined relation. Application row counts and IT-09 column state therefore remain unverified for the authoritative source. This establishes an identity mismatch, with no evidence identifying a live schema change.

A1 engine and current database availability verified. A2 blocked on source identity. A3/A4 blocked, A5 partial (procedure prepared, OD10 pending), A6/A7 blocked, A8 documented. No matching scratch container or named volume found. Draft SHA-256 B53D208F1E7350D986C19761B453CD4F7EE0B5009EB0CBFDEFD5689DDDD7E3B3. No dump or migration exit code, constraint or sync passes, repeat execution or restore rehearsal available. The public-only backup procedure excludes other schemas, cluster roles, media objects, unsynced phone data, configuration, secrets and other volumes.

After a verified A3/A4, use the exact recorded archive path and digest. Owner selects an independent destination and runs the following locally. An existing destination file causes the copy to fail.

```powershell
$archive = '<exact verified A3 archive path>'
$expected = '<recorded A3 SHA-256>'
$destination = Join-Path '<independent off-machine destination directory>' (Split-Path $archive -Leaf)
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256 -ErrorAction Stop).Hash -ne $expected) { throw 'Source checksum mismatch' }
[IO.File]::Copy($archive, $destination, $false)
if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256 -ErrorAction Stop).Hash -ne $expected) { throw 'Destination checksum mismatch' }
```

Tracker entry I-17 records the identity hold. Official milestones 20/24 (83.3%), IT-12 open, Batch 9B blocked.

## Batch 9A-R1 execution result (2026-12-24 UTC)

**I-17 resolved.** The owner started the original lowercase database independently and stopped the uppercase stack. Codex verified the retained PGDATA mount, repository project, port, prior initialization and database contents. The lowercase container uses restart policy unless-stopped and network supabase_network_shaktikram. Its wrapper prepares configuration and invokes the PostgreSQL entrypoint. Prior logs show initialization skipped. No additional startup was needed.

**Verified source:** container 03dd51db2120d32ee0a5bb3b285b71ca6505955b559b96c7126851ff1a85b70d, volume supabase_db_shaktikram, postgres at localhost:55432, PG 17.11, database size 18,962,099 bytes. Read-only aggregates below include retained soft-deleted rows.

| Public table | Rows | Latest updated_at (UTC, whole seconds) |
|---|---:|---|
| exercises | 151 | 2026-12-08 10:57:50 |
| daily_checkins | 4 | 2026-12-13 17:35:32 |
| profile_versions | 2 | 2026-12-10 11:32:17 |
| sets | 280 | 2026-12-15 19:26:32 |
| personal_records | 64 | 2026-12-15 02:15:39 |
| workout_sessions | 46 | 2026-12-15 02:15:38 |

The source has 61 public tables and 34 ledger entries from 20261106000100 through 20261211000200. The only repository-only version is 20261215000100_exercise_types. Live exercises.exercise_type and all three proposed IT-09 columns are absent. The scratch results below validate the additive draft on that exact baseline. They do not establish exercise-type semantics on a baseline containing the pending migration.

**A3/A4.** Existing historical dumps predated the source changes and lacked current verification. Created D:\ShaktiKram_Backups\pfs_20261224T043934Z.dump at 04:39:34 UTC using PostgreSQL/pg_dump 17.11, custom public-schema archive, exit 0. Host size 601,528 bytes. Source and host SHA-256 B6DE967CC3447DF6B7F1D443257C82E45186DE2C1AE4ECF1B06546A341548C6B; adjacent .sha256 retained. Compatible pg_restore listing succeeded with 61 tables, 61 table-data entries and 74 functions. Schema-only SQL extracted from the matching archive restored transactionally with original grants into scratch. Used the existing template public schema, source auth.uid(), API and reporting roles, btree_gist and pgcrypto. Verified 74/74 public definitions individually with normalized line endings, identical policy and application table-grant checks, 61 RLS-enabled tables and 121 policies. No personal table data was restored. No full-data rehearsal. Excludes global roles, non-public schemas (including auth accounts and migration history), external media, phone-only data, configuration, secrets and other volumes.

**A5 / OD10 pending.** Owner chooses independently recoverable off-machine storage. Run locally after replacing the directory placeholder. Preserve the source and verify the destination before signing off.

```powershell
$src = 'D:\ShaktiKram_Backups\pfs_20261224T043934Z.dump'
$dst = Join-Path '<independent off-machine directory>' (Split-Path $src -Leaf)
[IO.File]::Copy($src, $dst, $false)
if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256 -ErrorAction Stop).Hash -ne 'B6DE967CC3447DF6B7F1D443257C82E45186DE2C1AE4ECF1B06546A341548C6B') { throw 'Destination checksum mismatch' }
```

**A6/A7.** Scratch skx_scratch_it09 (4d4a00fc516a), same local 17.11 image, network none, no source mounts, database scratch_pfs, cluster /tmp/b9pg retained in container. Loaded 56 synchronization registry definitions (configuration metadata). Only synthetic application rows. Verified draft intelligence_additive_columns_v2.sql.draft SHA-256 B53D208F1E7350D986C19761B453CD4F7EE0B5009EB0CBFDEFD5689DDDD7E3B3 before execution. Both applications exited 0. Passed 8/8 pair and range cases and 5/5 schema, historical preservation and existing definition checks. No revision needed.

The real api_apply_operations and api_pull_changes exercised dynamic key checking, inserts, updates, acknowledgements, duplicate replay, cross-device stale conflict, deletion, versioned preferences, standalone waist, additive timestamp round-trips, half-pair rejection and explicit clears. Passed 16/16 owner synchronization assertions and 5/5 security checks (direct write denied, non-owner RLS, non-owner push/pull denied, anonymous push denied). Authenticated roles used synthetic claim context and the source auth.uid() implementation. Token issuance and HTTP were outside this rehearsal. Batch 6.3 client evidence reused.

**A8.** Updated module and master tracker I-17. Lowercase DB running, uppercase DB stopped, scratch cluster cleanly shut down and container stopped. No live writes or migrations by Codex. Batch 9B remains gated on OD10, disposition of the missing exercise-types prerequisite, and explicit authorization. Official milestones 20/24, IT-12 open.

## Combined migration rehearsal and rollout gate

Source ledger compared with all repository migration versions. Exactly one repository migration is pending, 20261215000100_exercise_types.sql (SHA-256 7FAB60FCF44E2DB6124B7D39E8F929094FADD437703ECBDE1127D1BB915DADEA). Apply exercise types first and the approved Intelligence v2 draft second. The first migration adds a weighted default and five allowed types, nullable set duration, wider PR kinds, revised analytics/views and validation/recompute functions. Installing the functions does not invoke a PR recomputation. Historical weighted classification carries no owner confirmation. The second migration adds the three nullable columns and two check-in constraints. Neither changes SQLite version or requires immediate capability activation.

**Scratch execution evidence (2026-12-24).** Existing container 4d4a00fc516a, network none, no live mounts. Created scratch_sequence from template0, populated schema-only from the verified archive, loaded 56 registry metadata entries and reproduced the source postgres global function default ACL (PUBLIC execute revoked) alongside the archived public ACLs. Confirmed a clean baseline before synthetic inserts. Both migrations and both repeat executions returned 0; expected IF EXISTS notices only. Historical exercise/check-in row snapshots matched after excluding new fields; weighted and unconfirmed, no timestamp backfill. Half-pair rejected. Recompute wrapper/internal function grants matched expectations. Repository 99_app_exercise_type_payloads.test.sql passed all 11 assertions under authenticated owner context. Additional RPC checks passed 3/3 (legacy create, explicit type plus confirmation/ack/pull, metadata edit retaining confirmation) and non-owner checks 2/2 (RLS and denied recompute). Rollback discarded the RPC fixtures. Unaffected boundary and sync coverage is recorded in Batch 9A-R1. No personal table data was loaded.

## Batch 9B partial execution note (2026-12-24)

- **Blocked on host:** Docker Engine pipe (`npipe:////./pipe/dockerDesktopLinuxEngine`) unreachable; live `supabase_db_shaktikram` preflight, H4 migration execution, post-migration DB checks, live sync checks, and DB-backed `pytest tests/test_api.py tests/test_exports.py` are **pending**.
- **Completed independently:**
  - `SKX_INTELLIGENCE_ASSETS_DIR` wired in `backend/fastapi/app/core/config.py`, `app/reports/intelligence.py`, and `.env.example`; `pytest tests/test_intelligence_reporting.py -v` **5/5 passed (`PYTEST_EXIT=0`)**.
  - Catalogue correction dry-run (`ex_0008`/`ex_0007`/`ex_0009` via `TrainingManagementService.updateExercise`) verified in `application/test/intelligence/batch9b_catalogue_corrections_test.dart`: **1/1 passed (`CAT_TEST_EXIT=0`)**.
  - Draft v2 deliberately NOT pre-staged in `backend/supabase/migrations/` (preserves H4's `difference.Count == 1` guard until owner approves maintenance window & checksum-unverified USB backup).
- **Owner actions required to finish Batch 9B:** Start Docker Desktop + lowercase `supabase_db_shaktikram`, explicitly approve the maintenance window + USB backup acceptance, run H4 + H5 + H6 (after staging `20261224000100_intelligence_additive_columns.sql`), and separately authorize applying the 3 `updateExercise` calls in production.

## Batch 9B completion record (2026-12-24)

- **Migrations executed (`PUSH_EXIT=0`):** `20261215000100_exercise_types.sql` and `20261224000100_intelligence_additive_columns.sql` applied to lowercase `supabase_db_shaktikram` (`127.0.0.1:55432`); ledger `34 → 36`; all 8 row counts identical; `EX_ANOMALY=0`, `CI_ANOMALY=0`; 5/5 constraints validated; 6/6 RPCs & 4/4 RLS flags verified.
- **H5 (`H5_EXIT=0`, `ROLLBACK` only):** Dynamic payload validation, `to_jsonb` pull serialization, half-pair rejection, and `-840`/`+840` boundaries passed.
- **H6 (`REPORT_PYTEST_EXIT=0` on isolated `pfs_test`):** `pytest tests/test_api.py tests/test_exports.py -v` **21/21 passed** (`pfs_reader` restored to `NOLOGIN`); prior `test_intelligence_reporting.py` **5/5 passed**.
- **Catalogue corrections (`APPLY_EXIT=0`, `api_apply_operations` as owner device `46a6d80d-f590-46dc-b980-fa03cf79337d`):** `rev 4143` (`ex_0008` `leg_curl_machine`), `rev 4144` (`lower_abs` soft-delete), `rev 4145` (`ex_0007` `isolation`), `rev 4146` (`ex_0009` `Dumbbell shrugs` + `dumbbell`); `ex_0003` (`rev 2421`) & `ex_0129` (`rev 2212`) untouched; PRs & `type_confirmed_at = NULL` preserved.
- **OD-10:** USB backup owner-accepted for this window; destination checksum remains **unverified**. All 7 feature flags remain `false`; `ServerCapabilities.legacy` default; Batch 10 ready pending authorization.
