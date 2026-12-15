-- P4 / exercise types and bodyweight analytics. Additive and backward compatible: two nullable-or-defaulted columns, new functions,
-- and re-definitions (CREATE OR REPLACE) of the views and functions that assumed "every set has a weight".
-- Contract with the app: shared/api_contracts/exercise_types.md. Rules: shared/calculation_specs/exercise_types.md.
-- Applies after 20261211000200_muscle_targets.sql. Take a backup first (docs/BACKEND_EXERCISE_TYPES.md).
-- Nothing here rewrites a set, a session or an existing personal record. Safe to run twice (every statement is re-runnable).

-- ===== 1. Columns and checks ==========================================================================================
alter table exercises add column if not exists exercise_type text not null default 'weighted';
alter table exercises drop constraint if exists ck_exercises_exercise_type_values;
alter table exercises add constraint ck_exercises_exercise_type_values
  check (exercise_type in ('weighted', 'bodyweight', 'weighted_bodyweight', 'assisted', 'duration'));

alter table sets add column if not exists duration_s integer;
alter table sets drop constraint if exists ck_sets_duration_nonnegative;
alter table sets add constraint ck_sets_duration_nonnegative check (duration_s is null or duration_s >= 0);

-- Record kinds: same constraint name, wider list (shared/vocabulary/statuses.json, pr_kind).
alter table personal_records drop constraint if exists ck_personal_records_kind_values;
alter table personal_records add constraint ck_personal_records_kind_values
  check (kind in ('max_weight', 'best_reps_at_weight', 'est_1rm', 'session_volume', 'workout_volume',
                  'max_reps', 'max_duration_s', 'max_added_weight', 'min_assistance'));

-- ===== 2. The type rules, written once ================================================================================
-- What each exercise type measures. Views, records and suggestions ask these functions instead of re-implementing the rules.
--   volume / e1rm: 'load' (weight column is the load), 'added_load' (weight column is extra load on top of body weight), or null (not applicable).
create or replace function pfs_exercise_measure(p_type text) returns jsonb language sql immutable as $$
  select case p_type
    when 'weighted' then jsonb_build_object('primary_measure', 'weight_reps', 'load_meaning', 'load_kg', 'volume', 'load', 'e1rm', 'load',
                                            'lower_is_better', false, 'needs_reps', false, 'needs_duration', false)
    when 'bodyweight' then jsonb_build_object('primary_measure', 'reps', 'load_meaning', null::text, 'volume', null::text, 'e1rm', null::text,
                                              'lower_is_better', false, 'needs_reps', true, 'needs_duration', false)
    when 'weighted_bodyweight' then jsonb_build_object('primary_measure', 'added_load_reps', 'load_meaning', 'added_load_kg', 'volume', 'added_load', 'e1rm', 'added_load',
                                                       'lower_is_better', false, 'needs_reps', true, 'needs_duration', false)
    when 'assisted' then jsonb_build_object('primary_measure', 'assistance_then_reps', 'load_meaning', 'assistance_kg', 'volume', null::text, 'e1rm', null::text,
                                            'lower_is_better', true, 'needs_reps', true, 'needs_duration', false)
    when 'duration' then jsonb_build_object('primary_measure', 'duration_s', 'load_meaning', null::text, 'volume', null::text, 'e1rm', null::text,
                                            'lower_is_better', false, 'needs_reps', false, 'needs_duration', true)
  end $$;

-- External-load volume of one set in kg. Null when the type has no kg volume (bodyweight, assisted, timed) or the set has no reps.
-- NULL weight on a weighted set gives null; on a weighted-bodyweight set it means "no added load" and gives 0.
create or replace function pfs_set_volume(p_type text, p_weight numeric, p_reps integer) returns numeric language sql immutable as $$
  select case when p_reps is null then null
              when pfs_exercise_measure(p_type) ->> 'volume' = 'load' then p_weight * p_reps
              when pfs_exercise_measure(p_type) ->> 'volume' = 'added_load' then coalesce(p_weight, 0) * p_reps
         end $$;

-- Estimated 1RM of one set. Weighted: of the load. Weighted bodyweight: of the ADDED load only (null when nothing was added). Other types: null.
create or replace function pfs_set_e1rm(p_type text, p_weight numeric, p_reps integer) returns numeric language sql immutable as $$
  select case when pfs_exercise_measure(p_type) ->> 'e1rm' = 'load' then pfs_e1rm(p_weight, p_reps)
              when pfs_exercise_measure(p_type) ->> 'e1rm' = 'added_load' then pfs_e1rm(coalesce(p_weight, 0), p_reps)
         end $$;

grant execute on function pfs_exercise_measure(text), pfs_set_volume(text, numeric, integer), pfs_set_e1rm(text, numeric, integer) to authenticated, pfs_reader;

-- ===== 3. Rules that read a series: trend and next-session suggestion =================================================
-- Trend. New optional input lower_is_better (assistance): improving means the latest value is at least 1% BELOW the first,
-- declining means the latest is more than 5% ABOVE the best (lowest). change_pct stays (last - first) / first, so negative is better.
-- Without the flag nothing changes.
create or replace function calc_trend(p jsonb) returns jsonb language plpgsql immutable as $$
declare s numeric[]; first_v numeric; last_v numeric; mx numeric; mn numeric; chg numeric; sig text;
  lower_better boolean := coalesce((p ->> 'lower_is_better')::boolean, false);
