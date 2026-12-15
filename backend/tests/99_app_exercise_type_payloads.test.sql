-- The exact payload shapes the Flutter app sends for exercise types (P4 app part), through the write API.
begin;
create function t_op(p_seq int, p_entity text, p_action text, p_id uuid, p_payload jsonb default '{}'::jsonb, p_base bigint default null) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('op_id', gen_random_uuid(), 'seq', p_seq, 'entity', p_entity, 'action', p_action, 'record_id', p_id, 'base_rev', p_base, 'payload', p_payload)) $$;
create function t_try(p_ops jsonb) returns jsonb language sql as $$
  select api_apply_operations('d1111111-0000-0000-0000-000000000001', gen_random_uuid(), p_ops) -> 'data' -> 'results' $$;
grant execute on function t_op(int, text, text, uuid, jsonb, bigint), t_try(jsonb) to public;

select set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-00000000000a', true);
set local role authenticated;
select api_claim_owner();
select api_register_device('d1111111-0000-0000-0000-000000000001', 'Test phone', 'mobile');

do $$
declare
  pu uuid := md5('t99:pu')::uuid; pl uuid := md5('t99:pl')::uuid; bn uuid := md5('t99:bn')::uuid;
  ses uuid := md5('t99:ses')::uuid; sx1 uuid := md5('t99:sx1')::uuid; sx2 uuid := md5('t99:sx2')::uuid; sx3 uuid := md5('t99:sx3')::uuid;
  r jsonb; ts text := '"occurred_at": "2026-10-05T12:40:00Z", "local_date": "2026-10-05", "tz_offset_minutes": 330';
  stamp jsonb := '{"occurred_at": "2026-10-05T12:40:00Z", "local_date": "2026-10-05", "tz_offset_minutes": 330}';
begin
  -- A normal weighted exercise sent exactly as an old build sends it: no exercise_type key. Reads back as weighted.
  r := t_try(jsonb_build_array(t_op(1, 'exercises', 'upsert', bn, '{"name": "Bench t99", "is_custom": true, "category": "compound"}')));
  assert r -> 0 ->> 'result' = 'applied', 'old payload applied: ' || r::text;
  assert (select exercise_type from exercises where id = bn) = 'weighted';
  -- New types as the app sends them.
  r := t_try(jsonb_build_array(
    t_op(1, 'exercises', 'upsert', pu, '{"name": "Pull-up t99", "is_custom": true, "category": "compound", "exercise_type": "bodyweight"}'),
    t_op(2, 'exercises', 'upsert', pl, '{"name": "Plank t99", "is_custom": true, "exercise_type": "duration"}')));
  assert r -> 0 ->> 'result' = 'applied' and r -> 1 ->> 'result' = 'applied', 'typed exercises: ' || r::text;
  r := t_try(jsonb_build_array(
    t_op(1, 'workout_sessions', 'upsert', ses, stamp || '{"name": "t99", "status": "in_progress"}'),
    t_op(2, 'session_exercises', 'upsert', sx1, jsonb_build_object('session_id', ses, 'exercise_id', pu, 'position', 1)),
    t_op(3, 'session_exercises', 'upsert', sx2, jsonb_build_object('session_id', ses, 'exercise_id', pl, 'position', 2)),
    t_op(4, 'sets', 'upsert', md5('t99:s1')::uuid, stamp || jsonb_build_object('session_exercise_id', sx1, 'set_number', 1, 'set_type', 'working', 'completed', true, 'reps', 10)),
    t_op(5, 'sets', 'upsert', md5('t99:s2')::uuid, stamp || jsonb_build_object('session_exercise_id', sx2, 'set_number', 1, 'set_type', 'working', 'completed', true, 'duration_s', 75))));
  assert not exists (select 1 from jsonb_array_elements(r) e where e ->> 'result' <> 'applied'), 'bodyweight and timed sets applied: ' || r::text;
  assert (select weight_kg is null and reps = 10 from sets where id = md5('t99:s1')::uuid), 'bodyweight set has no weight';
  assert (select duration_s = 75 from sets where id = md5('t99:s2')::uuid), 'duration stored';
  -- What the phone validates first is also what the server refuses: a timed set with no time, a bodyweight set with no reps.
  r := t_try(jsonb_build_array(t_op(1, 'sets', 'upsert', md5('t99:bad1')::uuid, stamp || jsonb_build_object('session_exercise_id', sx2, 'set_number', 2, 'set_type', 'working', 'completed', true))));
  assert r -> 0 ->> 'result' <> 'applied', 'timed set without time refused: ' || r::text;
  r := t_try(jsonb_build_array(t_op(1, 'sets', 'upsert', md5('t99:bad2')::uuid, stamp || jsonb_build_object('session_exercise_id', sx1, 'set_number', 2, 'set_type', 'working', 'completed', true))));
  assert r -> 0 ->> 'result' <> 'applied', 'bodyweight set without reps refused: ' || r::text;
  -- An edit of a type sends only the type; an unknown type is refused.
  r := t_try(jsonb_build_array(t_op(1, 'exercises', 'upsert', bn, '{"exercise_type": "nonsense"}', (select rev from exercises where id = bn))));
  assert r -> 0 ->> 'result' <> 'applied', 'unknown type refused: ' || r::text;
  r := t_try(jsonb_build_array(t_op(1, 'exercises', 'upsert', bn, '{"exercise_type": "assisted"}', (select rev from exercises where id = bn))));
  assert r -> 0 ->> 'result' = 'applied' and (select exercise_type from exercises where id = bn) = 'assisted', 'type edit: ' || r::text;
  -- Records written by the database for the app to read.
  assert exists (select 1 from information_schema.columns where table_name = 'sets' and column_name = 'duration_s');
end $$;
rollback;
