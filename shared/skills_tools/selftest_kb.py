#!/usr/bin/env python3
"""Negative self-test for validate_kb.py (A2 regression tests for INVALID definitions).

Each case copies the runtime KB and the synthetic KB to a temp dir, applies ONE invalid mutation and asserts that validate_kb.validate()
reports the expected problem. A case FAILS if the invalid definition is accepted. Also asserts the unmutated copy is clean.
Usage (repo root): python3 shared/skills_tools/selftest_kb.py     exit code 0 = every invalid case was rejected.
"""
import sys, json, shutil, tempfile, pathlib, copy
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import validate_kb as V
from skills_common import RUNTIME, SYNTH

def jl(p): return json.loads(pathlib.Path(p).read_text(encoding="utf-8"))
def jw(p, d): pathlib.Path(p).write_text(json.dumps(d, indent=2), encoding="utf-8")
def cp_of(sk, key):
    for st in sk["stages"]:
        for c in st["checkpoints"]:
            if c["checkpoint_key"] == key: return st, c
    raise KeyError(key)

def case_underscore_key(rt, sy):
    e = jl(rt / "exercises.json"); e["exercises"][0]["exercise_key"] = "_other"; jw(rt / "exercises.json", e)
def case_load_on_duration(rt, sy):
    p = rt / "skills/l_sit.json"; d = jl(p); _, c = cp_of(d, "ls_tuck_hold_20s"); c.update(metric="best_added_kg", unit="kg"); jw(p, d)
def case_relative_on_duration(rt, sy):
    p = rt / "skills/l_sit.json"; d = jl(p); _, c = cp_of(d, "ls_tuck_hold_20s"); c.update(metric="relative_added_load", unit="ratio"); jw(p, d)
def case_assistance_on_duration(rt, sy):
    p = rt / "skills/l_sit.json"; d = jl(p); _, c = cp_of(d, "ls_tuck_hold_20s"); c.update(metric="best_assistance_kg", unit="kg", op="<="); jw(p, d)
def case_e1rm_on_duration(rt, sy):
    p = rt / "skills/l_sit.json"; d = jl(p); _, c = cp_of(d, "ls_tuck_hold_20s"); c.update(metric="e1rm", unit="kg"); jw(p, d)
def case_e1rm_on_weighted_bodyweight(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); _, c = cp_of(d, "sm_e1rm_ge100"); c["exercise_key"] = "synth_weighted_pull_up"; jw(p, d)
def case_e1rm_on_bodyweight(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); _, c = cp_of(d, "sm_e1rm_ge100"); c["exercise_key"] = "synth_pull_up"; jw(p, d)
def case_min_hold_on_load_metric(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); _, c = cp_of(d, "sm_added_ge10_at5"); c["min_hold_s"] = 20; jw(p, d)
def case_min_reps_on_duration(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); _, c = cp_of(d, "sm_hang_session_x2"); c["min_reps"] = 3; jw(p, d)
def case_stage_min_sessions_attested_only(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); st, c = cp_of(d, "sm_rep_ge5")
    st["checkpoints"].append({"checkpoint_key": "sm_att", "label": "SYNTHETIC attestation", "scope": "advance", "role": "technique", "evidence": "self_report", "weight": 1, "placement": False, "inference_eligible": False, "attestation": {"prompt": "x", "valid_days": None}, "provenance": copy.deepcopy(c["provenance"])})
    st["advance_when"]["all"] = ["sm_att"]; c["scope"] = "optional"; jw(p, d)
def case_stage_min_sessions_on_aggregate_metric(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); _, c = cp_of(d, "sm_rep_ge5"); c.update(metric="sessions_count", unit="sessions", value=5, within_days=28); jw(p, d)
def case_stage_min_sessions_any_of_group_without_logged(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); st, c = cp_of(d, "sm_alt_b_hang_ge30")
    st["checkpoints"].append({"checkpoint_key": "sm_att2", "label": "SYNTHETIC attestation", "scope": "advance", "role": "technique", "evidence": "self_report", "weight": 1, "placement": False, "inference_eligible": False, "attestation": {"prompt": "x", "valid_days": None}, "provenance": copy.deepcopy(c["provenance"])})
    st["advance_when"]["any_of"][1] = ["sm_att2"]; c["scope"] = "optional"; jw(p, d)
def case_synthetic_in_assets(rt, sy):
    (rt / "synthetic_kb").mkdir()
def case_synth_key_in_runtime(rt, sy):
    e = jl(rt / "exercises.json"); e["exercises"][0]["exercise_key"] = "synth_leak"; jw(rt / "exercises.json", e)
