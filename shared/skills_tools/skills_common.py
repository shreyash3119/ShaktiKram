"""Shared helpers for the SKX skills validators (Python 3, jsonschema >= 4).

Repo-relative layout (this file lives in shared/skills_tools/):
  application/assets/skills/            runtime KB (skills/*.json, exercises.json, rules/*.json)
  shared/test_vectors/skills/           vectors (+ synthetic_kb/ for synthetic metric fixtures)
  shared/skills_tools/                  these tools, schema/, vocabulary/
  docs/skills/                          RULES.md, provenance, questions

The CHECKPOINT DERIVATION in this module is a FIXTURE LINTER used to cross-check hand-derived vector
expectations (status, best_value, achieved_on, evidence, mastery dates). It is NOT the assessment engine:
it does not do stage placement, confidence, skips, extensions or recommendations. Claude B's Dart engine is the
implementation; these helpers must never be ported as one.
"""
import json, pathlib, datetime as dt, hashlib
from jsonschema import Draft202012Validator
from referencing import Registry, Resource
from referencing.jsonschema import DRAFT202012

TOOLS = pathlib.Path(__file__).resolve().parent
ROOT = TOOLS.parent.parent
RUNTIME = ROOT / "application/assets/skills"
VECTORS = ROOT / "shared/test_vectors/skills"
SYNTH = VECTORS / "synthetic_kb"
SCHEMA = TOOLS / "schema"
D = dt.date.fromisoformat

def load(p): return json.loads(pathlib.Path(p).read_text(encoding="utf-8"))

def registry():
    reg = Registry()
    for p in sorted(SCHEMA.glob("*.schema.json")):
        s = load(p); reg = reg.with_resource(s["$id"], Resource.from_contents(s, default_specification=DRAFT202012))
    return reg
REG = registry()

def schema_errors(doc, schema_file):
    v = Draft202012Validator(load(SCHEMA / schema_file), registry=REG)
    return [f"schema: {'/'.join(map(str, e.absolute_path))}: {e.message[:200]}" for e in sorted(v.iter_errors(doc), key=lambda e: list(e.absolute_path))]

def vocab():
    muscles = {m["key"] for m in load(TOOLS / "vocabulary/muscles.json")["muscles"]}
    base = {e["key"] for e in load(TOOLS / "vocabulary/equipment.json")["equipment"]}
    add = {e["key"] for e in load(TOOLS / "vocabulary/equipment_additions.json")["equipment"]}
    return muscles, base, add

METRICS = load(RUNTIME / "rules/metric_contract.json")["metrics"]

def rec_id(skill_key, kind, exercise_key, reason_code, replaces=None):
    """Proposed deterministic id: first 16 hex of SHA-256 over 'skill_key|kind|exercise_key|reason_code|replaces'."""
    return hashlib.sha256("|".join([skill_key or "", kind, exercise_key, reason_code, replaces or ""]).encode()).hexdigest()[:16]

def merged_id(kind, exercise_key, reason_code, replaces=None):
    """A1 2.5: merged id WITHOUT skill_key: 'kind|exercise_key|reason_code|replaces'."""
    return hashlib.sha256("|".join([kind, exercise_key, reason_code, replaces or ""]).encode()).hexdigest()[:16]

# ------------------------------------------------------------------ fixture-lint derivation
def _int_ok(v, lo=1, hi=None):
    return isinstance(v, int) and not isinstance(v, bool) and v >= lo and (hi is None or v <= hi)

def _num_ok(v): return isinstance(v, (int, float)) and not isinstance(v, bool) and v == v and abs(v) != float("inf")

def bodyweight_for(inp, d):
    """Latest VALID bodyweight on/before date d. Undated bodyweight_kg is an implicit entry dated as_of ONLY when
    bodyweight_series is empty (A2 1.2); a non-empty series always wins and the undated value is then ignored."""
    entries = []
    series = inp.get("bodyweight_series") or []
    for i, e in enumerate(series):
        if _num_ok(e.get("kg")) and e["kg"] > 0: entries.append((D(e["local_date"]), i, e["kg"]))
    if not series and _num_ok(inp.get("bodyweight_kg")) and inp["bodyweight_kg"] > 0: entries.append((D(inp["as_of"]), 10 ** 9, inp["bodyweight_kg"]))
    ok = [x for x in entries if x[0] <= d]
    return max(ok, key=lambda x: (x[0], x[1]))[2] if ok else None

def reset_date(inp):
    r = [D(o["on"]) for o in inp["overrides"] if o["kind"] == "reset" and D(o["on"]) <= D(inp["as_of"])]
    return max(r) if r else None

