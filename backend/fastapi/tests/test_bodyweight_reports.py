"""Report figures for bodyweight, timed and assisted work, from backend/tests/sample_data_bodyweight.sql (three Tuesdays in October 2026).
Pull-ups: best set 6, 8, 12 reps. Plank: 30, 45, 60 s. Assisted dips: 40, 30, 20 kg of assistance, 8 reps."""
from io import BytesIO

import pytest
from openpyxl import load_workbook
from pypdf import PdfReader
from sqlalchemy import text

from app.reports.excel import build_workbook
from app.reports.pdf import build_pdf
from app.reports.periods import resolve_period
from app.reports.summary import build_summary

OCT = resolve_period("monthly", year=2026, month=10)


@pytest.fixture
def oct_summary(conn):
    return build_summary(conn, OCT)


def _ex(s, name):
    return next(e for e in s["strength"]["exercises"] if e["exercise"] == name)


def test_bodyweight_progress_is_reported_in_reps(oct_summary):
    pu = _ex(oct_summary, "Pull-ups (sample)")
    assert pu["exercise_type"] == "bodyweight" and pu["volume_kg"] is None and pu["first_e1rm_kg"] is None
    assert pu["progress"] == {"measure": "max_reps", "first": 6, "last": 12, "change_pct": 100.0, "lower_is_better": False}


def test_timed_and_assisted_progress(oct_summary):
    pl = _ex(oct_summary, "Plank (sample)")
    assert pl["progress"] == {"measure": "max_duration_s", "first": 30, "last": 60, "change_pct": 100.0, "lower_is_better": False}
    ad = _ex(oct_summary, "Assisted dips (sample)")
    assert ad["progress"] == {"measure": "assistance_kg", "first": 40, "last": 20, "change_pct": -50.0, "lower_is_better": True}
    assert ad["volume_kg"] is None


def test_records_of_the_new_kinds_are_reported(oct_summary):
    kinds = {(r["exercise"], r["kind"]) for r in oct_summary["strength"]["records"]}
    assert ("Pull-ups (sample)", "max_reps") in kinds and ("Plank (sample)", "max_duration_s") in kinds and ("Assisted dips (sample)", "min_assistance") in kinds


def test_reps_and_seconds_are_reported_apart_from_kg_volume(conn, oct_summary):
    t = oct_summary["training"]
    assert t["bodyweight_reps"] == 141 and t["duration_total_s"] == 360     # pull-ups 15 + 21 + 33, assisted dips 3 x 24
    expected = conn.execute(text("""select coalesce(sum(st.weight_kg * st.reps), 0) from sets st join session_exercises se on se.id = st.session_exercise_id
        join exercises e on e.id = se.exercise_id join workout_sessions s on s.id = se.session_id
        where st.deleted_at is null and se.deleted_at is null and s.deleted_at is null and s.status = 'completed' and st.set_type = 'working' and st.completed
          and e.exercise_type = 'weighted' and s.local_date between :a and :b"""), {"a": OCT.start, "b": OCT.end}).scalar()
    assert float(expected) == pytest.approx(t["volume_kg"]), "volume_kg holds weighted work only"
    codes = {o["code"] for o in oct_summary["observations"]}
    assert {"bodyweight_work", "reps_change", "duration_change", "assistance_change"} <= codes


def test_excel_has_the_new_columns(conn, oct_summary):
    wb = load_workbook(BytesIO(build_workbook(conn, OCT, oct_summary)))
    assert {"Bodyweight reps", "Timed work (s)"} <= {c.value for c in wb["Workout sessions"][1]}
    assert {"Exercise type", "Duration (s)"} <= {c.value for c in wb["Exercise sets"][1]}
    assert {"Longest set (s)", "Lowest assistance (kg)", "Most reps in a set"} <= {c.value for c in wb["Strength progression"][1]}


def test_pdf_shows_bodyweight_progress(oct_summary):
    reader = PdfReader(BytesIO(build_pdf(oct_summary)))
    # Table cells wrap, so a label can be split over lines: compare with the white space collapsed.
    body = " ".join(" ".join(p.extract_text().split()) for p in reader.pages)
    assert "Pull-ups" in body and "Most reps in a set" in body and "not medical advice" in body
