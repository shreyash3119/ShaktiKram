# Intelligence module

Native Dart implementation of the four Phase F models. Conventions, import boundaries, file ownership, interface expectations and the migration plan are in `docs/INTELLIGENCE_MODULE.md`; the contract is `docs/TECHNICAL_CONTRACT.md` 11.A.

Rules in one line each: `engine/` is pure Dart (no Flutter, no I/O, no clock); model engines never import each other; nothing here imports legacy analytics (`progress_math.dart`, `lifestyle_readiness.dart`, `core/insights`); results are never synced; scientific constants come from `assets/intelligence/`, never from Dart literals.
