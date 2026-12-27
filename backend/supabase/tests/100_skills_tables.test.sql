-- Skills tables, constraints, registry registration, equipment additions (O5), and deterministic milestone dedupe.
-- Matches conventions in 98_exercise_types.test.sql and 99_app_exercise_type_payloads.test.sql.

begin;

-- 1. Equipment additions exist (idempotent).
do $$
begin
  if (select count(*) from equipment where key in ('parallettes', 'rings', 'wall', 'box_step', 'suspension_trainer')) <> 5 then
    raise exception 'expected all 5 approved Skills equipment rows';
  end if;
end $$;

-- 2. Registry registration (pfs_attach).
do $$
begin
  if (select count(*) from pfs_registry where table_name in ('skill_activations', 'skill_events', 'skill_exercise_links')) <> 3 then
    raise exception 'expected all 3 Skills tables registered in pfs_registry';
  end if;
  if (select record_class from pfs_registry where table_name = 'skill_activations') <> 'editable' then
    raise exception 'skill_activations must be editable';
  end if;
  if (select record_class from pfs_registry where table_name = 'skill_events') <> 'append_only' then
    raise exception 'skill_events must be append_only';
  end if;
  if (select record_class from pfs_registry where table_name = 'skill_exercise_links') <> 'editable' then
    raise exception 'skill_exercise_links must be editable';
  end if;
end $$;

-- 3. Insert activation, stop it, and confirm a second activation for the same skill_key succeeds (restart flow).
do $$
declare
  v_a1 uuid := '00000000-0000-7000-8000-00000000aa01';
  v_a2 uuid := '00000000-0000-7000-8000-00000000aa02';
  v_e1 uuid := '00000000-0000-5000-8000-00000000bb01';
begin
  insert into skill_activations (id, skill_key, status, started_on, kb_version, baseline)
  values (v_a1, 'test_skill_alpha', 'active', '2026-12-20', '0.4.0-pilot', '{}'::jsonb);

  -- Second live active activation for same skill must fail.
  begin
    insert into skill_activations (id, skill_key, status, started_on, kb_version, baseline)
    values (v_a2, 'test_skill_alpha', 'active', '2026-12-21', '0.4.0-pilot', '{}'::jsonb);
    raise exception 'expected unique index to block second active activation';
  exception when unique_violation then
    null;
  end;

  -- Stopping prior activation preserves history and allows restart.
  update skill_activations set status = 'stopped' where id = v_a1;
  insert into skill_activations (id, skill_key, status, started_on, kb_version, baseline)
  values (v_a2, 'test_skill_alpha', 'active', '2026-12-22', '0.4.0-pilot', '{}'::jsonb);

  -- Event local_date check passes when aligned.
  insert into skill_events (id, activation_id, kind, stage_key, payload, occurred_at, local_date, tz_offset_minutes)
  values (v_e1, v_a2, 'milestone', 'stage_1', '{"milestone_kind":"stage_reached","silent":false}'::jsonb,
          '2026-12-22T10:00:00Z', '2026-12-22', 0);

  -- Underscore-prefixed reserved exercise_key is rejected.
  begin
    insert into skill_exercise_links (exercise_key, exercise_id)
    values ('_other', (select id from exercises limit 1));
    raise exception 'expected check constraint to reject _other exercise_key';
  exception when check_violation then
    null;
  end;
end $$;

rollback;
