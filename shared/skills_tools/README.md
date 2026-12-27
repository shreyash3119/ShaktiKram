# skills_tools

Python 3 validators (no runtime engine). Requires `pip install jsonschema` (4.x, Draft 2020-12 support).
From the repository root:

    python3 shared/skills_tools/validate_kb.py        # schema + referential + metric-contract validation of the KB
    python3 shared/skills_tools/validate_vectors.py   # vector schema, references, fixture arithmetic, invariants

Layout: `schema/` JSON Schema 2020-12 files; `vocabulary/` copies of muscles.json/equipment.json plus the owner-approved
`equipment_additions.json`; `metric_contract.json` lives with the runtime rules; `coverage_requirements.json` is the
data-driven scenario list (add a skill there, no code change). Nothing here is specific to L-sit or pistol squat.
`skills_common.py` contains a checkpoint-level FIXTURE derivation used only to cross-check hand-derived vectors. It is not
an assessment engine and must not be ported as one; Claude B implements the engine in Dart.
