#!/usr/bin/env python3
"""Validate SKX skills test vectors: SCHEMA + REFERENTIAL + FIXTURE-ARITHMETIC linting. NOT an engine.

Executed checks (machine-verified):
  1 schema          every vector file against schema/test_vector.schema.json
  2 referential     stage/checkpoint/exercise/reason-code keys, evidence refs -> real sets in that case's input
  3 fixture arithmetic (checkpoint level + a few scalar fields): re-derives from the INPUT sets, for every checkpoint a vector
    asserts: status, best_value, achieved_on, evidence (all nine metrics, sets_scope, qualifiers, per-side rule, unsided
    upper bound, attestations, bodyweight series, owner reset); `mastered` (session-complete dates, per side);
    extension scalars: highest_verified / highest_attested / highest_historical (achieved) / highest_historical_engaged stage,
    historical_exceeds_current, placement_basis, milestone states + first_achieved_on, technique_confirmed, evidence_gap,
    stale_only, historical_best_value, ignored_evidence / ignored_sets.
  4 recommendation / merge INVARIANTS: ids follow the documented SHA-256 recipe, priorities equal rule priorities, continue
    items carry day_label + next_checkpoint_key, unilateral exercises resolve to side rows, restricted exercises are never
    recommended, merged cards <= cap, protected exercises are never replaced/removed (except restriction removals), etc.
NOT verified here (hand-derived, pending Claude B's Dart engine): estimated_stage_key, confidence, stage statuses,
  stage_skips, stages[].basis, recommendation selection/ordering, merge selection/ordering. Passing this script does not
  prove that any engine works.
Usage (repo root):  python3 shared/skills_tools/validate_vectors.py      exit code 0 = pass
"""
import sys, json, pathlib, datetime as dt
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from skills_common import *

errors = []
def err(m): errors.append(m)
STATUS_CP = {"met", "not_met", "unverified", "attested"}
STATUS_ST = {"verified", "partially_verified", "unverified", "not_started", "attested"}
SKIP_REASONS = {"implied_by_higher_stage", "implied_by_historical_stage", "owner_override"}
BASIS = {"current_evidence", "stale_reentry", "override", "none"}
STAGE_BASIS = {"logged_complete", "self_attested_complete", "engaged_incomplete", "implied_by_higher_stage", "implied_by_historical_stage", "owner_override", "stale_only", "none"}
ACTIONABLE = {"add", "modify", "replace", "remove"}
def close(a, b): return (a is None and b is None) or (a is not None and b is not None and abs(a - b) <= 0.005)

# ---------------------------------------------------------------- input lint
def lint_input(inp, ex, label):
    for k in ("as_of", "bodyweight_kg", "bodyweight_series", "history", "attestations", "overrides"):
        if k not in inp: err(f"{label}: input missing '{k}'")
    D(inp["as_of"]); prev = None
    for e in inp["bodyweight_series"]:
        d = D(e["local_date"])
        if prev and d < prev: err(f"{label}: bodyweight_series must be ascending")
        prev = d
    ids = set()
    for h in inp["history"]:
        e = ex.get(h["exercise_key"])
        for se in h["sessions"]:
            D(se["local_date"])
            for s in se["sets"]:
                for f in ("set_id", "set_type", "completed", "reps", "weight_kg", "duration_s", "rpe", "rir"):
                    if f not in s: err(f"{label}: set {s.get('set_id')} missing field {f} (missing must be null, not absent)")
                key = (se["session_id"], s["set_id"], h["exercise_key"])
                if key in ids: err(f"{label}: duplicate set {s['set_id']}")
                ids.add(key)
    for o in inp["overrides"]:
        if o["kind"] not in ("start_at", "skip", "reset"): err(f"{label}: bad override kind")

def set_index(inp): return {(se["session_id"], s["set_id"]) for h in inp["history"] for se in h["sessions"] for s in se["sets"]}

