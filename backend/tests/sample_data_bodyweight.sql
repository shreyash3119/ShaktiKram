-- FICTIONAL SAMPLE DATA: bodyweight, timed and assisted work on three Tuesdays in October 2026 (6, 13 and 20 Oct), for the report tests.
-- Load it after sample_data.sql. It adds sessions only (no schedule entries), so the attendance figures of sample_data.sql do not change. Never load into production.
do $$
declare
  ex_pu uuid := md5('sample:bw:pullups')::uuid; ex_pl uuid := md5('sample:bw:plank')::uuid; ex_ad uuid := md5('sample:bw:dips')::uuid;
  d date; i int; n int; ses uuid; sx uuid; ts text;
begin
  insert into exercises (id, name, category, equipment_id, exercise_type, weight_increment_kg) values
    (ex_pu, 'Pull-ups (sample)', 'compound', md5('equipment:pull_up_bar')::uuid, 'bodyweight', 2.5),
    (ex_pl, 'Plank (sample)', 'isolation', md5('equipment:bodyweight')::uuid, 'duration', 2.5),
    (ex_ad, 'Assisted dips (sample)', 'compound', md5('equipment:assisted_pullup_machine')::uuid, 'assisted', 5);
  insert into exercise_muscles (exercise_id, muscle_id, role) values
    (ex_pu, md5('muscles:lats')::uuid, 'primary'), (ex_pl, md5('muscles:transverse_abdominis')::uuid, 'primary'), (ex_ad, md5('muscles:lower_chest')::uuid, 'primary');
  for i in 0..2 loop
    d := date '2026-10-06' + i * 7; ts := d::text;
    ses := md5('sample:bw:ses:' || ts)::uuid;
    insert into workout_sessions (id, occurred_at, ended_at, local_date, tz_offset_minutes, name, status)
    values (ses, (ts || 'T12:30:00Z')::timestamptz, (ts || 'T13:10:00Z')::timestamptz, d, 330, 'Bodyweight day', 'completed');
    sx := md5('sample:bw:sx1:' || ts)::uuid;
    insert into session_exercises (id, session_id, exercise_id, position) values (sx, ses, ex_pu, 1);
    for n in 1..3 loop   -- pull-ups: best set 6, 8, 12 reps
      insert into sets (id, session_exercise_id, set_number, reps, occurred_at, local_date, tz_offset_minutes)
      values (md5('sample:bw:s1:' || ts || n)::uuid, sx, n, (array[6, 8, 12])[i + 1] - (n - 1), (ts || 'T12:40:00Z')::timestamptz + (n || ' minutes')::interval, d, 330);
    end loop;
    sx := md5('sample:bw:sx2:' || ts)::uuid;
    insert into session_exercises (id, session_id, exercise_id, position) values (sx, ses, ex_pl, 2);
    for n in 1..3 loop   -- plank: longest hold 30, 45, 60 s
      insert into sets (id, session_exercise_id, set_number, duration_s, occurred_at, local_date, tz_offset_minutes)
      values (md5('sample:bw:s2:' || ts || n)::uuid, sx, n, (array[30, 45, 60])[i + 1] - (n - 1) * 5, (ts || 'T12:50:00Z')::timestamptz + (n || ' minutes')::interval, d, 330);
    end loop;
    sx := md5('sample:bw:sx3:' || ts)::uuid;
    insert into session_exercises (id, session_id, exercise_id, position) values (sx, ses, ex_ad, 3);
    for n in 1..3 loop   -- assisted dips: 8 reps, assistance 40, 30, 20 kg
      insert into sets (id, session_exercise_id, set_number, weight_kg, reps, occurred_at, local_date, tz_offset_minutes)
      values (md5('sample:bw:s3:' || ts || n)::uuid, sx, n, (array[40, 30, 20])[i + 1], 8, (ts || 'T13:00:00Z')::timestamptz + (n || ' minutes')::interval, d, 330);
    end loop;
  end loop;
end $$;