def candidates(cp, key, etype, inp, within, reset_on):
    """Qualifying in-scope sets for one exercise key and checkpoint: list of dict + metric-specific ignored list."""
    m = cp["metric"]; M = METRICS[m]; as_of = D(inp["as_of"]); out = []; ign = []
    for h in inp["history"]:
        if h["exercise_key"] != key or h["type"] != etype: continue
        for se in h["sessions"]:
            d = D(se["local_date"])
            if d > as_of: continue
            if within is not None and d < as_of - dt.timedelta(days=within): continue
            if reset_on and d <= reset_on: continue
            for s in se["sets"]:
                if s.get("set_type") != "working" or s.get("completed") is not True: continue
                reps, dur, w = s.get("reps"), s.get("duration_s"), s.get("weight_kg")
                if etype == "duration":
                    if not _int_ok(dur, 1, 86400): continue
                elif not _int_ok(reps): continue
                if m in ("best_added_kg", "relative_added_load") and not (_num_ok(w) and w > 0):
                    ign.append((s["set_id"], "NO_ADDED_LOAD")); continue
                if m == "best_assistance_kg":
                    if w is None: ign.append((s["set_id"], "NO_ASSISTANCE_RECORDED")); continue
                    if not (_num_ok(w) and w >= 0): continue
                if m == "e1rm":
                    if not (_num_ok(w) and w > 0): continue
                    if reps > 12: ign.append((s["set_id"], "NO_ESTIMATE")); continue
                if cp.get("min_reps") and (reps is None or reps < cp["min_reps"]): ign.append((s["set_id"], "QUALIFIER_NOT_MET")); continue
                if cp.get("min_hold_s") and (dur is None or dur < cp["min_hold_s"]): ign.append((s["set_id"], "QUALIFIER_NOT_MET")); continue
                if m == "best_reps" or m == "total_reps_in_session": v = reps
                elif m == "best_hold_s": v = dur
                elif m in ("best_added_kg", "best_assistance_kg"): v = w
                elif m == "relative_added_load":
                    bw = bodyweight_for(inp, d)
                    if bw is None: ign.append((s["set_id"], "NO_BODYWEIGHT")); continue
                    v = w / bw
                elif m == "e1rm": v = round(float(w) if reps == 1 else w * (1 + reps / 30.0), 2)
                else: v = dur if etype == "duration" else reps   # sessions_count / weekly_frequency
                out.append({"v": v, "d": d, "id": s["set_id"], "sid": se["session_id"], "reps": reps})
    return out, ign

def _ok(op, a, b): return {">=": a >= b, ">": a > b, "<=": a <= b, "<": a < b}[op]
def _lower(cp): return METRICS[cp["metric"]]["direction"] == "lower_is_better"
def _ev(t): return [(t["sid"], t["id"])]

def eval_one(cp, cands):
    """Evaluate one exercise key's candidates -> dict(status,best,on,ev). Returns status unverified when no candidates."""
    if not cands: return {"status": "unverified", "best": None, "on": None, "ev": []}
    n, tgt, op, m = cp["sets_required"], cp["value"], cp["op"], cp["metric"]; kind = METRICS[m]["kind"]; low = _lower(cp)
    srt = (lambda t: (t["v"], t["d"], t["id"])) if low else (lambda t: (-t["v"], t["d"], t["id"]))
    if kind == "per_session":
        tot = {}
        for t in cands: tot.setdefault(t["sid"], {"v": 0, "d": t["d"], "s": []}); tot[t["sid"]]["v"] += t["v"]; tot[t["sid"]]["s"].append(t)
        order = sorted(tot.items(), key=lambda kv: (-kv[1]["v"], kv[1]["d"], kv[0]))
        sid, b = order[0]; ok = _ok(op, b["v"], tgt)
        sat = sorted([v["d"] for v in tot.values() if _ok(op, v["v"], tgt)])
        return {"status": "met" if ok else "not_met", "best": b["v"], "on": sat[0].isoformat() if ok else None,
                "ev": [(t["sid"], t["id"]) for t in sorted(b["s"], key=lambda t: (-t["v"], t["id"]))]}
    if kind == "per_window":
        dates = {}
        for t in cands:
            cur = dates.get(t["d"])
            if cur is None or (-t["v"], t["id"]) < (-cur["v"], cur["id"]): dates[t["d"]] = t
        ds = sorted(dates)
        val = len(ds) if m == "sessions_count" else len(ds) / (cp["within_days"] / 7.0)
        ok = _ok(op, val, tgt)
        if m == "sessions_count": need = int(tgt) + (1 if op == ">" else 0); on = ds[need - 1].isoformat() if ok and need >= 1 and len(ds) >= need else None
        else: on = ds[-1].isoformat() if ok else None
        return {"status": "met" if ok else "not_met", "best": val, "on": on, "ev": [_ev(dates[d])[0] for d in ds]}
    # per_set
    best = sorted(cands, key=srt)[0]["v"]
    if cp.get("sets_scope") == "session":
        bys = {}
        for t in cands: bys.setdefault(t["sid"], []).append(t)
        scored = []
        for sid, ts in bys.items():
            top = sorted(ts, key=srt)[:n]; nth = top[-1]["v"]
            scored.append(((-len(top), nth if low else -nth, top[0]["d"], sid), top, len(top) >= n and _ok(op, nth, tgt)))
        scored.sort(key=lambda x: x[0]); _, top, ok = scored[0]
        sat = sorted(x[1][0]["d"] for x in scored if x[2])
        ev = [_ev(t)[0] for t in top]; on = sat[0].isoformat() if sat else None
        met = any(x[2] for x in scored)
        if met and not ok:  # a satisfying session exists: evidence must come from one (first by order among satisfying)
            top = [x for x in scored if x[2]][0][1]; ev = [_ev(t)[0] for t in top]
        return {"status": "met" if met else "not_met", "best": best, "on": on if met else None, "ev": ev}
    top = sorted(cands, key=srt)[:n]; ok = len(top) >= n and _ok(op, top[-1]["v"], tgt)
    chron = sorted([t for t in cands if _ok(op, t["v"], tgt)], key=lambda t: (t["d"], t["id"]))
    return {"status": "met" if ok else "not_met", "best": best, "on": chron[n - 1]["d"].isoformat() if ok else None, "ev": [_ev(t)[0] for t in top]}