begin
  select array_agg(x::numeric order by ord) into s from jsonb_array_elements_text(coalesce(p -> 'series', '[]'::jsonb)) with ordinality t(x, ord);
  if s is null or cardinality(s) < 4 or s[1] <= 0 then
    return jsonb_build_object('signal', 'insufficient_data', 'change_pct', null, 'value_kind', 'observation');
  end if;
  first_v := s[1]; last_v := s[cardinality(s)]; select max(v), min(v) into mx, mn from unnest(s) v;
  chg := round((last_v - first_v) / first_v * 100, 1);
  if lower_better then
    sig := case when last_v > mn * 1.05 then 'declining' when chg <= -1.0 then 'improving' else 'plateau' end;
  else
    sig := case when last_v < mx * 0.95 then 'declining' when chg >= 1.0 then 'improving' else 'plateau' end;
  end if;
  return jsonb_build_object('signal', sig, 'change_pct', chg, 'value_kind', 'observation');
end $$;

-- Next-session suggestion (double progression), now per exercise type (input key exercise_type, default weighted = unchanged rules).
--   bodyweight           reps only, never a weight. Add a rep inside the range; past the top of the range keep adding reps (adding load is optional).
--   weighted_bodyweight  the weighted rules, with the weight column read as ADDED load (null = 0).
--   assisted             the weighted rules with the direction flipped: at the top of the range the action is reduce_assistance (less kg).
--   duration             add duration_step_s (default 5 s) when every target set was completed.
-- New actions: reduce_assistance, add_duration. New output keys: target_duration_s, exercise_type, weight_meaning.
create or replace function calc_progression(p jsonb) returns jsonb language plpgsql immutable as $$
declare
  v_type text := coalesce(p ->> 'exercise_type', 'weighted');
  v_sets jsonb := coalesce(p -> 'sets', '[]'::jsonb);
  rmin int := coalesce((p ->> 'rep_min')::int, 8); rmax int := coalesce((p ->> 'rep_max')::int, 12);
  tsets int := coalesce((p ->> 'target_sets')::int, 3); inc numeric := coalesce((p ->> 'increment_kg')::numeric, 2.5);
  dstep int := coalesce((p ->> 'duration_step_s')::int, 5);
  w numeric; n_at_w int; min_reps int; min_dur int; effort_high boolean;
  v_action text; v_weight numeric; v_reps int; v_dur int; v_code text; v_why text;
