#!/usr/bin/env python3
"""Validate the SKX skills knowledge base (SCHEMA + REFERENTIAL validation; no assessment is run).

Checks every skill file under application/assets/skills/ (runtime) and shared/test_vectors/skills/synthetic_kb/
(synthetic metric fixtures, which must NEVER appear in the runtime root):
  JSON Schema 2020-12 validity; unique keys; stage order, prerequisites (acyclic, lower stage), advance_when/milestone/
  mastery references; exercise_key, muscle and equipment vocabulary (repository list + owner-approved additions);
  metric contract compatibility (exercise type, unit, direction/operator, qualifiers, sets_required, window, sets_scope);
  side-specific exercise mappings; mastery set scope (session) and repeatability; catalogue status; source registry;
  recommendation/inference rule files; no 'approved' thresholds in the pilot.
Generic: iterates whatever skills exist; nothing here is specific to L-sit or pistol squat.
Usage (from the repository root):  python3 shared/skills_tools/validate_kb.py        exit code 0 = pass
"""
import sys, json, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from skills_common import *

errors = []
def err(m): errors.append(m)

def check_root(root, synthetic):
    tag = "synthetic" if synthetic else "runtime"
    muscles, base_eq, add_eq = vocab()
    equipment = base_eq | add_eq
    sources = {s["source_id"] for s in load(ROOT / "docs/skills/references/sources.json")["sources"]}
    ev = load(root / "exercises.json")
    for e in schema_errors(ev, "exercise_vocabulary.schema.json"): err(f"[{tag}] exercises.json: {e}")
    ex = {}
    for e in ev["exercises"]:
        k = e["exercise_key"]
        if k in ex: err(f"[{tag}] exercises.json: duplicate key {k}")
        ex[k] = e
        if k.startswith("_"): err(f"[{tag}] exercises.json: exercise_key {k} starts with '_' (reserved for the split placeholder _other, A2 1.5)")
        if synthetic != k.startswith("synth_"): err(f"[{tag}] exercise {k}: synthetic keys (synth_) belong only in the synthetic KB")
    for k, e in ex.items():
        lab = f"[{tag}] exercises.json:{k}"
        for mk in e["muscles"]["primary"] + e["muscles"]["secondary"]:
            if mk not in muscles: err(f"{lab}: muscle '{mk}' not in muscles.json (no new muscles in V1; record a substitution instead)")
        if e["equipment"] not in equipment: err(f"{lab}: equipment '{e['equipment']}' not in equipment.json or equipment_additions.json")
        for ref in ("variant_of", "regression_of", "progression_of", "side_of"):
            if ref in e and e[ref] not in ex: err(f"{lab}: {ref} -> unknown '{e[ref]}'")
        for a in e.get("alternatives", []):
            if a not in ex: err(f"{lab}: alternative unknown '{a}'")
        for s in e["provenance"].get("source_ids", []):
            if s not in sources: err(f"{lab}: unregistered source {s}")
        if e["laterality"] == "unilateral_unsided":
            for side, sk in e["sides"].items():
                c = ex.get(sk)
                if not c or c.get("side_of") != k or c.get("side") != side or c["exercise_type"] != e["exercise_type"] or c["catalogue"]["status"] != e["catalogue"]["status"]:
                    err(f"{lab}: side variant {sk} inconsistent (needs side_of, side, same type, same catalogue status)")
        if e["laterality"] == "unilateral_side_variant" and ex.get(e["side_of"], {}).get("sides", {}).get(e["side"]) != k:
            err(f"{lab}: parent does not list this side key")
    cp_global = {}
    skills = {}
    for p in sorted((root / "skills").glob("*.json")):
        sk = load(p); lab = f"[{tag}] {p.name}"
        for e in schema_errors(sk, "skill.schema.json"): err(f"{lab}: {e}")
        if sk.get("skill_key") != p.stem: err(f"{lab}: skill_key != file name")
        if synthetic != (sk.get("status") == "synthetic_test"): err(f"{lab}: status synthetic_test is required in, and only allowed in, the synthetic KB")
        if sk.get("status") != "synthetic_test" and sk.get("skill_key", "").startswith("synth_"): err(f"{lab}: synth_ skill in runtime KB")
        skills[sk["skill_key"]] = sk
        stage_keys = [s["stage_key"] for s in sk["stages"]]
        if len(set(stage_keys)) != len(stage_keys): err(f"{lab}: duplicate stage_key")
        if [s["order"] for s in sk["stages"]] != list(range(1, len(sk["stages"]) + 1)): err(f"{lab}: stage order must be 1..n contiguous and listed in order")
        cps = {}
        for st in sk["stages"]:
            for c in st["checkpoints"]:
                if c["checkpoint_key"] in cps: err(f"{lab}: duplicate checkpoint {c['checkpoint_key']}")
                cps[c["checkpoint_key"]] = (st, c)
        cp_global[sk["skill_key"]] = cps
        order = {s["stage_key"]: s["order"] for s in sk["stages"]}
        for st in sk["stages"]:
            sl = f"{lab}:{st['stage_key']}"
            for pr in st["prerequisites"]:
                if pr["kind"] == "stage":
                    if pr["stage_key"] not in order: err(f"{sl}: prerequisite stage unknown {pr['stage_key']}")
                    elif order[pr["stage_key"]] >= st["order"]: err(f"{sl}: prerequisite must be a LOWER stage (acyclic)")
                else:
                    rc = pr["readiness_checkpoint"]
                    if rc not in cps or cps[rc][1]["scope"] != "readiness": err(f"{sl}: readiness prerequisite invalid")
                    if pr["mandatory"]: err(f"{sl}: mandatory readiness prerequisites are not defined in v1 (no adequate source)")
                if "or_checkpoint" in pr and pr["or_checkpoint"] not in cps: err(f"{sl}: or_checkpoint unknown")
            own = {c["checkpoint_key"] for c in st["checkpoints"]}
            aw = st["advance_when"]
            for g in [aw["all"]] + aw.get("any_of", []):
                for k in g:
                    if k not in own: err(f"{sl}: advance_when references checkpoint not in stage: {k}")
                    elif cps[k][1]["scope"] != "advance": err(f"{sl}: advance_when checkpoint {k} must have scope advance")
            for c in st["checkpoints"]:
                cl = f"{sl}:{c['checkpoint_key']}"
                if c["scope"] == "advance" and c["checkpoint_key"] not in aw["all"] and not any(c["checkpoint_key"] in g for g in aw.get("any_of", [])): err(f"{cl}: advance checkpoint unused by advance_when")
                for s in c["provenance"]["source_ids"]:
                    if s not in sources: err(f"{cl}: unregistered source {s}")
                if c["provenance"]["status"] == "approved": err(f"{cl}: pilot thresholds must stay 'proposed' until the KB freeze (O2)")
                if c["evidence"] == "self_report":
                    if c.get("exercise_key") or c.get("metric"): err(f"{cl}: self_report checkpoint must not carry exercise/metric")
                    continue
                e = ex.get(c["exercise_key"])
                if not e: err(f"{cl}: exercise_key unknown {c['exercise_key']}"); continue
                M = METRICS.get(c["metric"])
                if not M: err(f"{cl}: unknown metric {c['metric']}"); continue
                if c["metric"] in ("best_added_kg", "relative_added_load", "best_assistance_kg", "e1rm") and e["exercise_type"] == "duration": err(f"{cl}: load metric {c['metric']} is not allowed on a duration exercise (A2 2.2; weighted holds are not trackable in v1)")
                elif e["exercise_type"] not in M["exercise_types"]: err(f"{cl}: metric {c['metric']} incompatible with exercise_type {e['exercise_type']} (allowed {M['exercise_types']})")
                if c["unit"] != M["unit"]: err(f"{cl}: unit must be {M['unit']} for {c['metric']}")
                if c["op"] not in M["operators"]: err(f"{cl}: operator {c['op']} not valid for {c['metric']} ({M['direction']}; allowed {M['operators']})")
                if M["sets_required"] == "exactly_1" and c["sets_required"] != 1: err(f"{cl}: {c['metric']} requires sets_required 1")
                if M["window"] == "required" and c["within_days"] is None: err(f"{cl}: {c['metric']} requires within_days")
                scope = c.get("sets_scope", "window")
                if scope == "session" and M["kind"] != "per_set": err(f"{cl}: sets_scope session only applies to per-set metrics")
                for q in ("min_reps", "min_hold_s"):
                    if q in c:
                        if q not in M["qualifiers"]: err(f"{cl}: qualifier {q} not allowed for {c['metric']}")
                        if q == "min_reps" and e["exercise_type"] == "duration": err(f"{cl}: min_reps on a duration exercise")
                        if q == "min_hold_s" and e["exercise_type"] != "duration": err(f"{cl}: min_hold_s only for duration exercises")
                if c["metric"] in ("best_added_kg", "relative_added_load", "best_assistance_kg") and e["exercise_type"] != "duration" and "min_reps" not in c:
                    pass  # optional qualifier; absent = any rep count
                if "side_requirement" in c:
                    if e["laterality"] != "unilateral_unsided": err(f"{cl}: side_requirement needs an unsided unilateral parent exercise")
                    got = {x["side"]: x["exercise_key"] for x in c["side_requirement"]["sides"]}
                    if got != e.get("sides"): err(f"{cl}: side keys do not match exercise vocabulary")
                    for sk_ in got.values():
                        if sk_ in ex and ex[sk_]["exercise_type"] not in M["exercise_types"]: err(f"{cl}: side exercise type incompatible with metric")
                elif e["laterality"] in ("unilateral_unsided", "unilateral_side_variant"): err(f"{cl}: unilateral exercise used without side_requirement")
            for x in st["exercises"]:
                if x["exercise_key"] not in ex: err(f"{sl}: exercise unknown {x['exercise_key']}"); continue
                t = ex[x["exercise_key"]]["exercise_type"]; pr = x["prescription"]
                if t == "duration" and "hold_s" not in pr: err(f"{sl}:{x['exercise_key']}: duration exercise needs hold_s prescription (never seconds as reps)")
                if t != "duration" and "reps" not in pr: err(f"{sl}:{x['exercise_key']}: rep exercise needs reps prescription")
                if ex[x["exercise_key"]]["laterality"] == "unilateral_unsided" and pr.get("per_side") is not True: err(f"{sl}:{x['exercise_key']}: unilateral prescription must be per_side")
            if not any(x["role"] == "main" for x in st["exercises"]): err(f"{sl}: no main exercise")
            used = set()
            for c in st["checkpoints"]:
                if c["evidence"] != "self_report":
                    used.add(c["exercise_key"]); used |= {y["exercise_key"] for y in c.get("side_requirement", {}).get("sides", [])}
            for x in st["exercises"]:
                direct = x["evidence_relation"] == "direct"
                if direct and x["exercise_key"] not in used: err(f"{sl}:{x['exercise_key']}: evidence_relation direct but no checkpoint of this stage uses it")
                if not direct and x["exercise_key"] in used: err(f"{sl}:{x['exercise_key']}: a checkpoint of this stage uses it, so its evidence_relation must be direct")
            ms = aw.get("min_sessions")
            if ms is not None:
                groups = [aw["all"] + g for g in aw["any_of"]] if aw.get("any_of") else [aw["all"]]
                for g in groups:
                    lg = [cps[k][1] for k in g if k in cps and cps[k][1]["evidence"] != "self_report"]
                    if not lg: err(f"{sl}: advance_when.min_sessions needs a logged per-set checkpoint in every evaluated group {g} (attested checkpoints contribute no dates, A2 2.3)")
                    for c in lg:
                        if METRICS[c["metric"]]["kind"] != "per_set": err(f"{sl}: stage min_sessions cannot count dates from aggregate metric {c['metric']} ({c['checkpoint_key']})")
        # milestones / mastery
        for name, m in (("first_achievement", sk["milestones"]["first_achievement"]), ("proficiency", sk["milestones"]["proficiency"]), ("mastery", sk["mastery"])):
            if m["stage_key"] not in order: err(f"{lab}: {name} stage unknown")
            for k in m["checkpoints"]:
                if k not in cps: err(f"{lab}: {name} checkpoint unknown {k}")
                elif cps[k][0]["stage_key"] != m["stage_key"]: err(f"{lab}: {name} checkpoint {k} not in stage {m['stage_key']}")
        mk = [cps[k][1] for k in sk["mastery"]["checkpoints"] if k in cps]
        if not any(c["evidence"] == "self_report" for c in mk) and sk["status"] == "pilot": err(f"{lab}: pilot mastery must include a self_report technique checkpoint (O10)")
        for c in mk:
            if c["evidence"] != "self_report":
                if c.get("sets_scope") != "session": err(f"{lab}: mastery checkpoint {c['checkpoint_key']} must use sets_scope session (O3)")
                if c["scope"] != "milestone": err(f"{lab}: mastery checkpoint {c['checkpoint_key']} must have scope milestone")
        for k in sk["milestones"]["first_achievement"]["checkpoints"] + sk["milestones"]["proficiency"]["checkpoints"]:
            if k in cps and cps[k][1]["evidence"] == "self_report": err(f"{lab}: first achievement / proficiency must be logged-only")
        if sk["maintenance"]["exercise_key"] not in ex: err(f"{lab}: maintenance exercise unknown")
        for rd in sk["readiness"]:
            if rd["checkpoint_key"] not in cps or cps[rd["checkpoint_key"]][1]["scope"] != "readiness": err(f"{lab}: readiness entry invalid")
        for s in sk["source_ids"]:
            if s not in sources: err(f"{lab}: unregistered source {s}")
        for mv in sk["missing_vocabulary"]:
            if mv["kind"] == "muscle" and mv["needed"] in muscles: err(f"{lab}: missing_vocabulary lists existing muscle {mv['needed']}")
            if mv["kind"] == "equipment" and mv["needed"] in base_eq: err(f"{lab}: missing_vocabulary lists existing equipment {mv['needed']}")
        if sk["policy"]["status"] == "approved" or sk["mastery"]["status"] == "approved": err(f"{lab}: pilot policy/mastery must stay 'proposed' until the KB freeze (O2)")
        for dep in sk["dependencies"]:
            if dep["skill_key"] not in {p2.stem for p2 in (root / "skills").glob("*.json")}: err(f"{lab}: dependency skill unknown {dep['skill_key']}")
        print(f"[kb:{tag}] {p.name}: {len(sk['stages'])} stages, {len(cps)} checkpoints")
    # equipment usage must resolve; additions must not duplicate base keys
    if not synthetic and (add_eq & base_eq): err(f"equipment_additions duplicates repository keys: {sorted(add_eq & base_eq)}")
    print(f"[kb:{tag}] exercises: {len(ex)}")
    return ex, skills

