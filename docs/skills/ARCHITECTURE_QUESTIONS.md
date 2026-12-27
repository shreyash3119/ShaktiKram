# Unresolved architecture questions (C2.1, single list)
A2 answered all earlier questions. Remaining, each with the implemented default:
1. **Catalogue overlap for 33 new exercises.** Likely already present: `pull_up`, `parallel_bar_dip`, `dead_hang`/`scapular_pull_up` variants. B name-checks the 144 keys first (A2 5d) and reuses stable ids where movements are equivalent; chin-up, straight-bar dip, negative and weighted pull-ups stay separate rows.
2. **Equipment.** New exercises use approved keys `box_step`, `wall`, `rings` (vocabulary-only ring row) and the existing `resistance_bands`, `pull_up_bar`, `dip_station`. B adds the approved keys by migration before seeding.
3. **Assisted types without a target.** `band_assisted_pull_up` and `band_assisted_bar_muscle_up` are `assisted` exercises used as supporting work only (no source gives an assistance target). Confirm the app records band assistance as `weight_kg`.
4. **Optional relative-load marker.** `mu_weighted_pull_up_rel_30` (weighted pull-up, 0.30 of bodyweight, optional, never gates) is the only shipped use of `relative_added_load`; it needs a dated bodyweight series. Confirm or drop.
5. **Merge `activation_id` / `estimated_stage_key` inputs and `dismissals` shape** (RULES 18.7) are my reading of A2 2.4; confirm field names.
6. **Alternative-group repeatability reporting.** `dates_current` shows the completing group's count, else the first checkpoint-satisfied group's, else the best (RULES 18.6). Confirm.
7. **Stage `basis` and `dates_*` fields** are additive extension fields beyond A1/A2 (B ignores unknown keys).