def universal_ignored(inp, ex):
    """Universal ignore reasons for sets of KB exercises (precedence FUTURE_DATED, BEFORE_RESET, TYPE_MISMATCH, NOT_WORKING, NOT_COMPLETED, INVALID_VALUE)."""
    out = {}; as_of = D(inp["as_of"]); rs = reset_date(inp)
    for h in inp["history"]:
        e = ex.get(h["exercise_key"])
        if not e: continue
        for se in h["sessions"]:
            d = D(se["local_date"])
            for s in se["sets"]:
                if d > as_of: r = "FUTURE_DATED"
                elif rs and d <= rs: r = "BEFORE_RESET"
                elif h["type"] != e["exercise_type"]: r = "TYPE_MISMATCH"
                elif s["set_type"] != "working": r = "NOT_WORKING"
                elif s["completed"] is not True: r = "NOT_COMPLETED"
                elif e["exercise_type"] == "duration" and not (isinstance(s["duration_s"], int) and 1 <= s["duration_s"] <= 86400): r = "INVALID_VALUE"
                elif e["exercise_type"] != "duration" and not (isinstance(s["reps"], int) and s["reps"] >= 1): r = "INVALID_VALUE"
                else: continue
                out[s["set_id"]] = r
    return out

# ---------------------------------------------------------------- stage-level scalar derivations (extension fields only)
def stage_keys_used(st):
    keys = set()
    for c in st["checkpoints"]:
        if c.get("placement") and c["evidence"] != "self_report":
            keys.add(c["exercise_key"])
            for s in c.get("side_requirement", {}).get("sides", []): keys.add(s["exercise_key"])
    return keys

def engaged(st, ex, inp, historical):
    rs = None if historical else reset_date(inp); as_of = D(inp["as_of"])
    cp0 = {"metric": "best_reps"}
    for h in inp["history"]:
        if h["exercise_key"] not in stage_keys_used(st) or h["type"] != ex[h["exercise_key"]]["exercise_type"]: continue
        et = h["type"]
        for se in h["sessions"]:
            d = D(se["local_date"])
            if d > as_of or (rs and d <= rs): continue
            wmax = max([c["within_days"] for c in st["checkpoints"] if c.get("placement") and c["evidence"] != "self_report"] or [0])
            if not historical and wmax and d < as_of - dt.timedelta(days=wmax): continue
            for s in se["sets"]:
                if s["set_type"] != "working" or s["completed"] is not True: continue
                if (et == "duration" and isinstance(s["duration_s"], int) and 1 <= s["duration_s"] <= 86400) or (et != "duration" and isinstance(s["reps"], int) and s["reps"] >= 1): return True
    return False

def stage_state(kb, st, ex, inp, historical):
    """verified | attested | None, using A2 2.3 completion (checkpoints met AND stage-level dates when advance_when.min_sessions is set)."""
    return stage_eval(kb, st, ex, inp, historical)["kind"]

def scalars(kb, ex, inp):
    stages = kb["stages"]; pol = kb["policy"]; out = {}
    cur = {s["stage_key"]: stage_state(kb, s, ex, inp, False) for s in stages}
    his = {s["stage_key"]: stage_state(kb, s, ex, inp, True) for s in stages}
    hi = lambda pred: next((s["stage_key"] for s in reversed(stages) if pred(s)), None)
    out["highest_verified_stage_key"] = hi(lambda s: cur[s["stage_key"]] == "verified")
    out["highest_attested_stage_key"] = hi(lambda s: cur[s["stage_key"]] == "attested")
    out["highest_historical_stage_key"] = hi(lambda s: his[s["stage_key"]] is not None)
    out["highest_historical_engaged_stage_key"] = hi(lambda s: engaged(s, ex, inp, True))
    cur_top = max([s["order"] for s in stages if engaged(s, ex, inp, False)] or [0])
    ho = max([s["order"] for s in stages if his[s["stage_key"]] is not None] or [0])
    out["historical_exceeds_current"] = ho > 0 and (ho - cur_top) >= pol["historical_exceeds_current_min_stage_gap"]
    ov = [o for o in inp["overrides"] if D(o["on"]) <= D(inp["as_of"])]
    hist_any = any(engaged(s, ex, inp, True) for s in stages)
    out["placement_basis"] = "current_evidence" if cur_top else ("override" if ov else ("stale_reentry" if hist_any else "none"))
    return out, cur

