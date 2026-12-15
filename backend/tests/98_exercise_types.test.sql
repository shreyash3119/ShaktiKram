-- Exercise types: bodyweight, timed, assisted and weighted-bodyweight work in views, records, trends and suggestions; old payloads still work.
begin;
create function t98_ex(p_key text, p_name text, p_type text default 'weighted') returns uuid language plpgsql as $$
declare id uuid := md5('t98:' || p_key)::uuid;
begin
  insert into exercises (id, name, category, exercise_type) values (id, p_name, 'compound', p_type);
  return id;
end $$;
-- One completed session with one exercise. Set json: w = weight_kg, r = reps, d = duration_s (a missing key means NULL).
create function t98_sess(p_ex uuid, p_date date, p_sets jsonb) returns uuid language plpgsql as $$
declare s uuid := gen_random_uuid(); se uuid := gen_random_uuid(); e jsonb; n int := 0;
begin
  insert into workout_sessions (id, occurred_at, ended_at, local_date, tz_offset_minutes, status)
  values (s, (p_date::text || 'T12:00:00Z')::timestamptz, (p_date::text || 'T13:00:00Z')::timestamptz, p_date, 330, 'completed');
  insert into session_exercises (id, session_id, exercise_id, position) values (se, s, p_ex, 1);
  for e in select * from jsonb_array_elements(p_sets) loop
    n := n + 1;
    insert into sets (session_exercise_id, set_number, weight_kg, reps, duration_s, occurred_at, local_date, tz_offset_minutes)
    values (se, n, (e ->> 'w')::numeric, (e ->> 'r')::int, (e ->> 'd')::int,
            (p_date::text || 'T12:30:00Z')::timestamptz + (n || ' minutes')::interval, p_date, 330);
  end loop;
  return s;
end $$;

-- ===== security of the new objects =====
do $$ begin
  assert has_function_privilege('authenticated', 'api_recompute_records(uuid,uuid[])', 'execute') and not has_function_privilege('anon', 'api_recompute_records(uuid,uuid[])', 'execute');
  assert not has_function_privilege('authenticated', 'pfs_recompute_records(uuid[])', 'execute'), 'internal recompute stays closed';
  assert not has_function_privilege('authenticated', 'pfs_add_pr(uuid,text,numeric,numeric,integer,numeric,uuid,uuid,date,boolean)', 'execute');
  assert has_function_privilege('authenticated', 'pfs_set_volume(text,numeric,integer)', 'execute') and has_function_privilege('pfs_reader', 'pfs_set_e1rm(text,numeric,integer)', 'execute'), 'views can call the type helpers';
  perform t_expect_error($q$insert into exercises (name, exercise_type) values ('Bad type (t98)', 'foo')$q$, 'ck_exercises_exercise_type_values');
  assert (select exercise_type from exercises where id = md5('seed-ex-1')::uuid) = 'weighted', 'existing exercises are weighted by default';
end $$;

-- ===== analytics and records =====
do $$
declare
  pu uuid := t98_ex('pu', 'Pull-ups (t98)', 'bodyweight'); pl uuid := t98_ex('pl', 'Plank (t98)', 'duration');
  ad uuid := t98_ex('ad', 'Assisted dips (t98)', 'assisted'); ad2 uuid := t98_ex('ad2', 'Assisted rows (t98)', 'assisted');
  wb uuid := t98_ex('wb', 'Weighted pull-ups (t98)', 'weighted_bodyweight');
  bn uuid := t98_ex('bn', 'Bench (t98)', 'weighted'); zr uuid := t98_ex('zr', 'Zero kg (t98)', 'weighted'); dp uuid := t98_ex('dp', 'Dips (t98)', 'bodyweight');
  tb uuid := t98_ex('tb', 'Trend bodyweight (t98)', 'bodyweight'); td uuid := t98_ex('td', 'Trend timed (t98)', 'duration'); ta uuid := t98_ex('ta', 'Trend assisted (t98)', 'assisted');
  rc uuid := t98_ex('rc', 'Recompute pull-ups (t98)', 'weighted');
  s1 uuid; s2 uuid; s3 uuid; p3 uuid; a3 uuid; x1 uuid; x2 uuid; w2 uuid; w3 uuid; b1 uuid; b2 uuid; z1 uuid; d1 uuid; rc2 uuid;
  r record; j jsonb; x jsonb; n1 integer; n2 integer; fp1 text; fp2 text; rec_before integer;