def check_rules(rt=None):
    rt = rt or RUNTIME
    mc = load(rt / "rules/metric_contract.json")
    for e in schema_errors(mc, "metric_contract.schema.json"): err(f"metric_contract.json: {e}")
    for name, M in mc["metrics"].items():
        low = M["direction"] == "lower_is_better"
        if any((o in (">=", ">")) == low for o in M["operators"]): err(f"metric_contract.json:{name}: operators inconsistent with direction")
    need = {"best_reps", "best_hold_s", "best_added_kg", "best_assistance_kg", "total_reps_in_session", "sessions_count", "weekly_frequency", "relative_added_load", "e1rm"}
    if set(mc["metrics"]) != need: err("metric_contract.json: must define exactly the nine contract metrics")
    inf = load(rt / "rules/inference_rules.json")
    for e in schema_errors(inf, "inference_rules.schema.json"): err(f"inference_rules.json: {e}")
    ids = [r["rule_id"] for r in inf["rules"]]
    if len(set(ids)) != len(ids): err("inference_rules.json: duplicate rule ids")
    rr = load(rt / "rules/recommendation_rules.json")
    for e in schema_errors(rr, "recommendation_rules.schema.json"): err(f"recommendation_rules.json: {e}")
    ids = [r["rule_id"] for r in rr["rules"]]
    if len(set(ids)) != len(ids): err("recommendation_rules.json: duplicate rule ids")
    codes = [r["reason_code"] for r in rr["rules"]]
    if len(set(codes)) != len(codes): err("recommendation_rules.json: duplicate reason codes")
    cont = [r for r in rr["rules"] if r["kind"] == "continue"]
    if len(cont) != 1 or cont[0]["reason_code"] != "ALREADY_IN_SPLIT": err("recommendation_rules.json: exactly one continue rule with reason_code ALREADY_IN_SPLIT required")
    for kind in ("add", "modify", "replace", "remove", "note", "continue"):
        if not any(r["kind"] == kind for r in rr["rules"]): err(f"recommendation_rules.json: no rule of kind {kind}")
    for f in ("split_days", "split_exercise_keys", "equipment_available", "restricted_exercise_keys", "active_skill_keys", "protected_exercise_keys"):
        if f not in {c["field"] for c in rr["context"]}: err(f"recommendation_rules.json: context field {f} missing")
    print(f"[kb] rules: {len(mc['metrics'])} metrics, {len(inf['rules'])} inference rules, {len(rr['rules'])} recommendation rules")

def validate(rt=None, syn=None, include_synth=True):
    """Run every check and return the list of problems (callable by selftest_kb.py on mutated copies)."""
    rt = rt or RUNTIME; syn = syn if syn is not None else SYNTH
    errors.clear()
    for sf in SCHEMA.glob("*.schema.json"): Draft202012Validator.check_schema(load(sf))
    if (rt / "synthetic_kb").exists() or (rt.parent / "synthetic_kb").exists(): err("synthetic KBs must never be placed under application/assets (A2 1.11)")
    check_root(rt, False)
    if include_synth and syn.exists(): check_root(syn, True)
    check_rules(rt)
    return list(errors)

def main():
    problems = validate()
    if problems:
        print(f"\nFAIL: {len(problems)} problem(s)")
        for e in problems: print(" -", e)
        sys.exit(1)
    print("PASS: knowledge base valid (schema + referential integrity). No assessment was executed.")
if __name__ == "__main__": main()