def _worse(cp, a, b): return max(a, b) if _lower(cp) else min(a, b)

def derive_cp(cp, ex, inp, historical=False):
    """Checkpoint-level fixture derivation. Returns {status,best,on,ev,gap,ign} (ign = metric-specific ignored sets)."""
    reset_on = None if historical else reset_date(inp)
    att = {a["checkpoint_key"]: a for a in inp["attestations"] if D(a["confirmed_on"]) <= D(inp["as_of"])}
    if cp["evidence"] == "self_report":
        a = att.get(cp["checkpoint_key"])
        return {"status": "attested", "best": None, "on": a["confirmed_on"], "ev": [], "gap": None, "ign": []} if a else {"status": "unverified", "best": None, "on": None, "ev": [], "gap": None, "ign": []}
    within = None if historical else cp["within_days"]
    def one(k):
        et = ex[k]["exercise_type"] if k in ex else None
        c, ign = candidates(cp, k, et, inp, within, reset_on); r = eval_one(cp, c); r["ign"] = ign; return r
    if "side_requirement" not in cp:
        r = one(cp["exercise_key"]); r["gap"] = None; return r
    sides = [one(s["exercise_key"]) for s in cp["side_requirement"]["sides"]]
    have = [s for s in sides if s["status"] != "unverified"]; ign = sum((s["ign"] for s in sides), [])
    w = lambda xs: xs[0] if len(xs) == 1 else (_worse(cp, xs[0], xs[1]))
    if all(s["status"] == "met" for s in sides):
        return {"status": "met", "best": w([s["best"] for s in sides]), "on": max(s["on"] for s in sides), "ev": sum((s["ev"] for s in sides), []), "gap": None, "ign": ign}
    if any(s["status"] == "not_met" for s in sides):
        return {"status": "not_met", "best": w([s["best"] for s in have]), "on": None, "ev": sum((s["ev"] for s in have), []), "gap": None, "ign": ign}
    if not have:
        u = one(cp["exercise_key"])
        if u["status"] == "unverified": return {"status": "unverified", "best": None, "on": None, "ev": [], "gap": None, "ign": ign}
        if u["status"] == "not_met": return {"status": "not_met", "best": u["best"], "on": None, "ev": u["ev"], "gap": None, "ign": ign}
        return {"status": "unverified", "best": u["best"], "on": None, "ev": u["ev"], "gap": "side_unknown", "ign": ign}
    return {"status": "unverified", "best": w([s["best"] for s in have]), "on": None, "ev": sum((s["ev"] for s in have), []), "gap": "side_missing", "ign": ign}

def session_dates(cp, ex, inp, key, historical=False):
    """Local dates on which one session alone satisfies a session-scoped checkpoint for one exercise key (mastery repeatability)."""
    reset_on = None if historical else reset_date(inp); et = ex[key]["exercise_type"]
    c, _ = candidates(cp, key, et, inp, None if historical else cp["within_days"], reset_on)
    bys = {}
    for t in c: bys.setdefault((t["sid"], t["d"]), []).append(t)
    low = _lower(cp); srt = (lambda t: (t["v"], t["d"], t["id"])) if low else (lambda t: (-t["v"], t["d"], t["id"]))
    out = {}
    for (sid, d), ts in bys.items():
        top = sorted(ts, key=srt)[:cp["sets_required"]]
        if len(top) >= cp["sets_required"] and _ok(cp["op"], top[-1]["v"], cp["value"]): out.setdefault(d, set()).add(sid)
    return out  # {date: {session_ids}}