begin
  -- bodyweight pull-ups: 6, 8, 12 reps in one set
  s1 := t98_sess(pu, '2026-10-01', '[{"r":6},{"r":6},{"r":6}]');
  s2 := t98_sess(pu, '2026-10-08', '[{"r":8},{"r":8},{"r":7}]');
  s3 := t98_sess(pu, '2026-10-15', '[{"r":12},{"r":10},{"r":9}]');
  -- timed plank: 30, 45, 60 seconds, no reps
  perform t98_sess(pl, '2026-10-02', '[{"d":30},{"d":30},{"d":30}]');
  perform t98_sess(pl, '2026-10-09', '[{"d":45},{"d":40},{"d":40}]');
  p3 := t98_sess(pl, '2026-10-16', '[{"d":60},{"d":50},{"d":50}]');
  -- assisted dips: assistance 40, 30, 20 kg
  perform t98_sess(ad, '2026-10-03', '[{"w":40,"r":8},{"w":40,"r":8},{"w":40,"r":8}]');
  perform t98_sess(ad, '2026-10-10', '[{"w":30,"r":8},{"w":30,"r":8},{"w":30,"r":8}]');
  a3 := t98_sess(ad, '2026-10-17', '[{"w":20,"r":8},{"w":20,"r":8},{"w":20,"r":8}]');
  -- assisted rows: 0 is "recorded as zero", a missing assistance is "not recorded"
  x1 := t98_sess(ad2, '2026-10-05', '[{"w":10,"r":8}]');
  x2 := t98_sess(ad2, '2026-10-12', '[{"w":0,"r":8},{"r":8}]');
  -- weighted pull-ups: nothing added, then +5, then +10
  perform t98_sess(wb, '2026-10-04', '[{"r":10},{"r":10},{"r":10}]');
  w2 := t98_sess(wb, '2026-10-11', '[{"w":5,"r":8},{"w":5,"r":8},{"w":5,"r":8}]');
  w3 := t98_sess(wb, '2026-10-18', '[{"w":10,"r":6},{"w":10,"r":6},{"w":10,"r":6}]');
  -- weighted bench, unchanged rules
  b1 := t98_sess(bn, '2026-10-07', '[{"w":60,"r":10},{"w":60,"r":10},{"w":60,"r":10}]');
  b2 := t98_sess(bn, '2026-10-14', '[{"w":62.5,"r":8},{"w":62.5,"r":8},{"w":62.5,"r":8}]');
  -- 0 versus NULL
  z1 := t98_sess(zr, '2026-10-06', '[{"w":0,"r":10}]');
  d1 := t98_sess(dp, '2026-10-06', '[{"w":0,"r":5},{"r":5}]');
  -- trends (recent dates so they fall inside the 56-day window)
  perform t98_sess(tb, pfs_local_today() - 21, '[{"r":6}]'); perform t98_sess(tb, pfs_local_today() - 14, '[{"r":8}]');
  perform t98_sess(tb, pfs_local_today() - 7, '[{"r":10}]'); perform t98_sess(tb, pfs_local_today() - 1, '[{"r":12}]');
  perform t98_sess(td, pfs_local_today() - 21, '[{"d":30}]'); perform t98_sess(td, pfs_local_today() - 14, '[{"d":40}]');
  perform t98_sess(td, pfs_local_today() - 7, '[{"d":50}]'); perform t98_sess(td, pfs_local_today() - 1, '[{"d":60}]');
  perform t98_sess(ta, pfs_local_today() - 21, '[{"w":40,"r":8}]'); perform t98_sess(ta, pfs_local_today() - 14, '[{"w":30,"r":8}]');
  perform t98_sess(ta, pfs_local_today() - 7, '[{"w":25,"r":8}]'); perform t98_sess(ta, pfs_local_today() - 1, '[{"w":20,"r":8}]');
  -- an exercise first logged as weighted at 0 kg, reclassified further down
  perform t98_sess(rc, '2026-09-01', '[{"w":0,"r":6},{"w":0,"r":6}]');
  rc2 := t98_sess(rc, '2026-09-08', '[{"w":0,"r":9},{"w":0,"r":8}]');
  set constraints all immediate; set constraints all deferred;

  -- bodyweight: the sets are visible, reps are the measure, there is no kg volume and no 1RM
  assert (select count(*) from v_working_sets where exercise_id = pu) = 9, 'bodyweight sets are not hidden';
  select * into r from v_exercise_session_best where session_id = s3;
  assert r.exercise_type = 'bodyweight' and r.max_reps = 12 and r.total_reps = 31 and r.volume_kg is null and r.best_e1rm_kg is null and r.top_weight_kg is null,
    format('bodyweight session: %s', to_jsonb(r));
  assert (select volume_kg from v_session_summary where session_id = s3) = 0 and (select total_reps from v_session_summary where session_id = s3) = 31
     and (select bodyweight_reps from v_session_summary where session_id = s3) = 31 and (select duration_total_s from v_session_summary where session_id = s3) = 0, 'reps are counted, kg volume stays 0';
  select * into r from v_exercise_session_stats where session_id = s3 and exercise_id = pu;
  assert r.volume_kg is null and r.max_reps = 12 and r.prev_max_reps = 8 and r.prev_session_id = s2, format('stats with previous session: %s', to_jsonb(r));
  assert (select volume_kg from v_weekly_exercise_volume where exercise_id = pu and week_start = '2026-10-12') is null, 'weekly kg volume is null for bodyweight';
  assert not exists (select 1 from personal_records where session_id = s1), 'the first session only sets the baseline';
  select * into r from personal_records where session_id = s2 and exercise_id = pu;
  assert r.kind = 'max_reps' and r.value = 8 and r.previous_value = 6 and r.set_id is not null, format('6 to 8 reps: %s', to_jsonb(r));
  select * into r from personal_records where session_id = s3 and exercise_id = pu;
  assert r.kind = 'max_reps' and r.value = 12 and r.previous_value = 8, 'a pull-up exercise going from 6 to 12 reps shows progress';
  assert (select count(*) from personal_records where exercise_id = pu) = 2, 'no weight records for bodyweight work';

  -- timed: seconds are the measure
  select * into r from v_exercise_session_best where session_id = p3;
  assert r.exercise_type = 'duration' and r.max_duration_s = 60 and r.total_duration_s = 160 and r.total_reps = 0 and r.volume_kg is null, format('timed session: %s', to_jsonb(r));
  assert (select duration_total_s from v_session_summary where session_id = p3) = 160 and (select volume_kg from v_session_summary where session_id = p3) = 0, 'seconds are not added to kg';
  assert (select array_agg(value order by value) from personal_records where exercise_id = pl and kind = 'max_duration_s') = array[45.00, 60.00], 'longest hold records';
  assert (select previous_value from personal_records where exercise_id = pl and value = 60) = 45 and (select count(*) from personal_records where exercise_id = pl) = 2;
  perform t_expect_error(format($q$insert into sets (session_exercise_id, set_number, reps, occurred_at, local_date, tz_offset_minutes)
    select id, 9, 5, now(), ((now() at time zone 'UTC') + interval '330 minutes')::date, 330 from session_exercises where session_id = %L$q$, p3), 'needs duration_s');
  perform t_expect_error(format($q$insert into sets (session_exercise_id, set_number, duration_s, occurred_at, local_date, tz_offset_minutes)
    select id, 9, -1, now(), ((now() at time zone 'UTC') + interval '330 minutes')::date, 330 from session_exercises where session_id = %L$q$, p3), 'ck_sets_duration_nonnegative');

  -- assisted: less assistance is progress
  select * into r from v_exercise_session_best where session_id = a3;
  assert r.exercise_type = 'assisted' and r.min_assistance_kg = 20 and r.volume_kg is null and r.top_weight_kg is null and r.best_e1rm_kg is null and r.total_reps = 24, format('assisted session: %s', to_jsonb(r));
  assert (select array_agg(value order by value desc) from personal_records where exercise_id = ad and kind = 'min_assistance') = array[30.00, 20.00], 'min_assistance records fall';
  assert (select previous_value from personal_records where exercise_id = ad and value = 20) = 30 and (select count(*) from personal_records where exercise_id = ad) = 2, 'lower is better, earlier value is higher';
  -- 0 is a recorded zero (counts), NULL is ignored (but the set is still visible)
  assert (select count(*) from v_working_sets where exercise_id = ad2) = 3, 'a set without assistance is still visible';
  select * into r from v_exercise_session_best where session_id = x2;
  assert r.min_assistance_kg = 0, 'zero assistance is recorded as zero';
  select * into r from personal_records where session_id = x2 and exercise_id = ad2;
  assert r.kind = 'min_assistance' and r.value = 0 and r.previous_value = 10, format('zero assistance record: %s', to_jsonb(r));

  -- weighted bodyweight: added load
  select * into r from v_exercise_session_best where session_id = w3;
  assert r.top_weight_kg = 10 and r.best_e1rm_kg = 12 and r.volume_kg = 180 and r.exercise_type = 'weighted_bodyweight', format('weighted bodyweight: %s', to_jsonb(r));
  assert (select volume_kg from v_session_summary where session_id = w3) = 180 and (select bodyweight_reps from v_session_summary where session_id = w3) = 18, 'added-load volume, reps counted separately';
  assert (select array_agg(kind order by kind) from personal_records where session_id = w2 and exercise_id = wb) = array['max_added_weight'], 'first added load is a record, no 1RM before there was a load';
  assert (select array_agg(kind order by kind) from personal_records where session_id = w3 and exercise_id = wb) = array['est_1rm', 'max_added_weight'], 'later sessions';
  select * into r from personal_records where session_id = w3 and kind = 'est_1rm' and exercise_id = wb;
  assert r.value = 12 and r.previous_value = 6.33, format('1RM of the added load only: %s', to_jsonb(r));
  assert (select volume_kg from v_exercise_session_best where exercise_id = wb and local_date = '2026-10-04') = 0, 'no added load counts as 0 kg volume';

  -- weighted is unchanged
  select * into r from v_exercise_session_best where session_id = b1;
  assert r.volume_kg = 1800 and r.best_e1rm_kg = 80 and r.top_weight_kg = 60, format('bench: %s', to_jsonb(r));
  assert (select volume_kg from v_exercise_session_best where session_id = b2) = 1500;
  assert (select array_agg(kind order by kind) from personal_records where session_id = b2 and exercise_id = bn) = array['max_weight'], 'weighted record rules unchanged';

  -- NULL and 0 stay distinct
  select * into r from v_exercise_session_best where session_id = z1;
  assert r.volume_kg = 0 and r.top_weight_kg = 0 and r.best_e1rm_kg is null, 'a weighted set at 0 kg has volume 0 (recorded zero)';
  select * into r from v_exercise_session_best where session_id = d1;
  assert r.volume_kg is null and r.top_weight_kg is null and r.total_reps = 10, 'a bodyweight set has no kg volume, 0 or NULL weight alike';
  assert (select count(*) from v_working_sets where exercise_id = dp) = 2, 'both the 0 kg and the NULL set are visible';

  -- trends per type
  select * into r from v_exercise_trends where exercise_id = tb;
  assert r.measure = 'max_reps' and r.signal = 'improving' and r.change_pct = 100.0, format('bodyweight trend: %s', to_jsonb(r));
  select * into r from v_exercise_trends where exercise_id = td;
  assert r.measure = 'max_duration_s' and r.signal = 'improving' and r.change_pct = 100.0, format('timed trend: %s', to_jsonb(r));
  select * into r from v_exercise_trends where exercise_id = ta;
  assert r.measure = 'assistance_kg' and r.signal = 'improving' and r.change_pct = -50.0, format('assisted trend (negative is better): %s', to_jsonb(r));

  -- next-session suggestions per type
  j := pfs_next_targets(array[pu, pl, ad], pfs_local_today());
  select e into x from jsonb_array_elements(j) e where e ->> 'exercise_id' = pu::text;
  assert x ->> 'action' = 'add_reps' and x -> 'suggested_weight_kg' = 'null'::jsonb and (x ->> 'target_reps')::int = 10 and x ->> 'exercise_type' = 'bodyweight', 'bodyweight: reps, never a weight: ' || x::text;
  select e into x from jsonb_array_elements(j) e where e ->> 'exercise_id' = pl::text;
  assert x ->> 'action' = 'add_duration' and (x ->> 'target_duration_s')::int = 55, 'timed: seconds: ' || x::text;
  select e into x from jsonb_array_elements(j) e where e ->> 'exercise_id' = ad::text;
  assert x ->> 'action' = 'add_reps' and (x ->> 'suggested_weight_kg')::numeric = 20 and x ->> 'weight_meaning' = 'assistance_kg', 'assisted: assistance stays 20: ' || x::text;

  -- reclassify and recompute: records are added, nothing is changed or removed, a second run changes nothing
  assert (select count(*) from personal_records where exercise_id = rc and kind = 'best_reps_at_weight') = 1, 'as weighted at 0 kg only a reps-at-weight record exists';
  update exercises set exercise_type = 'bodyweight' where id = rc;
  fp1 := (select md5(string_agg(to_jsonb(ss)::text, ',' order by ss.id)) from sets ss where ss.session_exercise_id in (select id from session_exercises where exercise_id = rc));
  rec_before := (select count(*) from personal_records);
  n1 := pfs_recompute_records(array[rc]);
  assert n1 >= 1, 'recompute wrote the new max_reps record';
  select * into r from personal_records where session_id = rc2 and kind = 'max_reps' and exercise_id = rc;
  assert r.value = 9 and r.previous_value = 6, format('new record after reclassifying: %s', to_jsonb(r));
  assert (select count(*) from personal_records where exercise_id = rc and kind = 'best_reps_at_weight') = 1, 'the old record is kept';
  assert (select count(*) from personal_records) = rec_before + n1;
  n2 := pfs_recompute_records(array[rc]);
  assert n2 = 0, 'recompute is idempotent';
  fp2 := (select md5(string_agg(to_jsonb(ss)::text, ',' order by ss.id)) from sets ss where ss.session_exercise_id in (select id from session_exercises where exercise_id = rc));
  assert fp1 = fp2, 'no set was changed';
