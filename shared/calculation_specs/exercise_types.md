# Exercise types

Every exercise has a type. The type says what the numbers on a set mean. It lives in `exercises.exercise_type` (vocabulary `exercise_type`), default `weighted`.
The server rules are written once, in SQL: `pfs_exercise_measure(type)` and the helpers `pfs_set_volume`, `pfs_set_e1rm`. Views, records and suggestions use them.

| Type | `sets.weight_kg` means | `sets.reps` | `sets.duration_s` | Progress means |
| --- | --- | --- | --- | --- |
| `weighted` | the load | optional (as before) | null | more load or reps at a load |
| `bodyweight` | not applicable (NULL; 0 is read the same) | required | null | more reps |
| `weighted_bodyweight` | added load on top of body weight; NULL or 0 = none | required | null | more added load, or more reps |
| `assisted` | assistance in kg, **lower is better** | required | null | less assistance, then more reps |
| `duration` | not applicable | optional | required (seconds) | longer holds |

NULL means "not applicable or not recorded". 0 means "recorded as zero". Neither is converted into the other. No body weight is stored on a set and none is assumed.
Units are never added together: kg volume, reps and seconds are separate figures everywhere.

## Which figures each type has
| Figure | weighted | bodyweight | weighted_bodyweight | assisted | duration |
| --- | --- | --- | --- | --- | --- |
| kg volume (`weight x reps`) | yes | no | added load only | no | no |
| top weight | load | no | added load | no | no |
| estimated 1RM | of the load | no | of the added load only (none when nothing was added) | no | no |
| most reps in a set | yes | yes | yes | yes | no |
| longest set (s) | no | no | no | no | yes |
| lowest assistance | no | no | no | yes | no |

`volume_kg` in sessions, weeks and reports is the sum of the "kg volume" column only. Reps without a load are `bodyweight_reps`; seconds are `duration_total_s`.
Whole-workout volume (`workout_volume`) uses the same rule.

## Personal records
A record needs an earlier session of the same exercise (the first session sets the baseline). Records are history: they are never deleted and a later correction cannot remove one.

| Type | Kinds |
| --- | --- |
| weighted | `max_weight`, `est_1rm`, `session_volume`, `best_reps_at_weight` (unchanged) |
| bodyweight | `max_reps` |
| weighted_bodyweight | `max_added_weight` (added load above 0), `est_1rm` (of the added load), `best_reps_at_weight` (added load above 0), `max_reps` |
| assisted | `min_assistance`, `best_reps_at_weight` (at the same assistance) |
| duration | `max_duration_s` |
| all | `workout_volume` (external-load kg of the workout) |

Sign convention for `min_assistance`: `value` is the lowest assistance in kg (positive), `previous_value` is the earlier, higher value, and the record is better when `value` is LOWER.
A record row for the same workout and kind is replaced only by a better value in that direction.
Zero assistance is a recorded value (a record when the earlier best was above 0); a missing assistance is ignored.

## Trend
Same rule as `strength.md` (last 4 completed sessions within 56 days, oldest first, at least 4 needed), on the measure of the type:
`weighted` and `weighted_bodyweight` with a load: best estimated 1RM; `bodyweight` (and any exercise without a usable load): most reps in a set; `duration`: longest set;
`assisted`: lowest assistance with `lower_is_better`: improving when the latest is at least 1.0% below the first, declining when it is more than 5% above the best (lowest) value.
`change_pct` is always (last - first) / first, so for assistance a NEGATIVE change is an improvement. If the first assistance value is 0 there is no trend.
The measure used is returned in `v_exercise_trends.measure`.

## Next-session suggestion
Same double progression as `strength.md` for `weighted`. Others (input `exercise_type`, default `weighted`):
- `bodyweight`: no weight is ever suggested. Fewer sets than prescribed, or reps below the range, or no reps in reserve: `repeat`. Otherwise `add_reps` (one more rep, capped at the top of the range; past the top of the range `top_of_range_bodyweight`, one more rep without a cap; adding load is optional).
- `weighted_bodyweight`: the weighted rules with NULL weight read as 0 added load, so a first weight step is suggested when every set reaches the top of the range.
- `assisted`: the weighted rules read with assistance as the weight; the working assistance of a tie is the LOWER one. At the top of the range the action is `reduce_assistance` by one step (never below 0). At 0 assistance it becomes `add_reps`.
- `duration`: `add_duration` adds `duration_step_s` (default 5) to the shortest set when every prescribed set was completed; fewer sets: `repeat`.
New actions: `reduce_assistance`, `add_duration`. New reason codes: `top_of_range_bodyweight`, `duration_progress`.
Suggestions are optional and are never applied automatically. Test cases: `shared/test_vectors/progression_types.json`, `trend_types.json`.