def mastery_dates(kb, ex, inp, historical=False):
    """MASTERY repeatability: per side (or once), distinct local dates on which ONE session holds the complete prescription of every
    logged mastery checkpoint; the weaker side's count governs. Separate from stage repeatability (stage_dates)."""
    m = kb["mastery"]; cps = {c["checkpoint_key"]: c for s in kb["stages"] for c in s["checkpoints"]}
    logged = [cps[k] for k in m["checkpoints"] if cps[k]["evidence"] != "self_report"]
    sides = ["left", "right"] if any("side_requirement" in c for c in logged) else [None]
    counts = []
    for sd in sides:
        per_cp = []
        for c in logged:
            key = c["exercise_key"] if sd is None else next(x["exercise_key"] for x in c["side_requirement"]["sides"] if x["side"] == sd)
            per_cp.append(session_dates(c, ex, inp, key, historical))
        dates = set.intersection(*[set(p) for p in per_cp]) if per_cp else set()
        counts.append(len({d for d in dates if set.intersection(*[p[d] for p in per_cp])}))
    return min(counts) if counts else 0

def mastery_state(kb, ex, inp, historical=False):
    m = kb["mastery"]; cps = {c["checkpoint_key"]: c for s in kb["stages"] for c in s["checkpoints"]}
    for k in m["checkpoints"]:
        if derive_cp(cps[k], ex, inp, historical)["status"] not in ("met", "attested"): return False
    return mastery_dates(kb, ex, inp, historical) >= m["min_sessions"]

def stage_dates(kb, st, keys, ex, inp, historical=False):
    """STAGE repeatability (A2 2.3): distinct local dates (inside each checkpoint's window; all-time when historical) on which at least ONE
    qualifying set meets the target VALUE of at least one logged checkpoint of the evaluated group. sets_required / sets_scope do not apply.
    Unilateral checkpoints count per side (weaker side governs); unsided sets never count; attested checkpoints contribute nothing."""
    cps = {c["checkpoint_key"]: c for c in st["checkpoints"]}; reset_on = None if historical else reset_date(inp)
    logged = [cps[k] for k in keys if cps[k]["evidence"] != "self_report"]
    sides = ["left", "right"] if any("side_requirement" in c for c in logged) else [None]
    per = {sd: set() for sd in sides}
    for c in logged:
        within = None if historical else c["within_days"]
        if "side_requirement" in c:
            for x in c["side_requirement"]["sides"]:
                cs, _ = candidates(c, x["exercise_key"], ex[x["exercise_key"]]["exercise_type"], inp, within, reset_on)
                per[x["side"]] |= {t["d"] for t in cs if _ok(c["op"], t["v"], c["value"])}
        else:
            cs, _ = candidates(c, c["exercise_key"], ex[c["exercise_key"]]["exercise_type"], inp, within, reset_on)
            ds = {t["d"] for t in cs if _ok(c["op"], t["v"], c["value"])}
            for sd in sides: per[sd] |= ds
    return min(len(v) for v in per.values()) if per else 0

def stage_eval(kb, st, ex, inp, historical=False):
    """complete(S) per A2 2.3: all checkpoint conditions AND (if advance_when.min_sessions) dates >= min_sessions for the group tested.
    dates_current = the completing group's date count, else the first checkpoint-satisfied group's, else the best group's; None when min_sessions is unset.
    Returns {complete, kind (verified|attested|None), dates, required}."""
    aw = st["advance_when"]; cps = {c["checkpoint_key"]: c for c in st["checkpoints"]}
    r = {k: derive_cp(cps[k], ex, inp, historical)["status"] for k in cps}
    ok = lambda k: r[k] in ("met", "attested")
    groups = [list(aw["all"]) + g for g in aw["any_of"]] if aw.get("any_of") else [list(aw["all"])]
    req = aw.get("min_sessions")
    info = [(g, all(ok(k) for k in g), stage_dates(kb, st, g, ex, inp, historical) if req else None) for g in groups]
    done = [x for x in info if x[1] and (req is None or x[2] >= req)]
    kind = None
    if done: kind = "attested" if any(r[k] == "attested" for k in done[0][0]) else "verified"
    shown = done[0] if done else next((x for x in info if x[1]), None)
    dates = (shown[2] if shown else max(x[2] for x in info)) if req else None
    return {"complete": bool(done), "kind": kind, "dates": dates, "required": req}

def dismissal_key(kind, exercise_key, replaces=None):
    """A2 2.4: first 16 hex of SHA-256 over 'kind|exercise_key|replaces_exercise_key' (no skill_key, no reason_code)."""
    return hashlib.sha256("|".join([kind, exercise_key, replaces or ""]).encode()).hexdigest()[:16]