begin
  if v_type not in ('weighted', 'bodyweight', 'weighted_bodyweight', 'assisted', 'duration') then v_type := 'weighted'; end if;
  if coalesce((p ->> 'restricted')::boolean, false) then
    v_action := 'review'; v_code := 'restriction_active';
    v_why := 'A restriction you recorded applies to this exercise. Review or modify it before choosing a load.';
  elsif jsonb_array_length(v_sets) = 0 then
    v_action := 'no_history'; v_code := 'no_history'; v_why := 'No completed working sets are logged for this exercise yet.';
  elsif v_type = 'duration' then
    select count(*), min((e ->> 'duration_s')::int), bool_or(coalesce((e ->> 'rir')::numeric, 99) = 0 or coalesce((e ->> 'rpe')::numeric, 0) >= 9.5)
      into n_at_w, min_dur, effort_high from jsonb_array_elements(v_sets) e where (e ->> 'duration_s') is not null;
    if n_at_w = 0 then
      v_action := 'no_history'; v_code := 'no_history'; v_why := 'No timed sets are logged for this exercise yet.';
    elsif coalesce((p ->> 'deload_active')::boolean, false) then
      v_action := 'deload'; v_dur := greatest(1, round(min_dur * 0.9)::int); v_code := 'deload_period';
      v_why := 'A deload period is recorded for today, so a shorter hold is shown. You decide what to change.';
    elsif n_at_w < tsets then
      v_action := 'repeat'; v_dur := min_dur; v_code := 'incomplete_sets';
      v_why := format('Fewer than %s timed sets were completed, so the same duration is suggested.', tsets);
    elsif effort_high then
      v_action := 'repeat'; v_dur := min_dur; v_code := 'effort_very_high';
      v_why := 'Effort was already very high (no reps left in reserve), so the same duration is suggested.';
    else
      v_action := 'add_duration'; v_dur := min_dur + dstep; v_code := 'duration_progress';
      v_why := format('All %s timed sets were completed, so the aim is %s seconds more on the shortest set.', tsets, dstep);
    end if;
  elsif v_type = 'bodyweight' then
    select count(*), min((e ->> 'reps')::int), bool_or(coalesce((e ->> 'rir')::numeric, 99) = 0 or coalesce((e ->> 'rpe')::numeric, 0) >= 9.5)
      into n_at_w, min_reps, effort_high from jsonb_array_elements(v_sets) e where (e ->> 'reps') is not null;
    if n_at_w = 0 then
      v_action := 'no_history'; v_code := 'no_history'; v_why := 'No completed working sets with reps are logged for this exercise yet.';
    elsif coalesce((p ->> 'deload_active')::boolean, false) then
      v_action := 'deload'; v_reps := rmin; v_code := 'deload_period';
      v_why := 'A deload period is recorded for today, so fewer reps are shown. You decide what to change.';
    elsif n_at_w < tsets then
      v_action := 'repeat'; v_reps := min_reps; v_code := 'incomplete_sets';
      v_why := format('Fewer than %s working sets were completed, so the same reps are suggested.', tsets);
    elsif min_reps < rmin then
      v_action := 'repeat'; v_reps := rmin; v_code := 'below_rep_range';
      v_why := format('Reps fell below %s on at least one set, so the bottom of the range is suggested.', rmin);
    elsif effort_high then
      v_action := 'repeat'; v_reps := min_reps; v_code := 'effort_very_high';
      v_why := 'Effort was already very high (no reps left in reserve), so the same reps are suggested.';
    elsif min_reps >= rmax then
      v_action := 'add_reps'; v_reps := min_reps + 1; v_code := 'top_of_range_bodyweight';
      v_why := format('Every set reached %s reps, so one more rep is suggested. Adding load or a harder variation is optional.', rmax);
    else
      v_action := 'add_reps'; v_reps := least(rmax, min_reps + 1); v_code := 'within_range';
      v_why := format('Reps are inside the %s-%s range, so the aim is one more rep.', rmin, rmax);
    end if;
  else
    -- weighted, weighted_bodyweight (weight = added load, null = 0) and assisted (weight = assistance, lower is better)
    if v_type = 'assisted' then
      select x.wt into w from (select (e ->> 'weight_kg')::numeric as wt from jsonb_array_elements(v_sets) e where (e ->> 'weight_kg') is not null) x
        group by x.wt order by count(*) desc, x.wt asc limit 1;
    else
      select x.wt into w from (select coalesce((e ->> 'weight_kg')::numeric, case when v_type = 'weighted_bodyweight' then 0::numeric end) as wt
                                 from jsonb_array_elements(v_sets) e) x
       where x.wt is not null group by x.wt order by count(*) desc, x.wt desc limit 1;
    end if;
    if w is null then
      v_action := 'no_history'; v_code := 'no_history'; v_why := 'No completed working sets with a recorded load are logged for this exercise yet.';
    else
      select count(*), min((e ->> 'reps')::int), bool_or(coalesce((e ->> 'rir')::numeric, 99) = 0 or coalesce((e ->> 'rpe')::numeric, 0) >= 9.5)
        into n_at_w, min_reps, effort_high from jsonb_array_elements(v_sets) e
       where coalesce((e ->> 'weight_kg')::numeric, case when v_type = 'weighted_bodyweight' then 0::numeric end) = w;
      if coalesce((p ->> 'deload_active')::boolean, false) then
        v_action := 'deload'; v_reps := rmin; v_code := 'deload_period';
        v_weight := case when v_type = 'assisted' then w else round(w * 0.9 / inc) * inc end;
        v_why := 'A deload period is recorded for today, so a lighter load is shown. You decide what to change.';
      elsif n_at_w < tsets then
        v_action := 'repeat'; v_weight := w; v_reps := least(rmax, min_reps); v_code := 'incomplete_sets';
        v_why := format('Fewer than %s working sets were completed at %s kg, so the same load is suggested.', tsets, w);
      elsif min_reps < rmin then
        v_action := 'repeat'; v_weight := w; v_reps := rmin; v_code := 'below_rep_range';
        v_why := format('Reps fell below %s on at least one set at %s kg, so the same load is suggested.', rmin, w);
      elsif effort_high then
        v_action := 'repeat'; v_weight := w; v_reps := least(rmax, min_reps); v_code := 'effort_very_high';
        v_why := 'Effort was already very high (no reps left in reserve), so the same load is suggested.';
      elsif min_reps >= rmax then
        if v_type = 'assisted' and w = 0 then
          v_action := 'add_reps'; v_weight := 0; v_reps := min_reps + 1; v_code := 'top_of_range_bodyweight';
          v_why := format('Every set reached %s reps with no assistance, so one more rep is suggested.', rmax);
        elsif v_type = 'assisted' then
          v_action := 'reduce_assistance'; v_weight := greatest(0, w - inc); v_reps := rmin; v_code := 'top_of_range_all_sets';
          v_why := format('All %s sets reached %s reps with %s kg of assistance, so a small reduction is suggested.', tsets, rmax, w);
        else
          v_action := 'increase'; v_weight := w + inc; v_reps := rmin; v_code := 'top_of_range_all_sets';
          v_why := format('All %s sets reached %s reps at %s kg, so a small increase is suggested.', tsets, rmax, w);
        end if;
      else
        v_action := 'add_reps'; v_weight := w; v_reps := least(rmax, min_reps + 1); v_code := 'within_range';
        v_why := format('Reps are inside the %s-%s range, so the aim is one more rep at %s kg.', rmin, rmax, w);
      end if;
    end if;
  end if;
  return jsonb_build_object('action', v_action, 'suggested_weight_kg', v_weight, 'target_reps', v_reps, 'target_duration_s', v_dur,
    'reason_codes', jsonb_build_array(v_code), 'reasoning', jsonb_build_array(v_why), 'value_kind', 'suggestion', 'exercise_type', v_type,
    'weight_meaning', case v_type when 'assisted' then 'assistance_kg' when 'weighted_bodyweight' then 'added_load_kg' when 'weighted' then 'load_kg' end,
    'based_on', jsonb_build_object('working_weight_kg', w, 'sets_at_weight', n_at_w, 'min_reps', min_reps, 'min_duration_s', min_dur));