end $$;

-- ===== the write API: old payloads still work, new fields are accepted, bad ones are refused =====
create function t98_op(p_seq int, p_entity text, p_action text, p_id uuid, p_payload jsonb default '{}'::jsonb, p_base bigint default null) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('op_id', gen_random_uuid(), 'seq', p_seq, 'entity', p_entity, 'action', p_action, 'record_id', p_id, 'base_rev', p_base, 'payload', p_payload)) $$;
create function t98_try(p_ops jsonb) returns jsonb language sql as $$
  select api_apply_operations('d1111111-0000-0000-0000-000000000001', gen_random_uuid(), p_ops) -> 'data' -> 'results' $$;
grant execute on function t98_op(int, text, text, uuid, jsonb, bigint), t98_try(jsonb) to public;

select set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
set local role authenticated;
select api_claim_owner();
select api_register_device('d1111111-0000-0000-0000-000000000001', 'Test phone', 'mobile');
do $$
declare
  ex_old uuid := md5('t98:api:old')::uuid; ex_dur uuid := md5('t98:api:dur')::uuid; ex_bad uuid := md5('t98:api:bad')::uuid;
  ses uuid := md5('t98:api:ses')::uuid; sx1 uuid := md5('t98:api:sx1')::uuid; sx2 uuid := md5('t98:api:sx2')::uuid; r jsonb;
