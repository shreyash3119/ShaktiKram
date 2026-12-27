# Research reconciliation: L-sit and pistol squat (C1.1; unchanged research, updated paths)

Nothing below is a validated standard. Source values are shown for transparency; no incompatible protocols were averaged. "Single best set", "N working sets" and competition validity are different things and are kept apart. Observational and population values are context, not targets.

## L-sit
| Question | S17 (vendor) | R_CG (Calistgress) | R_OG (Overcoming Gravity) | R_KAL (GPL, order only) | Other | SKX decision |
|---|---|---|---|---|---|---|
| Ladder | foot-supported, one leg up, tuck, one leg out, full (guide: 5 steps; checker lists 6 - internal conflict C06) | tuck, L-sit 10/20/30 | tuck, 1-leg bent, L-sit, straddle, V-sit family | foot-supported, tuck, one-leg, full, V-sit | S23: 3 steps | 4 evidence stages: foot-supported, tuck, one-leg-extended, full. Foot-supported is skippable and a non-mandatory prerequisite (only two references include it). "One leg up" is not modelled separately (ambiguous vs foot-supported). Straddle/V-sit are next skills, out of scope. The proposed 5th "mastery" stage is a milestone, not a stage. |
| Intermediate-stage hold | 30 s single best set (move-on) | tuck 20 s single set | order only | n/a (value not used) | none | **20 s x 2 sets** (lower bound of 20-30 s plus repeatability), `source_range`, proposed |
| First full L-sit | 5 s (L1) | 10 s | order only | n/a | FIG 2 s, judged, competition recognition, not a training target (S01) | **5 s x 1 set** = first achievement only |
| Repeatable full L-sit | 15 s (L2) | 20 s | | | S23 15-30 s (unreferenced) | **15 s x 2 sets** = proficiency / stage completion |
| Mastery | 30 s is move-on, not mastery | 30 s top rung | | | none: gap G06 | **20 s x 3 sets in ONE session on >= 3 distinct local dates + form self-confirmed (O3)**, `independent_policy` with rationale. Source 30 s move-on is explicitly not used as mastery. |
| Support hold | 30 s (dip guide) | | | | IR07 | optional direct checkpoint only (`ls_support_hold_30s`), never gates, never implies compression |
| Technique | judged by angle tiers (S01) | "clean" seconds | | | | `ls_full_form_confirmed` self-report; logs cannot show leg height or arm straightness |
| Surface | floor/parallettes/bars/rings not interchangeable | | | | | Not distinguished in v1 (one key); rings excluded; flagged |

## Pistol squat
| Question | S17 | R_OG | R_OP (MIT) | R_KAL (order only) | Other | SKX decision |
|---|---|---|---|---|---|---|
| Ladder | bilateral squat, split/step-up, partial/assisted pistol (alt box pistol), pistol | parallel squat, full squat, side-to-side squat, pistol, weighted pistols | no pistol chain; air-squat foundation | assisted/full squat, split, bulgarian, assisted pistol, shrimp, pistol; separate bench path | S23: shrimp/skater as alt branch | squat foundation, split-stance strength, assisted-or-box pistol (alternative paths via `any_of`), pistol. Shrimp = support drill only (placement conflicts). Side-to-side squat and bulgarian split squat not modelled (single source each). Weighted pistol out of scope. |
| Numeric targets | pistol 1 / 3 / 5 reps per leg (L1/L2/L3); no numbers for earlier steps | order only | air squat 20 reps (foundation); pistol benchmark bands per leg: intermediate 1-3, intermediate+ 4-8, advanced 9-15 (population percentiles, description says "alternating ... per leg": ambiguous) | values not used | none | squat 20 reps (R_OP, single_source); pistol **1 / 3 x 2 sets** per leg (S17 values + repeatability policy); split-squat 8 reps x 2 and assisted/box pistol 5 reps x 2 are **independent policy, no source value**; mastery 5 reps x 3 sets per leg in ONE session on >= 3 distinct local dates per leg + form self-confirmed (O3) (`independent_policy`). OP bands are not used as readiness. |
| Weaker side | weaker leg governs | | per-leg standards | | IR16 | enforced via `side_requirement` and side exercise keys |
| Mobility gate | | | | | S09/S10: weight-bearing dorsiflexion relates to single-leg-squat kinematics, no minimum; S25 "120 degrees" excluded (C08) | no numeric gate; advisory self-report flag `ps_mobility_confirmed`; no mandatory readiness |
| Mastery | | | | | none (PS03) | as above, proposed |