end $$;

-- ===== 4. Views: a set no longer disappears because its weight is null or 0 ===========================================
-- Existing columns keep their names, order and types; new columns are appended. Grants stay in place (CREATE OR REPLACE).

-- Completed working sets. Before: weight and reps both required. Now: reps >= 1 OR a duration > 0, weight optional.
create or replace view v_working_sets with (security_invoker = true) as
select st.id as set_id, se.session_id, se.exercise_id, s.occurred_at as session_occurred_at, s.local_date as session_local_date, s.status as session_status,
  st.weight_kg, st.reps, st.rir, st.rpe, st.occurred_at as set_occurred_at,
  ex.exercise_type, st.duration_s
from sets st
join session_exercises se on se.id = st.session_exercise_id and se.deleted_at is null and se.status <> 'skipped'
join workout_sessions s on s.id = se.session_id and s.deleted_at is null and s.status <> 'abandoned'
join exercises ex on ex.id = se.exercise_id
where st.deleted_at is null and st.set_type = 'working' and st.completed and (st.reps >= 1 or st.duration_s > 0);

create or replace view v_exercise_session_best with (security_invoker = true) as
select w.exercise_id, w.session_id, w.session_local_date as local_date, w.session_occurred_at as occurred_at, w.session_status,
  max(pfs_set_e1rm(w.exercise_type, w.weight_kg, w.reps)) as best_e1rm_kg,
  max(case when pfs_exercise_measure(w.exercise_type) ->> 'volume' is not null then w.weight_kg end) as top_weight_kg,
  max(w.reps) as max_reps,
  sum(pfs_set_volume(w.exercise_type, w.weight_kg, w.reps))::numeric(12,2) as volume_kg,
  w.exercise_type,
  coalesce(sum(w.reps), 0) as total_reps,
  count(*) as working_sets,
  max(w.duration_s) as max_duration_s,
  coalesce(sum(w.duration_s), 0) as total_duration_s,
  min(case when w.exercise_type = 'assisted' then w.weight_kg end) as min_assistance_kg
from v_working_sets w
group by w.exercise_id, w.session_id, w.session_local_date, w.session_occurred_at, w.session_status, w.exercise_type;

-- Trend per exercise from its last 4 completed sessions within 56 days. The measure depends on the type (column measure):
-- e1rm_kg (weighted, weighted bodyweight with added load), max_reps (bodyweight, or no usable load), max_duration_s, assistance_kg (lower is better).
create or replace view v_exercise_trends with (security_invoker = true) as
with ranked as (
  select b.*, row_number() over (partition by b.exercise_id order by b.occurred_at desc) as rn
  from v_exercise_session_best b where b.session_status = 'completed' and b.local_date >= pfs_local_today() - 56),
agg as (
  select exercise_id, exercise_type, count(*) as sessions_considered, max(local_date) as last_session_date,
    jsonb_agg(best_e1rm_kg order by occurred_at) filter (where best_e1rm_kg is not null) as s_e1rm,
    jsonb_agg(max_reps order by occurred_at) filter (where max_reps is not null) as s_reps,
    jsonb_agg(max_duration_s order by occurred_at) filter (where max_duration_s is not null) as s_dur,
    jsonb_agg(min_assistance_kg order by occurred_at) filter (where min_assistance_kg is not null) as s_asst
  from ranked where rn <= 4 group by exercise_id, exercise_type),
pick as (
  select agg.*, case
      when exercise_type = 'duration' and s_dur is not null then 'max_duration_s'
      when exercise_type = 'assisted' and s_asst is not null then 'assistance_kg'
      when exercise_type in ('weighted', 'weighted_bodyweight') and s_e1rm is not null then 'e1rm_kg'
      else 'max_reps' end as measure
  from agg),
calc as (
  select pick.*, calc_trend(jsonb_build_object(
      'series', coalesce(case measure when 'e1rm_kg' then s_e1rm when 'max_duration_s' then s_dur when 'assistance_kg' then s_asst else s_reps end, '[]'::jsonb),
      'lower_is_better', measure = 'assistance_kg')) as t
  from pick)
select exercise_id, sessions_considered, last_session_date, t ->> 'signal' as signal, (t ->> 'change_pct')::numeric as change_pct,
  'observation'::text as value_kind, exercise_type, measure
from calc;