begin
  r := t98_try(jsonb_build_array(
    t98_op(1, 'exercises', 'upsert', ex_old, jsonb_build_object('name', 'Old payload (t98)')),
    t98_op(2, 'exercises', 'upsert', ex_dur, jsonb_build_object('name', 'Plank API (t98)', 'exercise_type', 'duration')),
    t98_op(3, 'exercises', 'upsert', ex_bad, jsonb_build_object('name', 'Bad type (t98)', 'exercise_type', 'foo')),
    t98_op(4, 'workout_sessions', 'upsert', ses, jsonb_build_object('occurred_at', '2026-10-20T11:00:00Z', 'ended_at', '2026-10-20T12:30:00Z',
      'local_date', '2026-10-20', 'tz_offset_minutes', 330, 'name', 'API', 'status', 'completed')),
    t98_op(5, 'session_exercises', 'upsert', sx1, jsonb_build_object('session_id', ses, 'exercise_id', ex_old, 'position', 1)),
    t98_op(6, 'session_exercises', 'upsert', sx2, jsonb_build_object('session_id', ses, 'exercise_id', ex_dur, 'position', 2)),
    t98_op(7, 'sets', 'upsert', md5('t98:api:set1')::uuid, jsonb_build_object('session_exercise_id', sx1, 'set_number', 1, 'weight_kg', 60, 'reps', 10,
      'occurred_at', '2026-10-20T11:30:00Z', 'local_date', '2026-10-20', 'tz_offset_minutes', 330)),
    t98_op(8, 'sets', 'upsert', md5('t98:api:set2')::uuid, jsonb_build_object('session_exercise_id', sx2, 'set_number', 1, 'duration_s', 30,
      'occurred_at', '2026-10-20T11:40:00Z', 'local_date', '2026-10-20', 'tz_offset_minutes', 330)),
    t98_op(9, 'sets', 'upsert', md5('t98:api:set3')::uuid, jsonb_build_object('session_exercise_id', sx2, 'set_number', 2, 'reps', 5,
      'occurred_at', '2026-10-20T11:41:00Z', 'local_date', '2026-10-20', 'tz_offset_minutes', 330)),
    t98_op(10, 'sets', 'upsert', md5('t98:api:set4')::uuid, jsonb_build_object('session_exercise_id', sx2, 'set_number', 3, 'duration_s', -1,
      'occurred_at', '2026-10-20T11:42:00Z', 'local_date', '2026-10-20', 'tz_offset_minutes', 330))));
  assert (select array_agg(e ->> 'result' order by ord) from jsonb_array_elements(r) with ordinality t(e, ord))
       = array['applied', 'applied', 'rejected', 'applied', 'applied', 'applied', 'applied', 'applied', 'rejected', 'rejected'], 'results: ' || r::text;
  assert r -> 2 ->> 'error_code' = 'validation_failed' and r -> 8 ->> 'error_code' = 'validation_failed' and r -> 9 ->> 'error_code' = 'validation_failed', 'refusals use validation_failed: ' || r::text;
  assert (select exercise_type from exercises where id = ex_old) = 'weighted' and (select exercise_type from exercises where id = ex_dur) = 'duration', 'a payload without exercise_type gets the default';
  assert (select duration_s is null from sets where id = md5('t98:api:set1')::uuid) and (select duration_s from sets where id = md5('t98:api:set2')::uuid) = 30, 'old set payload without duration_s is stored with NULL';
  r := api_recompute_records('d1111111-0000-0000-0000-000000000001', array[ex_old]) -> 'data';
  assert (r ->> 'records_changed')::int >= 0, 'the app can ask for a recompute: ' || r::text;
end $$;
reset role;
rollback;