def milestone_state(kb, ex, inp, key):
    cps = {c["checkpoint_key"]: c for s in kb["stages"] for c in s["checkpoints"]}
    if key == "mastery":
        c, h = mastery_state(kb, ex, inp, False), mastery_state(kb, ex, inp, True)
        return ("current" if c else "historical_only" if h else "not_reached"), None
    ks = kb["milestones"][key]["checkpoints"]
    cur = all(derive_cp(cps[k], ex, inp, False)["status"] in ("met", "attested") for k in ks)
    hs = [derive_cp(cps[k], ex, inp, True) for k in ks]; his = all(x["status"] in ("met", "attested") for x in hs)
    first = max(x["on"] for x in hs) if his else None
    return ("current" if cur else "historical_only" if his else "not_reached"), first

# ---------------------------------------------------------------- lint one assess case
def lint_assess(kb, ex, case, label):
    inp, exp = case["input"], case["expect"]; lint_input(inp, ex, label)
    stages = {s["stage_key"]: s for s in kb["stages"]}
    cps = {c["checkpoint_key"]: (s, c) for s in kb["stages"] for c in s["checkpoints"]}; idx = set_index(inp)
    if "kb_version" in exp and exp["kb_version"] != kb["kb_version"]: err(f"{label}: kb_version differs from the KB")
    if "estimated_stage_key" in exp and exp["estimated_stage_key"] not in stages: err(f"{label}: unknown estimated_stage_key")
    if "confidence" in exp and exp["confidence"] not in ("high", "medium", "low"): err(f"{label}: bad confidence")
    for sk in exp.get("stage_skips", []):
        if sk["from"] not in stages or sk["to"] not in stages: err(f"{label}: skip stage unknown")
        elif stages[sk["from"]]["order"] >= stages[sk["to"]]["order"]: err(f"{label}: skip must go upward")
        if sk["reason"] not in SKIP_REASONS: err(f"{label}: skip reason {sk['reason']}")
        for e in sk.get("evidence_ids", []):
            if (e["session_id"], e["set_id"]) not in idx: err(f"{label}: skip evidence {e} not in input")
    for st in exp.get("stages", []):
        if st["stage_key"] not in stages: err(f"{label}: unknown stage {st['stage_key']}"); continue
        if "status" in st and st["status"] not in STATUS_ST: err(f"{label}: bad stage status")
        for c in st.get("checkpoints", []):
            k = c["checkpoint_key"]
            if k not in cps or cps[k][0]["stage_key"] != st["stage_key"]: err(f"{label}: checkpoint {k} not in stage {st['stage_key']}"); continue
            if c["status"] not in STATUS_CP: err(f"{label}: bad checkpoint status")
            for e in c.get("evidence", []):
                if (e["session_id"], e["set_id"]) not in idx: err(f"{label}:{k}: evidence {e} not in input")
            d = derive_cp(cps[k][1], ex, inp)
            if c["status"] != d["status"]: err(f"{label}:{k}: status expected {c['status']} but derived {d['status']}")
            if "best_value" in c and not close(c["best_value"], d["best"]): err(f"{label}:{k}: best_value expected {c['best_value']} derived {d['best']}")
            if "achieved_on" in c and c["achieved_on"] != d["on"]: err(f"{label}:{k}: achieved_on expected {c['achieved_on']} derived {d['on']}")
            if "evidence" in c and [(e["session_id"], e["set_id"]) for e in c["evidence"]] != d["ev"]: err(f"{label}:{k}: evidence expected {[(e['session_id'], e['set_id']) for e in c['evidence']]} derived {d['ev']}")
    if "mastered" in exp and exp["mastered"] != mastery_state(kb, ex, inp): err(f"{label}: mastered expected {exp['mastered']} derived {mastery_state(kb, ex, inp)}")