def case_direct_without_checkpoint(rt, sy):
    p = rt / "skills/l_sit.json"; d = jl(p); st = d["stages"][0]
    for x in st["exercises"]:
        if x["exercise_key"] == "hollow_body_hold": x["evidence_relation"] = "direct"
    jw(p, d)
def case_mastery_not_session_scope(rt, sy):
    p = rt / "skills/pistol_squat.json"; d = jl(p); _, c = cp_of(d, "ps_pistol_5_x3"); c["sets_scope"] = "window"; jw(p, d)
def case_approved_threshold(rt, sy):
    p = rt / "skills/l_sit.json"; d = jl(p); _, c = cp_of(d, "ls_tuck_hold_20s"); c["provenance"]["status"] = "approved"; jw(p, d)
def case_unknown_equipment(rt, sy):
    e = jl(rt / "exercises.json"); e["exercises"][0]["equipment"] = "parallette_bar"; jw(rt / "exercises.json", e)
def case_new_muscle(rt, sy):
    e = jl(rt / "exercises.json"); e["exercises"][0]["muscles"]["primary"].append("hip_flexors"); jw(rt / "exercises.json", e)
def case_unsided_without_side_requirement(rt, sy):
    p = rt / "skills/pistol_squat.json"; d = jl(p); _, c = cp_of(d, "ps_pistol_1"); c.pop("side_requirement"); jw(p, d)
def case_wrong_operator_direction(rt, sy):
    p = sy / "skills/synth_metrics.json"; d = jl(p); _, c = cp_of(d, "sm_assistance_le20_at5"); c["op"] = ">="; jw(p, d)
def case_equals_operator(rt, sy):
    p = rt / "skills/l_sit.json"; d = jl(p); _, c = cp_of(d, "ls_tuck_hold_20s"); c["op"] = "=="; jw(p, d)

CASES = [
 (case_underscore_key, "starts with '_'"), (case_load_on_duration, "not allowed on a duration exercise"), (case_relative_on_duration, "not allowed on a duration exercise"),
 (case_assistance_on_duration, "not allowed on a duration exercise"), (case_e1rm_on_duration, "not allowed on a duration exercise"),
 (case_e1rm_on_weighted_bodyweight, "incompatible with exercise_type weighted_bodyweight"), (case_e1rm_on_bodyweight, "incompatible with exercise_type bodyweight"),
 (case_min_hold_on_load_metric, "qualifier min_hold_s not allowed"), (case_min_reps_on_duration, "min_reps on a duration exercise"),
 (case_stage_min_sessions_attested_only, "needs a logged per-set checkpoint"), (case_stage_min_sessions_on_aggregate_metric, "cannot count dates from aggregate metric"),
 (case_stage_min_sessions_any_of_group_without_logged, "needs a logged per-set checkpoint"), (case_synthetic_in_assets, "never be placed under application/assets"),
 (case_synth_key_in_runtime, "synthetic keys (synth_) belong only"), (case_direct_without_checkpoint, "evidence_relation direct but no checkpoint"),
 (case_mastery_not_session_scope, "sets_scope session (O3)"), (case_approved_threshold, "must stay 'proposed'"), (case_unknown_equipment, "not in equipment.json"),
 (case_new_muscle, "not in muscles.json"), (case_unsided_without_side_requirement, "without side_requirement"), (case_wrong_operator_direction, "not valid for best_assistance_kg"),
 (case_equals_operator, "schema")]

def main():
    fails = []
    base = V.validate()
    if base: fails.append(f"unmutated KB is not clean: {base[:2]}")
    for fn, want in CASES:
        tmp = pathlib.Path(tempfile.mkdtemp()); rt = tmp / "assets_skills"; sy = tmp / "synthetic_kb"
        shutil.copytree(RUNTIME, rt); shutil.copytree(SYNTH, sy)
        try:
            fn(rt, sy); probs = V.validate(rt, sy)
            if not any(want in p for p in probs): fails.append(f"{fn.__name__}: invalid definition was NOT rejected as expected ('{want}'); got {probs[:2]}")
            else: print(f"[selftest] rejected: {fn.__name__}")
        finally: shutil.rmtree(tmp, ignore_errors=True)
    if fails:
        print(f"\nFAIL: {len(fails)}")
        for f in fails: print(" -", f)
        sys.exit(1)
    print(f"PASS: {len(CASES)} invalid definitions rejected; unmutated KB clean")
if __name__ == "__main__": main()
