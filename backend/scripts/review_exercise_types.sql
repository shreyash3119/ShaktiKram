-- READ-ONLY review of exercise types. Safe to run any time in the Supabase SQL Editor (it only selects). Run each block separately.
-- It changes nothing and guesses nothing: you decide the type of each exercise in the app (Training > Exercises > Edit).
-- After changing a type, ask the server to recompute records: backend/scripts/recompute_records.sql.

-- 1. Exercises still typed 'weighted' whose completed working sets all have weight 0 or no weight (probably bodyweight or timed work).
select e.name, e.exercise_type as current_type, count(st.id) as working_sets, max(st.weight_kg) as heaviest_kg,
       max(st.reps) as most_reps, max(st.duration_s) as longest_set_s, min(s.local_date) as first_used, max(s.local_date) as last_used
  from exercises e
  join session_exercises se on se.exercise_id = e.id and se.deleted_at is null
  join workout_sessions s on s.id = se.session_id and s.deleted_at is null and s.status = 'completed'
  join sets st on st.session_exercise_id = se.id and st.deleted_at is null and st.set_type = 'working' and st.completed
 where e.deleted_at is null and e.exercise_type = 'weighted'
 group by e.id, e.name, e.exercise_type
having coalesce(max(st.weight_kg), 0) = 0
 order by e.name;

-- 2. Exercises whose name looks like bodyweight, timed or assisted work, with the type they have now.
select name, exercise_type as current_type,
       case when lower(name) ~ '(plank|dead hang|wall sit|l-sit|hold)' then 'duration'
            when lower(name) ~ 'assisted' then 'assisted'
            else 'bodyweight' end as likely_type
  from exercises
 where deleted_at is null
   and lower(name) ~ '(pull[- ]?up|chin[- ]?up|dip|push[- ]?up|plank|sit[- ]?up|crunch|leg raise|knee raise|hang|burpee|handstand|l-sit|bridge|lunge|squat jump|inverted row|superman|dead bug|bicycle|twist|nordic|calf raise|assisted)'
 order by name;

-- 3. By equipment: bodyweight equipment, pull-up bar, dip station and the assisted machine are the usual bodyweight, timed or assisted exercises.
select e.name, q.key as equipment, e.exercise_type as current_type,
       case when q.key = 'assisted_pullup_machine' then 'assisted'
            when lower(e.name) ~ '(plank|dead hang|wall sit|l-sit|hold)' then 'duration'
            else 'bodyweight' end as likely_type
  from exercises e join equipment q on q.id = e.equipment_id
 where e.deleted_at is null and q.key in ('bodyweight', 'pull_up_bar', 'dip_station', 'assisted_pullup_machine')
 order by q.key, e.name;

-- 4. Counts by type (everything is 'weighted' until you change it).
select exercise_type, count(*) as exercises from exercises where deleted_at is null group by 1 order by 1;