def lint_ext(kb, ex, case, base, label):
    inp, exp = case["input"], case["expect"]
    if base["input"] != inp: err(f"{label}: input differs from the contract case"); return
    sc, cur = scalars(kb, ex, inp)
    stages = {s["stage_key"]: s for s in kb["stages"]}
    cps = {c["checkpoint_key"]: (s, c) for s in kb["stages"] for c in s["checkpoints"]}
    for k, v in sc.items():
        if k in exp and exp[k] != v: err(f"{label}: {k} expected {exp[k]!r} derived {v!r}")
    if "placement_basis" in exp and exp["placement_basis"] not in BASIS: err(f"{label}: bad placement_basis")
    for k in ("highest_verified_stage_key", "highest_attested_stage_key", "highest_historical_stage_key", "highest_historical_engaged_stage_key"):
        if exp.get(k) is not None and exp[k] not in stages: err(f"{label}: {k} unknown")
    if "milestones" in exp:
        for mk, mv in exp["milestones"].items():
            stt, first = milestone_state(kb, ex, inp, mk)
            if mv["state"] != stt: err(f"{label}: milestone {mk} state expected {mv['state']} derived {stt}")
            if "first_achieved_on" in mv and mv["first_achieved_on"] != first: err(f"{label}: milestone {mk} first_achieved_on expected {mv['first_achieved_on']} derived {first}")
            if mk == "mastery" and "dates_current" in mv and mv["dates_current"] != mastery_dates(kb, ex, inp, False): err(f"{label}: mastery dates_current expected {mv['dates_current']} derived {mastery_dates(kb, ex, inp, False)}")
            if mk == "mastery" and "dates_required" in mv and mv["dates_required"] != kb["mastery"]["min_sessions"]: err(f"{label}: mastery dates_required mismatch")
            if "technique_confirmed" in mv:
                tc = {a["checkpoint_key"] for a in inp["attestations"] if D(a["confirmed_on"]) <= D(inp["as_of"])}
                derived = any(k in tc for k in kb["mastery"]["checkpoints"] if cps[k][1]["evidence"] == "self_report")
                if mv["technique_confirmed"] != derived: err(f"{label}: technique_confirmed expected {mv['technique_confirmed']} derived {derived}")
        if "mastery" in exp["milestones"] and "mastered" in base["expect"] and (exp["milestones"]["mastery"]["state"] == "current") != base["expect"]["mastered"]:
            err(f"{label}: mastery state disagrees with the contract case's `mastered`")
    for r in exp.get("readiness", []):
        want = "attested" if any(a["checkpoint_key"] == r["checkpoint_key"] for a in inp["attestations"]) else "unverified"
        if r["state"] != want: err(f"{label}: readiness {r['checkpoint_key']} expected {r['state']} derived {want}")
    if "ignored_evidence" in exp:
        got = {x["set_id"]: x["reason_code"] for x in exp["ignored_evidence"]}; want = universal_ignored(inp, ex)
        if got != want: err(f"{label}: ignored_evidence expected {got} but derived {want}")
    for st in exp.get("stages", []):
        if st["stage_key"] not in stages: err(f"{label}: stage unknown"); continue
        if "basis" in st and st["basis"] not in STAGE_BASIS: err(f"{label}: bad stage basis")
        if "dates_current" in st or "dates_required" in st:
            se = stage_eval(kb, stages[st["stage_key"]], ex, inp, False)
            if "dates_current" in st and st["dates_current"] != se["dates"]: err(f"{label}:{st['stage_key']}: dates_current expected {st['dates_current']} derived {se['dates']}")
            if "dates_required" in st and st["dates_required"] != se["required"]: err(f"{label}:{st['stage_key']}: dates_required expected {st['dates_required']} derived {se['required']}")
        for c in st.get("checkpoints", []):
            k = c["checkpoint_key"]
            if k not in cps: err(f"{label}: checkpoint unknown {k}"); continue
            d = derive_cp(cps[k][1], ex, inp); h = derive_cp(cps[k][1], ex, inp, True)
            if "evidence_gap" in c and c["evidence_gap"] != d["gap"]: err(f"{label}:{k}: evidence_gap expected {c['evidence_gap']} derived {d['gap']}")
            if "stale_only" in c and c["stale_only"] != (d["status"] == "unverified" and h["status"] != "unverified"): err(f"{label}:{k}: stale_only mismatch")
            if "historical_best_value" in c and not close(c["historical_best_value"], h["best"]): err(f"{label}:{k}: historical_best_value expected {c['historical_best_value']} derived {h['best']}")
            if "ignored_sets" in c:
                got = {x["set_id"]: x["reason_code"] for x in c["ignored_sets"]}; want = dict(d["ign"])
                if got != want: err(f"{label}:{k}: ignored_sets expected {got} but derived {want}")
            if "implied_by_higher_stage" in c and c["implied_by_higher_stage"] and not cps[k][1]["inference_eligible"]: err(f"{label}:{k}: implied flag on a checkpoint with inference_eligible=false")

