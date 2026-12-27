"""Targeted Batch 7 backend tests (zero Docker / zero live Supabase required)."""
from __future__ import annotations

import json
from contextlib import contextmanager
from datetime import date
from io import BytesIO
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from openpyxl import load_workbook
from pypdf import PdfReader

from app.api.routes import reports as reports_route
from app.core.auth import Owner, require_owner
from app.main import app
from app.reports import intelligence as intel_mod
from app.reports.excel import build_workbook
from app.reports.pdf import build_pdf
from app.reports.periods import resolve_period

ARTIFACTS_DIR = Path(
    r"C:\Users\ASUS\.gemini\antigravity\brain\0d351574-e882-4cb0-83bd-3d098ad2671f\scratch\batch7_artifacts"
)


class _EmptyResult:
    def keys(self):
        return ["Date", "Value"]

    def fetchall(self):
        return []


class _FakeConn:
    def execute(self, *_args, **_kwargs):
        return _EmptyResult()


class _FakeEngine:
    @contextmanager
    def connect(self):
        yield _FakeConn()


def _sample_summary():
    return {
        "period": {"kind": "monthly", "label": "November 2026", "start": "2026-11-01", "end": "2026-11-30", "days": 30},
        "training": {
            "sessions": 2,
            "working_sets": 12,
            "volume_kg": 4200,
            "bodyweight_reps": 30,
            "duration_total_s": 0,
            "attendance": {
                "scheduled": 2,
                "completed": 2,
                "missed": 0,
                "break_days": 0,
                "consistency_pct": 100.0,
                "weekly": [],
            },
            "weekly": [],
        },
        "strength": {"exercises": [], "records": [], "e1rm_series": {}},
        "body": {"measurements": [], "composition": [], "weight_series": []},
        "muscles": {"ratings": [], "training_exposure": []},
        "recovery": {"checkin_averages": {"days": 0}, "sleep": {}},
        "lifestyle": {"steps": {}, "cardio": {}, "hydration": {}, "nutrition": {}, "supplements": []},
        "injuries": {"injuries": []},
        "goals": {"goals": []},
        "context": {"splits": [], "breaks": [], "deloads": []},
        "observations": [{"text": "Sample observation for Batch 7 verification."}],
    }


def _test_open_policy() -> intel_mod.AuthoritativePolicy:
    """Controlled test-only policy permitting selected deterministic/formula outputs."""
    base = intel_mod.load_authoritative_policy()
    gates = dict(base.gates)
    gates["TEST_OPEN_GATE"] = {
        "gate_id": "TEST_OPEN_GATE",
        "eng_ok": True,
        "personal_active": True,
    }
    outputs = dict(base.outputs)
    outputs[("m1", "f02_session_best_e1rm_kg")] = {
        **base.outputs[("m1", "f02_session_best_e1rm_kg")],
        "gate_ids": ["TEST_OPEN_GATE"],
        "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": True},
    }
    outputs[("m4", "bmi_whtr_weight_trends")] = {
        **base.outputs[("m4", "bmi_whtr_weight_trends")],
        "gate_ids": ["TEST_OPEN_GATE"],
        "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": True},
    }
    outputs[("m4", "rfm_recal_bf_fm_ffm")] = {
        **base.outputs[("m4", "rfm_recal_bf_fm_ffm")],
        "gate_ids": ["TEST_OPEN_GATE"],
        "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": True},
    }
    return intel_mod.AuthoritativePolicy(outputs=outputs, gates=gates, disclosures=base.disclosures)