-- Session totals. volume_kg is external-load volume only (weighted load, plus added load of weighted-bodyweight sets); reps and seconds stay apart.
create or replace view v_session_summary with (security_invoker = true) as
select s.id as session_id, s.local_date, s.name, s.status, s.occurred_at as started_at, s.ended_at,
  case when s.ended_at is not null then greatest(0, extract(epoch from (s.ended_at - s.occurred_at))::integer - s.paused_seconds) end as duration_s,
  count(distinct se.id) filter (where se.status in ('done', 'added')) as exercises_done,
  count(distinct se.id) filter (where se.status = 'skipped') as exercises_skipped,
  count(st.id) filter (where st.set_type = 'working' and st.completed) as working_sets,
  coalesce(sum(st.reps) filter (where st.set_type = 'working' and st.completed), 0) as total_reps,
  coalesce(sum(pfs_set_volume(ex.exercise_type, st.weight_kg, st.reps)) filter (where st.set_type = 'working' and st.completed), 0)::numeric(12,2) as volume_kg,
  (select coalesce(array_agg(distinct m.key order by m.key), '{}'::text[])
     from session_exercises x
     join exercise_muscles em on em.exercise_id = x.exercise_id and em.role = 'primary' and em.deleted_at is null
     join muscles m on m.id = em.muscle_id
    where x.session_id = s.id and x.status <> 'skipped' and x.deleted_at is null) as muscles_trained,
  coalesce(sum(st.reps) filter (where st.set_type = 'working' and st.completed and ex.exercise_type in ('bodyweight', 'weighted_bodyweight', 'assisted')), 0) as bodyweight_reps,
  coalesce(sum(st.duration_s) filter (where st.set_type = 'working' and st.completed), 0) as duration_total_s
from workout_sessions s
left join session_exercises se on se.session_id = s.id and se.deleted_at is null
left join exercises ex on ex.id = se.exercise_id
left join sets st on st.session_exercise_id = se.id and st.deleted_at is null
where s.deleted_at is null
group by s.id;

-- One row per exercise per session with the previous session next to it. volume_kg and top_weight_kg are null for types without a kg load.
create or replace view v_exercise_session_stats with (security_invoker = true) as
with per as (
  select se.exercise_id, s.id as session_id, s.local_date, s.occurred_at, ex.exercise_type,
    count(st.id) filter (where st.set_type = 'working' and st.completed) as working_sets,
    coalesce(sum(st.reps) filter (where st.set_type = 'working' and st.completed), 0) as total_reps,
    (case when pfs_exercise_measure(ex.exercise_type) ->> 'volume' is null then null
          else coalesce(sum(pfs_set_volume(ex.exercise_type, st.weight_kg, st.reps)) filter (where st.set_type = 'working' and st.completed), 0) end)::numeric(12,2) as volume_kg,
    max(case when pfs_exercise_measure(ex.exercise_type) ->> 'volume' is not null then st.weight_kg end) filter (where st.set_type = 'working' and st.completed) as top_weight_kg,
    max(st.reps) filter (where st.set_type = 'working' and st.completed) as max_reps,
    max(st.duration_s) filter (where st.set_type = 'working' and st.completed) as max_duration_s,
    coalesce(sum(st.duration_s) filter (where st.set_type = 'working' and st.completed), 0) as total_duration_s,
    min(case when ex.exercise_type = 'assisted' then st.weight_kg end) filter (where st.set_type = 'working' and st.completed) as min_assistance_kg
  from session_exercises se
  join workout_sessions s on s.id = se.session_id and s.deleted_at is null and s.status <> 'abandoned'
  join exercises ex on ex.id = se.exercise_id
  left join sets st on st.session_exercise_id = se.id and st.deleted_at is null
  where se.deleted_at is null and se.status <> 'skipped'
  group by se.exercise_id, s.id, ex.exercise_type
)
select per.exercise_id, per.session_id, per.local_date, per.occurred_at, per.working_sets, per.total_reps, per.volume_kg, per.top_weight_kg,
  lag(per.session_id) over w as prev_session_id, lag(per.volume_kg) over w as prev_volume_kg,
  lag(per.total_reps) over w as prev_total_reps, lag(per.top_weight_kg) over w as prev_top_weight_kg,
  per.exercise_type, per.max_reps, per.max_duration_s, per.total_duration_s, per.min_assistance_kg,
  lag(per.max_reps) over w as prev_max_reps, lag(per.max_duration_s) over w as prev_max_duration_s, lag(per.min_assistance_kg) over w as prev_min_assistance_kg
from per window w as (partition by per.exercise_id order by per.occurred_at);

create or replace view v_weekly_exercise_volume with (security_invoker = true) as
select date_trunc('week', st.local_date)::date as week_start, se.exercise_id,
  count(*) filter (where st.set_type = 'working' and st.completed) as working_sets,
  coalesce(sum(st.reps) filter (where st.set_type = 'working' and st.completed), 0) as total_reps,
  (case when pfs_exercise_measure(max(ex.exercise_type)) ->> 'volume' is null then null
        else coalesce(sum(pfs_set_volume(ex.exercise_type, st.weight_kg, st.reps)) filter (where st.set_type = 'working' and st.completed), 0) end)::numeric(12,2) as volume_kg,
  max(ex.exercise_type) as exercise_type,
  coalesce(sum(st.duration_s) filter (where st.set_type = 'working' and st.completed), 0) as total_duration_s
from sets st
join session_exercises se on se.id = st.session_exercise_id and se.deleted_at is null
join exercises ex on ex.id = se.exercise_id
where st.deleted_at is null group by 1, 2;