# ---------------------------------------------------------------- recommendation / merge invariants
def lint_rec_item(r, ex, prio, codes, kinds, label, skill_keyed=True):
    if r["reason_code"] not in codes: err(f"{label}: unknown reason_code {r['reason_code']}")
    if r["kind"] not in kinds: err(f"{label}: bad kind {r['kind']}")
    if r["exercise_key"] not in ex: err(f"{label}: unknown exercise {r['exercise_key']}")
    if "priority" in r and r["priority"] != prio[r["reason_code"]]: err(f"{label}: priority {r['priority']} != rule priority {prio[r['reason_code']]}")
    if skill_keyed and "id" in r and r["id"] != rec_id(r["skill_key"], r["kind"], r["exercise_key"], r["reason_code"], r.get("replaces_exercise_key")): err(f"{label}: id does not follow the SHA-256 recipe")
    if r["kind"] == "continue":
        for f in ("day_label", "next_checkpoint_key"):
            if f not in r: err(f"{label}: continue needs {f}")
        if r["reason_code"] != "ALREADY_IN_SPLIT": err(f"{label}: continue must use ALREADY_IN_SPLIT")
    e = ex.get(r["exercise_key"], {})
    if e.get("laterality") == "unilateral_unsided" and r["kind"] in ("add", "replace", "modify", "continue") and r["reason_code"] not in ("PROTECTED_BY_OTHER_SKILL",):
        want = [e["sides"]["left"], e["sides"]["right"]]
        got = r.get("resolved_exercise_keys")
        if not got or any(k not in want for k in got): err(f"{label}: unilateral {r['exercise_key']} must resolve to its side rows (got {got})")
        if r["reason_code"] != "ADD_MISSING_SIDE" and got != want: err(f"{label}: unilateral {r['exercise_key']} must resolve to BOTH side rows")
    if r.get("replaces_exercise_key"):
        re_ = ex.get(r["replaces_exercise_key"], {})
        if re_.get("laterality") == "unilateral_unsided" and r.get("replaces_resolved_keys") != [re_["sides"]["left"], re_["sides"]["right"]]: err(f"{label}: replaced unilateral exercise must resolve to both side rows")