def _valid_snapshot_dict(policy: intel_mod.AuthoritativePolicy | None = None):
    pol = policy or _test_open_policy()
    return {
        "schema_version": intel_mod.SNAPSHOT_SCHEMA_VERSION,
        "calculated_at_utc": "2026-11-30T23:59:59Z",
        "as_of_utc": "2026-11-30T18:00:00Z",
        "period_start": "2026-11-01",
        "period_end": "2026-11-30",
        "source_scope": "client_local_snapshot",
        "pending_changes": 2,
        "last_full_sync_utc": "2026-11-29T12:00:00Z",
        "sync_incomplete": True,
        "results": [
            {
                "model_id": "m1",
                "output_id": "f02_session_best_e1rm_kg",
                "subject": "bench-press",
                "method_id": "m1_session_best_e1rm",
                "method_version": "1.0",
                "config_version": "1.1",
                "output_class": "formula_estimate",
                "availability_status": "available",
                "scientific_eligibility": "personal_deterministic",
                "recommendation_eligible": False,
                "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": True},
                "value": 102.5,
                "unit": "kg",
                "formula_id": "epley",
                "history_window": "90d",
                "observation_timestamp": "2026-11-28T10:00:00Z",
                "data_sufficiency": {"sessions": 6, "span_days": 40},
                "reason_codes": [],
                "restriction_codes": [],
                "disclosure_ids": list(pol.outputs[("m1", "f02_session_best_e1rm_kg")].get("disclosure_ids", [])),
                "inputs_hash": "abc123",
            },
            {
                "model_id": "m4",
                "output_id": "bmi_whtr_weight_trends",
                "subject": "=SUM(1,1)",
                "method_id": "m4_anthro",
                "method_version": "1.0",
                "config_version": "1.1",
                "output_class": "deterministic_calc",
                "availability_status": "available",
                "scientific_eligibility": "personal_deterministic",
                "recommendation_eligible": False,
                "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": True},
                "value": {"bmi": 24.7, "whtr": None},
                "unit": "kg/m2",
                "history_window": "90d",
                "reason_codes": [],
                "restriction_codes": [],
                "disclosure_ids": list(pol.outputs[("m4", "bmi_whtr_weight_trends")].get("disclosure_ids", [])),
            },
            {
                "model_id": "m4",
                "output_id": "rfm_recal_bf_fm_ffm",
                "subject": "owner",
                "method_id": "m4_rfm_recal",
                "method_version": "1.0",
                "config_version": "1.1",
                "output_class": "formula_estimate",
                "availability_status": "abstained",
                "scientific_eligibility": "personal_provisional_restricted",
                "recommendation_eligible": False,
                "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": False},
                "value": None,
                "unit": "%",
                "reason_codes": ["MISSING_SEX_INPUT"],
                "restriction_codes": [],
                "disclosure_ids": list(pol.outputs[("m4", "rfm_recal_bf_fm_ffm")].get("disclosure_ids", [])),
                "artifact_id": "rfm_recal_inference_params_v1.0.json",
                "artifact_sha256": "f8520f924b88b6a39afd9b5124ac61de8ab9e8def4444b568d4425356ba0c9e3",
            },
        ],
    }


@pytest.fixture
def patched_reports(monkeypatch):
    monkeypatch.setattr(reports_route, "engine", _FakeEngine())
    monkeypatch.setattr(reports_route, "build_summary", lambda *_a, **_kw: _sample_summary())
    app.dependency_overrides[require_owner] = lambda: Owner(user_id="test-owner", token="tok")
    yield TestClient(app)
    app.dependency_overrides.clear()


def test_auth_required_on_post_export():
    c = TestClient(app)
    r = c.post("/api/v1/reports/export", json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf"})
    assert r.status_code == 401


def test_get_and_post_without_snapshot_remain_compatible(patched_reports):
    g_xlsx = patched_reports.get("/api/v1/reports/export?period=monthly&year=2026&month=11&format=xlsx")
    p_xlsx = patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "xlsx"},
    )
    assert g_xlsx.status_code == 200 and p_xlsx.status_code == 200
    assert "Intelligence" not in load_workbook(BytesIO(g_xlsx.content)).sheetnames
    assert "Intelligence" not in load_workbook(BytesIO(p_xlsx.content)).sheetnames

    g_pdf = patched_reports.get("/api/v1/reports/export?period=monthly&year=2026&month=11&format=pdf")
    p_pdf = patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf"},
    )
    assert g_pdf.status_code == 200 and p_pdf.status_code == 200
    assert g_pdf.content.startswith(b"%PDF") and p_pdf.content.startswith(b"%PDF")


def test_post_with_permitted_snapshot_generates_verified_pdf_and_xlsx(patched_reports, monkeypatch):
    pol = _test_open_policy()
    monkeypatch.setattr(intel_mod, "load_authoritative_policy", lambda: pol)
    snap = _valid_snapshot_dict(pol)

    r_xlsx = patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "xlsx", "intelligence_snapshot": snap},
    )
    r_pdf = patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": snap},
    )
    assert r_xlsx.status_code == 200, r_xlsx.text
    assert r_pdf.status_code == 200, r_pdf.text

    # Save representative generated artifacts outside the git tree for owner inspection.
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    (ARTIFACTS_DIR / "batch7_sample_intelligence_report.xlsx").write_bytes(r_xlsx.content)
    (ARTIFACTS_DIR / "batch7_sample_intelligence_report.pdf").write_bytes(r_pdf.content)

    # Verify Excel structure, numeric type, missing=None, formula-injection guard.
    wb = load_workbook(BytesIO(r_xlsx.content))
    assert "Summary" in wb.sheetnames and "Intelligence" in wb.sheetnames
    ws = wb["Intelligence"]
    assert ws.auto_filter.ref and ws.freeze_panes == "A2"
    rows = list(ws.iter_rows(min_row=2, values_only=True))
    assert len(rows) == 3
    m1_row = next(r for r in rows if r[1] == "f02_session_best_e1rm_kg")
    assert isinstance(m1_row[3], (int, float)) and m1_row[3] == 102.5
    assert m1_row[4] == "kg" and m1_row[5] == "epley"
    # Formula injection neutralized on untrusted subject string.
    m4_row = next(r for r in rows if r[1] == "bmi_whtr_weight_trends")
    assert str(m4_row[2]).startswith("'")
    # Abstained RFM value stays None (empty cell), never 0.
    rfm_row = next(r for r in rows if r[1] == "rfm_recal_bf_fm_ffm")
    assert rfm_row[3] is None and rfm_row[6] == "abstained"

    # Verify PDF readable text, sections, values, disclosures, freshness, and abstention.
    reader = PdfReader(BytesIO(r_pdf.content))
    text_all = " ".join(pg.extract_text() for pg in reader.pages)
    assert "Personal fitness report" in text_all
    assert "November 2026" in text_all
    assert "Intelligence analytics (client snapshot)" in text_all
    assert "not independently server-verified" in text_all
    assert "102.5" in text_all and "kg" in text_all
    assert "Pending unsynced changes: 2" in text_all
    assert "f14_plateau_and_o3_hgbt" not in text_all
    assert "b1_b2_recovery_baselines" not in text_all


