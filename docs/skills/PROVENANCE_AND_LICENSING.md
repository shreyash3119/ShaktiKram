# Source provenance and licensing (C2.2)

Registry: `docs/skills/references/sources.json`. S-ids = research manifest ids; R-ids = local reference materials.
| Source | Licence/reuse | What was done | What was NOT done |
|---|---|---|---|
| R_OP OpenProgression | MIT; notice kept at `docs/skills/references/LICENSES/OpenProgression_MIT_LICENSE` | One value used (air squat 20 reps) with attribution; pistol bands cited as context | No bulk import; population bands not treated as readiness |
| R_KAL Kalimory | GPL-3.0-only (descriptions, standards, chains, difficulty) | Read for ladder ORDER only. The catalogue file is declarative Python literals; it was loaded once with Python `exec` to print step names/laterality/difficulty fields for the L-sit, squat and bench_squat chains (the READ_FIRST asked to avoid executing third-party scripts unnecessarily; disclosed here). | Nothing copied: no names, descriptions, cues, prerequisites or numeric standards enter the KB. No Kalimory number is used as a threshold. No GPL material is in this package. |
| R_OG Overcoming Gravity workbook | author reference, not licensed for reuse | Difficulty order of the L-sit (col M) and squat (col AY) families compared | No values copied; order only |
| R_CG Calistgress | link-back wording; no permission for full-data reuse | L-sit chart viewed; single-set marker values (20 s; 10/20/30 s) quoted in `source_values` for comparison | No dataset ingested; the image is not packaged |
| S17 Calisthenics Progressions | proprietary, "do not scrape or ingest" | Values from the research CSVs cited as source values | No data ingested |
| S01 FIG Code of Points, S09, S10, S18, S19 | paraphrase/cite | Cited in rationale only | |
| S23 | Apache-2.0 dataset, unreferenced | Bracketing value only | Not used for thresholds |
| S25, S24, S27 | excluded / do not use | Not used | |
Independently authored: all KB text (stage names, descriptions, cues in `logging_convention`, advisory texts), exercise vocabulary, muscle assignments (`muscle_basis: independent_proposal`), prescriptions, mastery criteria and policy values. Exercise names are common terms. Any value without a source is labelled `independent_policy`.
Redistribution check before release: if Claude A/the owner want to ship R_CG/S17-derived numbers in the app, confirm that quoting single numeric markers with attribution is acceptable; otherwise replace `source_values` with qualitative notes (no engine behaviour depends on `source_values`).

C1.1 note: the synthetic metric-contract KB (`shared/test_vectors/skills/synthetic_kb`) is independently authored test data with no source values; it is never shipped in `application/assets`. Proprietary/reference-only sources (S17, Overcoming Gravity, Calistgress) are cited only as provenance and are not redistributed or presented as open datasets; no raw third-party repository or research file is included in this package.

C2.1: new citations (S02-S06, S08, S11-S15, S31) come from the existing research manifest and are registered in `references/sources.json`; S13-S15 are commercial/community benchmark sources (low quality, cited only as source values, never ingested). Calistgress charts (handstand, pull-up, dip, L-sit) and the Overcoming Gravity workbook were re-read for single markers and ordering only; no proprietary data is redistributed.

C2.2: planche, dragon flag and handstand push-up cite S01, S02, S04, S08, S17, S19, S23 from the existing manifest; S17 values are vendor single-set markers cited as provenance only. No new research was performed.