def lint_recommend(kb, ex, case, rules, label):
    c = case["input"]; a = c["assessment"]; ctx = c["context"]
    stg = {s["stage_key"] for s in kb["stages"]}; allcp = {k["checkpoint_key"] for s in kb["stages"] for k in s["checkpoints"]}
    if {s["stage_key"] for s in a["stages"]} != stg or {k["checkpoint_key"] for s in a["stages"] for k in s["checkpoints"]} != allcp: err(f"{label}: embedded assessment must list every stage and checkpoint")
    lint_input(c["input"], ex, label)
    union = []
    for d in ctx["split_days"]:
        for k in d["exercise_keys_in_order"]:
            if k != "_other" and k not in union: union.append(k)
            if k != "_other" and k not in ex: err(f"{label}: split exercise key {k} not in vocabulary (use _other for unmapped exercises)")
    if union != ctx["split_exercise_keys"]: err(f"{label}: split_exercise_keys must equal the ordered union of split_days")
    prio = {r["reason_code"]: r["priority"] for r in rules["rules"]}; codes = set(prio)
    kinds = {"add", "modify", "replace", "remove", "note", "continue"}; restricted = set(ctx["restricted_exercise_keys"]); recs = case["expect"]["recommendations"]
    prev = -1
    for r in recs:
        lint_rec_item(r, ex, prio, codes, kinds, label)
        if r["exercise_key"] in restricted and r["kind"] in ("add", "replace", "modify", "continue"): err(f"{label}: restricted exercise recommended")
        if r["kind"] in ("replace", "remove") and r.get("replaces_exercise_key", r["exercise_key"]) in set(ctx["protected_exercise_keys"]) and r["reason_code"] != "RESTRICTED_EXERCISE_IN_SPLIT": err(f"{label}: protected exercise replaced/removed")
        if r["priority"] < prev: err(f"{label}: recommendations must be ordered by rule priority ascending")
        prev = r["priority"]
        if r["kind"] != "note" and r["kind"] != "continue" and r["kind"] not in ACTIONABLE: err(f"{label}: unknown actionable kind")
    if sum(1 for r in recs if r["kind"] == "continue") > 1: err(f"{label}: at most one continue per skill")
    if any(r["kind"] == "continue" for r in recs) and any(r["kind"] == "add" and r["reason_code"] == "ADD_STAGE_MAIN_EXERCISE" for r in recs): err(f"{label}: a continue replaces any add of the stage main exercise")

def dismissal_valid(dm, keys, skills, pol):
    """A2 2.4: hidden only while < dismissal_days old, every contributing skill is in the stored stage_context with the same estimated stage,
    and the decision belongs to the current activation of each contributing skill."""
    if dm["decision"] != "dismissed": return False
    if (D(pol["as_of"]) - D(dm["decided_on"])).days >= pol["dismissal_days"]: return False
    for sk in keys:
        if dm["stage_context"].get(sk) != skills[sk]["estimated_stage_key"]: return False
        if skills[sk]["activation_id"] not in dm["activation_ids"]: return False
    return True