-- ===== 5. Suggestions per type ========================================================================================
create or replace function pfs_next_targets(p_ids uuid[], p_on date) returns jsonb language plpgsql stable as $$
declare ex record; last_session uuid; v_sets jsonb; ts int; rmin int; rmax int; src text; deload boolean; res jsonb; v_out jsonb := '[]'::jsonb;
begin
  deload := exists (select 1 from deload_periods where deleted_at is null and status <> 'cancelled' and p_on between start_date and end_date);
  for ex in select e.id, e.name, e.weight_increment_kg, e.exercise_type from exercises e where e.id = any (coalesce(p_ids, '{}')) and e.deleted_at is null order by e.name loop
    select w.session_id into last_session from v_working_sets w where w.exercise_id = ex.id and w.session_status = 'completed' order by w.session_occurred_at desc limit 1;
    select coalesce(jsonb_agg(jsonb_build_object('weight_kg', w.weight_kg, 'reps', w.reps, 'duration_s', w.duration_s, 'rir', w.rir, 'rpe', w.rpe) order by w.set_occurred_at), '[]'::jsonb)
      into v_sets from v_working_sets w
     where w.session_id = last_session and w.exercise_id = ex.id and (ex.exercise_type <> 'weighted' or w.weight_kg is not null);
    select te.target_sets, te.rep_min, te.rep_max into ts, rmin, rmax from template_exercises te
      join template_versions tv on tv.id = te.template_version_id and tv.effective_to is null and tv.deleted_at is null
     where te.exercise_id = ex.id and te.deleted_at is null order by tv.effective_from desc limit 1;
    if found then src := 'current_template';
    else
      select (se.prescription_snapshot ->> 'target_sets')::int, (se.prescription_snapshot ->> 'rep_min')::int, (se.prescription_snapshot ->> 'rep_max')::int
        into ts, rmin, rmax from session_exercises se join workout_sessions s on s.id = se.session_id
       where se.exercise_id = ex.id and se.prescription_snapshot is not null and se.deleted_at is null order by s.occurred_at desc limit 1;
      src := case when found then 'last_session' else 'default' end;
    end if;
    res := calc_progression(jsonb_build_object('sets', v_sets, 'rep_min', rmin, 'rep_max', rmax, 'target_sets', ts, 'increment_kg', ex.weight_increment_kg,
             'deload_active', deload, 'exercise_type', ex.exercise_type,
             'restricted', pfs_restriction_kind(ex.id, p_on) = 'avoid' or pfs_restriction_kind(ex.id, p_on) = 'caution'));
    v_out := v_out || jsonb_build_array(res || jsonb_build_object('exercise_id', ex.id, 'exercise_name', ex.name, 'prescription_source', src, 'based_on_session_id', last_session));
  end loop;
  return v_out;
end $$;

-- ===== 6. Personal records per type ===================================================================================
-- Records are history and are never deleted. Kinds by type (a record needs an earlier session of the same exercise; the first one sets the baseline):
--   weighted             max_weight, est_1rm, session_volume, best_reps_at_weight          (unchanged)
--   bodyweight           max_reps
--   weighted_bodyweight  max_added_weight, est_1rm (of the added load), best_reps_at_weight (added load > 0), max_reps
--   assisted             min_assistance (LOWER is better: value = the lowest assistance in kg, previous_value = the earlier, higher value), best_reps_at_weight (same assistance)
--   duration             max_duration_s
--   every type           workout_volume (external-load kg of the whole workout)
-- pfs_add_pr gains p_lower_is_better: an existing record of the same workout is replaced only by a BETTER value in that direction.
drop function if exists pfs_add_pr(uuid, text, numeric, numeric, integer, numeric, uuid, uuid, date);
create or replace function pfs_add_pr(p_exercise uuid, p_kind text, p_value numeric, p_weight numeric, p_reps integer, p_prev numeric, p_session uuid, p_set uuid, p_date date,
                           p_lower_is_better boolean) returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare rc integer;
begin
  insert into personal_records (exercise_id, kind, value, weight_kg, reps, previous_value, session_id, set_id, achieved_on)
  values (p_exercise, p_kind, p_value, p_weight, p_reps, p_prev, p_session, p_set, p_date)
  on conflict (session_id, kind, (coalesce(exercise_id, '00000000-0000-0000-0000-000000000000'::uuid)), (coalesce(case when kind = 'best_reps_at_weight' then weight_kg end, -1)))
  do update set value = excluded.value, weight_kg = excluded.weight_kg, reps = excluded.reps, previous_value = excluded.previous_value, set_id = excluded.set_id
  where (p_lower_is_better and excluded.value < personal_records.value) or (not p_lower_is_better and excluded.value > personal_records.value);
  get diagnostics rc = row_count;
  return rc;
end $$;

create or replace function pfs_detect_prs(p_session_id uuid) returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s workout_sessions%rowtype; n integer := 0; r record; w record;
  prev_sessions integer; prev_top numeric; prev_e1rm numeric; prev_vol numeric; prev_reps integer; prev_reps_at integer; prev_hist integer;
  prev_dur integer; prev_min numeric; prev_total numeric;
  cur_top numeric; cur_e1rm numeric; cur_vol numeric; cur_reps integer; cur_dur integer; cur_min numeric; total numeric; sid uuid;