def test_frozen_policy_rejects_restricted_and_manipulated_snapshots(patched_reports):
    # Real frozen IT-02 v1.1 policy (no monkeypatch!)
    base = _valid_snapshot_dict(intel_mod.load_authoritative_policy())

    # 1. Frozen M1/M4 values are blocked while gates remain open.
    r = patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": base},
    )
    assert r.status_code == 422

    # 2. Research-only M1 output rejected even if client sets active/eligible=true.
    bad_research = _valid_snapshot_dict(intel_mod.load_authoritative_policy())
    bad_research["results"] = [{
        "model_id": "m1",
        "output_id": "f14_plateau_and_o3_hgbt",
        "method_id": "o3_hgbt",
        "method_version": "1.0",
        "config_version": "1.1",
        "output_class": "research_prediction",
        "availability_status": "available",
        "scientific_eligibility": "research_only",
        "recommendation_eligible": True,
        "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": True},
        "value": 0.9,
        "disclosure_ids": [],
    }]
    assert patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": bad_research},
    ).status_code == 422

    # 3. Unknown output rejected.
    bad_unknown = _valid_snapshot_dict(intel_mod.load_authoritative_policy())
    bad_unknown["results"][0]["output_id"] = "fake_output"
    bad_unknown["results"] = [bad_unknown["results"][0]]
    assert patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": bad_unknown},
    ).status_code == 422

    # 4. Frozen v1.1 M2 descriptive summary (implemented=false) stays blocked.
    bad_m2 = _valid_snapshot_dict(intel_mod.load_frozen_v11_policy())
    bad_m2["results"] = [{
        "model_id": "m2",
        "output_id": "checkin_descriptive_summary",
        "method_id": "m2_desc",
        "method_version": "1.0",
        "config_version": "1.1",
        "output_class": "deterministic_calc",
        "availability_status": "available",
        "scientific_eligibility": "descriptive_only",
        "recommendation_eligible": False,
        "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": False},
        "value": {"energy": 4},
        "disclosure_ids": ["DIS_M2_DESCRIPTIVE_ONLY"],
    }]
    with pytest.raises(intel_mod.SnapshotValidationError):
        intel_mod.validate_snapshot(
            intel_mod.IntelligenceSnapshot.model_validate(bad_m2),
            date(2026, 11, 1),
            date(2026, 11, 30),
            policy=intel_mod.load_frozen_v11_policy(),
        )

    # 4b. Active v1.2 policy accepts eligible M2 descriptive + M4 BMI/WHtR ONLY
    #     when active=false, recommendation_eligible=false, and disclosures present,
    #     while keeping active=true strictly rejected (422).
    v12_pol = intel_mod.load_authoritative_policy()
    ok_v12 = _valid_snapshot_dict(v12_pol)
    ok_v12["results"] = [
        {
            "model_id": "m2",
            "output_id": "checkin_descriptive_summary",
            "method_id": "m2_desc",
            "method_version": "1.0",
            "config_version": "1.2",
            "output_class": "measured",
            "availability_status": "limited",
            "scientific_eligibility": "descriptive_only",
            "recommendation_eligible": False,
            "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": False},
            "value": {"energy": 4, "scale": "1..5"},
            "reason_codes": ["HISTORICAL_DAY_RESOLUTION_ONLY"],
            "disclosure_ids": list(v12_pol.outputs[("m2", "checkin_descriptive_summary")].get("disclosure_ids", [])),
        },
        {
            "model_id": "m4",
            "output_id": "bmi_whtr_weight_trends",
            "method_id": "m4_anthro",
            "method_version": "1.0",
            "config_version": "1.2",
            "output_class": "deterministic_calc",
            "availability_status": "available",
            "scientific_eligibility": "personal_deterministic",
            "recommendation_eligible": False,
            "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": False},
            "value": {"bmi": 24.7, "whtr": None},
            "disclosure_ids": list(v12_pol.outputs[("m4", "bmi_whtr_weight_trends")].get("disclosure_ids", [])),
        },
    ]
    assert patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": ok_v12},
    ).status_code == 200
    bad_v12_active = {
        **ok_v12,
        "results": [{
            **ok_v12["results"][0],
            "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": True},
        }],
    }
    assert patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": bad_v12_active},
    ).status_code == 422
    bad_v12_rec = {
        **ok_v12,
        "results": [{
            **ok_v12["results"][0],
            "recommendation_eligible": True,
        }],
    }
    assert patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": bad_v12_rec},
    ).status_code == 422
    bad_v12_m3 = {
        **ok_v12,
        "results": [{
            "model_id": "m3",
            "output_id": "m01_direct_m02_indirect_exposure",
            "method_id": "m3_exp",
            "method_version": "1.0",
            "config_version": "1.2",
            "output_class": "deterministic_calc",
            "availability_status": "available",
            "scientific_eligibility": "descriptive_only",
            "recommendation_eligible": False,
            "deployment_flags": {"implemented": True, "eligible": True, "licence_ok": True, "active": False},
            "value": {"direct_sets": 10},
            "disclosure_ids": list(v12_pol.outputs[("m3", "m01_direct_m02_indirect_exposure")].get("disclosure_ids", [])),
        }],
    }
    assert patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": bad_v12_m3},
    ).status_code == 422

    # 5. Non-finite float rejected.
    raw_nan = json.dumps({
        "period": "monthly", "year": 2026, "month": 11, "format": "pdf",
        "intelligence_snapshot": {
            **base,
            "results": [{
                **base["results"][0],
                "value": 1.0,
            }],
        },
    }).replace("1.0", "NaN")
    assert patched_reports.post(
        "/api/v1/reports/export",
        content=raw_nan,
        headers={"Content-Type": "application/json"},
    ).status_code == 422

    # 6. Oversized payload (>256 KiB) rejected with 413.
    big = " " * (intel_mod.MAX_SNAPSHOT_BYTES + 10)
    assert patched_reports.post(
        "/api/v1/reports/export",
        content=big,
        headers={"Content-Type": "application/json"},
    ).status_code == 413

    # 7. Invalid as_of outside report period rejected.
    bad_asof = _valid_snapshot_dict(intel_mod.load_authoritative_policy())
    bad_asof["as_of_utc"] = "2026-12-15T00:00:00Z"
    bad_asof["calculated_at_utc"] = "2026-12-15T00:00:00Z"
    bad_asof["results"] = []
    assert patched_reports.post(
        "/api/v1/reports/export",
        json={"period": "monthly", "year": 2026, "month": 11, "format": "pdf", "intelligence_snapshot": bad_asof},
    ).status_code == 422

    # 8. Missing required disclosure rejected.
    pol = _test_open_policy()
    no_disc = _valid_snapshot_dict(pol)
    no_disc["results"] = [{**no_disc["results"][2], "disclosure_ids": []}]
    with pytest.raises(intel_mod.SnapshotValidationError, match="missing required disclosure_ids"):
        intel_mod.validate_snapshot(
            intel_mod.IntelligenceSnapshot.model_validate(no_disc),
            date(2026, 11, 1),
            date(2026, 11, 30),
            policy=pol,
        )

    # 9. Duplicate output identity rejected by Pydantic.
    dup = _valid_snapshot_dict(pol)
    dup["results"] = [dup["results"][0], dup["results"][0]]
    with pytest.raises(ValueError, match="duplicate output identity"):
        intel_mod.IntelligenceSnapshot.model_validate(dup)

    # 10. Abstained result with non-null value rejected by Pydantic.
    bad_abstain = _valid_snapshot_dict(pol)
    bad_abstain["results"] = [{**bad_abstain["results"][2], "value": 15.0}]
    with pytest.raises(ValueError, match="must not carry a value"):
        intel_mod.IntelligenceSnapshot.model_validate(bad_abstain)


def test_direct_renderer_functions_handle_none_intelligence():
    p = resolve_period("monthly", year=2026, month=11)
    s = _sample_summary()
    pdf = build_pdf(s, intelligence=None)
    wb = load_workbook(BytesIO(build_workbook(_FakeConn(), p, s, intelligence=None)))
    assert pdf.startswith(b"%PDF")
    assert "Intelligence" not in wb.sheetnames