def lint_merge(case, ex, rules, label):
    inp = case["input"]; exp = case["expect"]; pol = inp["policy"]
    prio = {r["reason_code"]: r["priority"] for r in rules["rules"]}; codes = set(prio)
    skills = {s["skill_key"]: s for s in inp["skills"]}; dms = inp.get("dismissals", [])
    prot_other = lambda sk: set().union(*[set(s["protected_exercise_keys"]) for k, s in skills.items() if k != sk]) if len(skills) > 1 else set()
    for s in inp["skills"]:
        for f in ("activation_id", "estimated_stage_key"):
            if f not in s: err(f"{label}: skill {s['skill_key']} missing {f}")
        for r in s["recommendations"]:
            lint_rec_item(r, ex, prio, codes, {"add", "modify", "replace", "remove", "note", "continue"}, f"{label}:input:{s['skill_key']}")
            if r["skill_key"] != s["skill_key"]: err(f"{label}: recommendation skill_key mismatch")
    if len(exp["cards"]) > pol["max_actionable_cards"]: err(f"{label}: more cards than max_actionable_cards")
    seen = set()
    for grp, items in (("cards", exp["cards"]), ("informational", exp["informational"]), ("deferred", exp["deferred"])):
        for r in items:
            lab = f"{label}:{grp}"
            lint_rec_item(r, ex, prio, codes, {"add", "modify", "replace", "remove", "note", "continue"}, lab, skill_keyed=False)
            if r["id"] != merged_id(r["kind"], r["exercise_key"], r["reason_code"], r.get("replaces_exercise_key")): err(f"{lab}: merged id must follow the recipe WITHOUT skill_key")
            if r["id"] in seen: err(f"{lab}: duplicate merged id")
            seen.add(r["id"])
            if r["skill_keys"] != sorted(r["skill_keys"]) or not set(r["skill_keys"]) <= set(skills): err(f"{lab}: skill_keys must be sorted and from the input")
            if grp in ("cards", "deferred"):
                want = dismissal_key(r["kind"], r["exercise_key"], r.get("replaces_exercise_key"))
                if r.get("dismissal_key") != want: err(f"{lab}: dismissal_key must be SHA-256(kind|exercise_key|replaces) (got {r.get('dismissal_key')}, want {want})")
            key = r["dismissal_key"] if grp in ("cards", "deferred") else r["id"]
            if grp != "informational" or r["kind"] == "note":
                for dm in dms:
                    if dm["dismissal_key"] == key and dismissal_valid(dm, r["skill_keys"], skills, pol): err(f"{lab}: {r['exercise_key']} is shown but a valid dismissal exists")
            if grp in ("cards", "deferred") and r["kind"] not in ACTIONABLE: err(f"{lab}: only actionable kinds in {grp}")
            if grp == "informational" and r["kind"] not in ("note", "continue"): err(f"{lab}: informational holds notes/continue only")
            if grp == "deferred" and r.get("deferred_reason") not in ("CAP_EXCEEDED", "CONFLICTING_REPLACEMENT"): err(f"{lab}: deferred needs a reason")
            if grp == "cards" and r["kind"] in ("replace", "remove") and r["reason_code"] != "RESTRICTED_EXERCISE_IN_SPLIT":
                target = r.get("replaces_exercise_key", r["exercise_key"])
                for sk in r["skill_keys"]:
                    if target in prot_other(sk): err(f"{lab}: {r['kind']} of protected exercise {target}")
    for dm in dms:
        for f in ("dismissal_key", "decision", "decided_on", "activation_ids", "skill_keys", "reason_codes", "stage_context"):
            if f not in dm: err(f"{label}: dismissal missing {f}")
    if pol["dismissal_days"] < 1: err(f"{label}: dismissal_days")
    if len({(c_["kind"], c_["exercise_key"], c_.get("replaces_exercise_key")) for c_ in exp["cards"]}) != len(exp["cards"]): err(f"{label}: duplicate card group")
    prs = [c_["priority"] for c_ in exp["cards"]]
    if prs != sorted(prs): err(f"{label}: cards must be ordered by priority ascending")
    if any(i in {c_["id"] for c_ in exp["cards"]} for i in exp["suppressed_ids"]): err(f"{label}: a suppressed id is also a card")