begin
  if pfs_restore_allowed() then return 0; end if;
  select * into s from workout_sessions where id = p_session_id and deleted_at is null;
  if not found or s.status <> 'completed' then return 0; end if;
  for r in select distinct exercise_id, exercise_type from v_working_sets where session_id = p_session_id loop

    if r.exercise_type = 'weighted' then
      select count(distinct session_id), max(weight_kg), max(pfs_e1rm(weight_kg, reps)) into prev_sessions, prev_top, prev_e1rm
        from v_working_sets where exercise_id = r.exercise_id and weight_kg is not null and session_occurred_at < s.occurred_at and session_status = 'completed';
      continue when prev_sessions < 1;
      select max(weight_kg), max(pfs_e1rm(weight_kg, reps)), sum(weight_kg * reps) into cur_top, cur_e1rm, cur_vol
        from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg is not null;
      if cur_top > prev_top then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg = cur_top order by reps desc limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'max_weight', cur_top, cur_top, null, prev_top, p_session_id, sid, s.local_date, false);
      end if;
      if cur_e1rm is not null and prev_e1rm is not null and cur_e1rm > prev_e1rm then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and pfs_e1rm(weight_kg, reps) = cur_e1rm limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'est_1rm', cur_e1rm, null, null, prev_e1rm, p_session_id, sid, s.local_date, false);
      end if;
      select max(v) into prev_vol from (select sum(weight_kg * reps) v from v_working_sets
        where exercise_id = r.exercise_id and weight_kg is not null and session_occurred_at < s.occurred_at and session_status = 'completed' group by session_id) q;
      if cur_vol > prev_vol then
        n := n + pfs_add_pr(r.exercise_id, 'session_volume', cur_vol, null, null, prev_vol, p_session_id, null, s.local_date, false);
      end if;
      for w in select weight_kg, max(reps) as reps from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg is not null group by weight_kg loop
        select max(reps), count(*) into prev_reps_at, prev_hist from v_working_sets
          where exercise_id = r.exercise_id and weight_kg = w.weight_kg and session_occurred_at < s.occurred_at and session_status = 'completed';
        if prev_hist > 0 and w.reps > prev_reps_at then
          select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg = w.weight_kg and reps = w.reps limit 1;
          n := n + pfs_add_pr(r.exercise_id, 'best_reps_at_weight', w.reps, w.weight_kg, w.reps, prev_reps_at, p_session_id, sid, s.local_date, false);
        end if;
      end loop;

    elsif r.exercise_type = 'weighted_bodyweight' then
      select count(distinct session_id), max(coalesce(weight_kg, 0)), max(pfs_e1rm(coalesce(weight_kg, 0), reps)), max(reps) into prev_sessions, prev_top, prev_e1rm, prev_reps
        from v_working_sets where exercise_id = r.exercise_id and reps is not null and session_occurred_at < s.occurred_at and session_status = 'completed';
      continue when prev_sessions < 1;
      select max(coalesce(weight_kg, 0)), max(pfs_e1rm(coalesce(weight_kg, 0), reps)), max(reps) into cur_top, cur_e1rm, cur_reps
        from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and reps is not null;
      if cur_top > 0 and cur_top > prev_top then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and coalesce(weight_kg, 0) = cur_top order by reps desc limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'max_added_weight', cur_top, cur_top, null, prev_top, p_session_id, sid, s.local_date, false);
      end if;
      if cur_e1rm is not null and prev_e1rm is not null and cur_e1rm > prev_e1rm then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and pfs_e1rm(coalesce(weight_kg, 0), reps) = cur_e1rm limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'est_1rm', cur_e1rm, null, null, prev_e1rm, p_session_id, sid, s.local_date, false);
      end if;
      for w in select weight_kg, max(reps) as reps from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg > 0 and reps is not null group by weight_kg loop
        select max(reps), count(*) into prev_reps_at, prev_hist from v_working_sets
          where exercise_id = r.exercise_id and weight_kg = w.weight_kg and reps is not null and session_occurred_at < s.occurred_at and session_status = 'completed';
        if prev_hist > 0 and w.reps > prev_reps_at then
          select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg = w.weight_kg and reps = w.reps limit 1;
          n := n + pfs_add_pr(r.exercise_id, 'best_reps_at_weight', w.reps, w.weight_kg, w.reps, prev_reps_at, p_session_id, sid, s.local_date, false);
        end if;
      end loop;
      if cur_reps > prev_reps then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and reps = cur_reps order by coalesce(weight_kg, 0) desc limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'max_reps', cur_reps, null, cur_reps, prev_reps, p_session_id, sid, s.local_date, false);
      end if;

    elsif r.exercise_type = 'bodyweight' then
      select count(distinct session_id), max(reps) into prev_sessions, prev_reps
        from v_working_sets where exercise_id = r.exercise_id and reps is not null and session_occurred_at < s.occurred_at and session_status = 'completed';
      continue when prev_sessions < 1;
      select max(reps) into cur_reps from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and reps is not null;
      if cur_reps > prev_reps then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and reps = cur_reps limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'max_reps', cur_reps, null, cur_reps, prev_reps, p_session_id, sid, s.local_date, false);
      end if;

    elsif r.exercise_type = 'assisted' then
      select count(distinct session_id), min(weight_kg) into prev_sessions, prev_min
        from v_working_sets where exercise_id = r.exercise_id and weight_kg is not null and session_occurred_at < s.occurred_at and session_status = 'completed';
      continue when prev_sessions < 1;
      select min(weight_kg) into cur_min from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg is not null;
      if cur_min is not null and cur_min < prev_min then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg = cur_min order by reps desc nulls last limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'min_assistance', cur_min, cur_min, null, prev_min, p_session_id, sid, s.local_date, true);
      end if;
      for w in select weight_kg, max(reps) as reps from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg is not null and reps is not null group by weight_kg loop
        select max(reps), count(*) into prev_reps_at, prev_hist from v_working_sets
          where exercise_id = r.exercise_id and weight_kg = w.weight_kg and reps is not null and session_occurred_at < s.occurred_at and session_status = 'completed';
        if prev_hist > 0 and w.reps > prev_reps_at then
          select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and weight_kg = w.weight_kg and reps = w.reps limit 1;
          n := n + pfs_add_pr(r.exercise_id, 'best_reps_at_weight', w.reps, w.weight_kg, w.reps, prev_reps_at, p_session_id, sid, s.local_date, false);
        end if;
      end loop;

    elsif r.exercise_type = 'duration' then
      select count(distinct session_id), max(duration_s) into prev_sessions, prev_dur
        from v_working_sets where exercise_id = r.exercise_id and duration_s is not null and session_occurred_at < s.occurred_at and session_status = 'completed';
      continue when prev_sessions < 1;
      select max(duration_s) into cur_dur from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and duration_s is not null;
      if cur_dur > prev_dur then
        select set_id into sid from v_working_sets where session_id = p_session_id and exercise_id = r.exercise_id and duration_s = cur_dur limit 1;
        n := n + pfs_add_pr(r.exercise_id, 'max_duration_s', cur_dur, null, null, prev_dur, p_session_id, sid, s.local_date, false);
      end if;
    end if;
  end loop;

  -- Whole workout, external-load kg only (bodyweight reps and seconds are never added in).
  select sum(pfs_set_volume(exercise_type, weight_kg, reps)) into total from v_working_sets where session_id = p_session_id;
  select max(v), count(*) into prev_total, prev_sessions from (select sum(pfs_set_volume(exercise_type, weight_kg, reps)) v from v_working_sets
    where session_occurred_at < s.occurred_at and session_status = 'completed' group by session_id) q;
  if prev_sessions >= 1 and total > prev_total then
    n := n + pfs_add_pr(null, 'workout_volume', total, null, null, prev_total, p_session_id, null, s.local_date, false);
  end if;
  return n;