## How the research READ_FIRST requirements were handled
- **IR07** (support hold "indirect"): modelled as a direct, separate, optional checkpoint with no cross-inference (SR07), so no L-sit hold is ever fabricated.
- **IR14/IR17 mixed outcomes:** split per checkpoint: bilateral squat evidence is direct for the squat stage only and denied for pistol stages (SR06).
- **IR26** (N distinct days) treated as application policy: expressed as `sets_required` and `min_sessions`, configurable and unvalidated (SR12).
- **IR16** (weaker leg) honoured; unlogged side stays unknown (SR10, SR11).
- **S23** (unreferenced compilation) only appears as a bracketing value; its ordering is not authoritative. **S17** values are cited as single vendor values, not ingested. **S24/S25/S27** unused.
- **Mandatory readiness:** none defined (no adequate source); advisory flags only, strength never clears them.
- **Cross-skill prerequisite typing** (HP_S4 case) is not exercised in the pilot; `skill.dependencies` is the typed slot.
- **Counts of thresholds by basis:** L-sit logged checkpoints: 5 source_range, 1 single_source, 1 independent_policy; pistol: 3 single_source, 4 independent_policy; plus 3 self-report prompts. Every checkpoint is `proposed`; none is `approved`.

## C2.1 skills (research reused, no new investigation)
- **Strict bar muscle-up (6 stages):** hang -> negative pull-up -> strict pull-up (8x2; range 8-20 across sources, none validated: C01/MU07) -> chest-to-bar (5x2; S15 5 vs S13 12+) + straight-bar dip (10x2; S13 10-15, CG 12) -> transition with assistance (independent thresholds; no source) -> strict muscle-up (1 / 3x2 / mastery 3 sets of 3 on 3 dates; S17 L1/L2, 5-rep move-on not used). Kipping-before-strict ordering (OG, S23, C09) not adopted. Parallel-bar dips are indirect (IR03); strong pull-ups never verify later stages (IR02, IR04).
- **Freestanding handstand (3 stages):** elevated pike hold 30 s (CG) -> chest-to-wall 15 s x2 (S17 15-20 gate; CG 30/60) -> freestanding 5 s first achievement (S01 2 s judged, S17 5, S03 4-6, S04 mean 6.5, CG 10) / 15 s x2 proficiency / mastery 20 s x3 (30 s is convention, C07). Wall holds are never freestanding evidence (IR08); alignment is self-report; pressing strength gives no balance inference (IR10).
- **Front lever (5 stages):** pull-up foundation (5; S17 L2, CG 3) -> tuck 15 s x3 (C03: 5x15 / 3x30 / 1x60 protocols not conflated) -> advanced tuck (mirrored, no source) -> intermediate as alternative paths straddle / one-leg / half-lay (branch order differs: OG, S17, S31) -> full (3 s first, 6 s x2 proficiency, mastery 8 s x3).
- Kalimory was not consulted in C2.1; Overcoming Gravity (order only) and Calistgress charts (single-set markers) are cited as provenance, not ingested.

## C2.2 skills (research reused, no new investigation)
- **Full planche (6 stages):** push-up -> planche lean 30 s x2 (S17 ladder; single vendor source) -> tuck (no source; mirrored) -> advanced tuck 10 s x2 (C04: 15 s vendor, 10-15 s vs 60 s unresolved) -> straddle or half-lay as alternative paths (no source) -> full 3 s / 6 s x2 (S17 L1/L2; FIG 2 s) / mastery 8 s x3. The only study (S02) is a rings sample; floor/parallettes/rings are not interchangeable. Push-ups, pseudo-planche push-ups, frog stand and assist exercises never satisfy holds (IR14, IR15).
- **Dragon flag (5 stages):** leg raise -> tuck negative -> advanced tuck or half-lay (alternative paths) -> straddle -> full. S17's 5-clean-rep rule is applied per step ('clean' = controlled; no peer-reviewed standard, DF02); full 1 / 3 x2 / mastery 3 sets of 3. Hanging leg raises and hollow holds never satisfy a stage (IR20). Neck/shoulder setup is an advisory self-report flag (IR19).
- **Handstand push-up (4 stages):** pike push-up -> wall negative -> wall HSPU -> freestanding HSPU. Only the last step has vendor values (S17 1/3/5, HP01); earlier steps are independent proposals. Wall reps never satisfy freestanding stages (IR21); freestanding implies wall for placement only (IR22); balance comes from the handstand skill, not strength logs (IR08).
- **Asymmetry:** none of the three needs left/right evidence. One-leg or half-lay variants do not record the extended side and asymmetry is not assessed; no both-side mastery is ever inferred.