# ---------------------------------------------------------------- main
def main():
    cov = load(TOOLS / "coverage_requirements.json")
    rules = load(RUNTIME / "rules/recommendation_rules.json")
    vs = Draft202012Validator(load(SCHEMA / "test_vector.schema.json"), registry=REG)
    base = {}; seen_names = {}; contract_counts = {}
    for p in sorted(VECTORS.glob("*.json"), key=lambda q: (load(q)["function"] != "assessSkill", q.name)):
        doc = load(p); lab = p.name
        for e in vs.iter_errors(doc): err(f"{lab}: schema: {'/'.join(map(str, e.absolute_path))}: {e.message[:160]}")
        names = [c["name"] for c in doc["cases"]]
        if len(set(names)) != len(names): err(f"{lab}: duplicate case names")
        for n in names:
            if n in seen_names and seen_names[n] != p.name and not (p.name.endswith("extension_v1.json") or seen_names[n].endswith(".json") and p.name.replace(".extension_v1", "") == seen_names[n]): err(f"{lab}: case name {n} reused in {seen_names[n]}")
            seen_names.setdefault(n, p.name)
        fn = doc["function"]
        if fn == "mergeRecommendations":
            exv = {e["exercise_key"]: e for e in load(RUNTIME / "exercises.json")["exercises"]}
            for c in doc["cases"]: lint_merge(c, exv, rules, f"{lab}:{c['name']}")
            print(f"[vec] {lab}: {len(doc['cases'])} cases"); continue
        kb_path = ROOT / doc["kb_file"]
        if bool(doc.get("synthetic")) != (SYNTH in kb_path.parents): err(f"{lab}: synthetic flag must match the kb_file location")
        kb = load(kb_path); ex = {e["exercise_key"]: e for e in load(kb_path.parent.parent / "exercises.json")["exercises"]}
        if kb["skill_key"] != doc["skill_key"]: err(f"{lab}: skill_key != kb skill")
        if fn == "assessSkill":
            base[doc["skill_key"]] = {c["name"]: c for c in doc["cases"]}; contract_counts[doc["skill_key"]] = len(doc["cases"])
            for c in doc["cases"]: lint_assess(kb, ex, c, f"{lab}:{c['name']}")
        elif fn == "assessSkill+extension_v1":
            for c in doc["cases"]:
                b = base.get(doc["skill_key"], {}).get(c["name"])
                if not b: err(f"{lab}:{c['name']}: no matching contract case (contract file must sort first)"); continue
                lint_ext(kb, ex, c, b, f"{lab}:{c['name']}")
            if not doc.get("synthetic"):
                missing = set(base[doc["skill_key"]]) - {c["name"] for c in doc["cases"]}
                if missing: err(f"{lab}: extension vectors must cover every contract case; missing {sorted(missing)[:3]}")
        else:
            for c in doc["cases"]: lint_recommend(kb, ex, c, rules, f"{lab}:{c['name']}")
        print(f"[vec] {lab}: {len(doc['cases'])} cases")
    # generic coverage (data driven)
    runtime_skills = {p.stem for p in (RUNTIME / "skills").glob("*.json")}
    for sk in runtime_skills:
        if contract_counts.get(sk, 0) < cov["min_contract_cases_per_skill"]: err(f"{sk}: fewer than {cov['min_contract_cases_per_skill']} contract assessment cases")
    for sk, subs in cov["scenarios_by_skill"].items():
        for sub in subs:
            if not any(sub in n for n in base.get(sk, {})): err(f"{sk}: no case covering scenario '{sub}'")
    for f in cov["required_vector_files"]:
        if not (VECTORS / f).exists(): err(f"missing required vector file {f}")
    allnames = list(seen_names)
    for sub in cov["required_merge_scenarios"]:
        if not any(n.startswith("merge_") and sub in n for n in allnames): err(f"merge: no case covering '{sub}'")
    for prefix, subs in cov["required_recommend_scenarios"].items():
        for sub in subs:
            if not any(n.startswith(prefix) and sub in n for n in allnames): err(f"recommend {prefix}: no case covering '{sub}'")
    if errors:
        print(f"\nFAIL: {len(errors)} problem(s)")
        for e in errors[:80]: print(" -", e)
        sys.exit(1)
    print("PASS: vectors well-formed; derived checkpoint/mastery/scalar expectations match the inputs; recommendation and merge invariants hold.")
    print("NOTE: estimated stage, confidence, stage statuses, skips, recommendation selection and merge ordering are hand-derived and NOT verified here.")
if __name__ == "__main__": main()