end $$;

-- ===== 7. Recompute (after the owner changes an exercise type) ========================================================
-- Re-checks records for every completed session that has sets of the given exercises (all exercises when null). Idempotent: a record
-- is only written when it is new or better. It never changes a set or deletes a record. Run it from SQL as the database owner:
--   select pfs_recompute_records(array['<exercise id>']::uuid[]);
create or replace function pfs_recompute_records(p_exercise_ids uuid[] default null) returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare sid uuid; n integer := 0;
begin
  for sid in select distinct w.session_id from v_working_sets w where w.session_status = 'completed' and (p_exercise_ids is null or w.exercise_id = any (p_exercise_ids)) loop
    n := n + pfs_detect_prs(sid);
  end loop;
  return n;
end $$;

-- The same for the app (owner and a registered device).
create or replace function api_recompute_records(p_device_id uuid, p_exercise_ids uuid[] default null) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare n integer;
begin
  perform pfs_require_device(p_device_id);
  perform pg_advisory_xact_lock(hashtext('pfs_write'));
  n := pfs_recompute_records(p_exercise_ids);
  return jsonb_build_object('data', jsonb_build_object('records_changed', n), 'meta', pfs_meta());
end $$;
grant execute on function api_recompute_records(uuid, uuid[]) to authenticated;

-- ===== 8. Server-side check of the measure a set needs ================================================================
-- Only the new types are checked, so old app builds (which only know weighted exercises) are never refused:
--   duration                                          a completed set needs duration_s
--   bodyweight, weighted_bodyweight, assisted          a completed set needs reps
-- The check runs on insert and when reps, duration_s or completed change, so correcting a note on an old set is never refused.
create or replace function pfs_set_measure_check() returns trigger language plpgsql as $$
declare t text;
begin
  if pfs_restore_allowed() then return new; end if;
  if tg_op = 'UPDATE' and new.reps is not distinct from old.reps and new.duration_s is not distinct from old.duration_s
     and new.completed is not distinct from old.completed then return new; end if;
  if not new.completed then return new; end if;
  select e.exercise_type into t from session_exercises se join exercises e on e.id = se.exercise_id where se.id = new.session_exercise_id;
  if t = 'duration' and new.duration_s is null then
    raise exception 'validation_failed: a timed exercise needs duration_s';
  elsif t in ('bodyweight', 'weighted_bodyweight', 'assisted') and new.reps is null then
    raise exception 'validation_failed: this exercise type needs reps';
  end if;
  return new;
end $$;
drop trigger if exists d_pfs_set_measure_check on sets;
create trigger d_pfs_set_measure_check before insert or update on sets for each row execute function pfs_set_measure_check();

-- Views are not covered by pfs_secure: let the reporting role see everything again (idempotent).
select pfs_grant_reader();
