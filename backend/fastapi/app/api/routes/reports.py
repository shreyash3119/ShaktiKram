import json
import re
from datetime import date
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response
from pydantic import BaseModel, ConfigDict, ValidationError

from app.core.auth import require_owner
from app.core.vocabulary import report_periods
from app.database.connection import engine
from app.reports import periods
from app.reports.excel import SECTIONS, build_workbook
from app.reports.intelligence import (
    MAX_SNAPSHOT_BYTES,
    IntelligenceSnapshot,
    SnapshotValidationError,
    ValidatedIntelligenceSnapshot,
    validate_snapshot,
)
from app.reports.pdf import build_pdf
from app.reports.summary import build_summary, data_date_range

router = APIRouter(prefix="/reports", tags=["Reports"], dependencies=[Depends(require_owner)])


class ReportExportRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    period: str = "monthly"
    year: int | None = None
    month: int | None = None
    quarter: int | None = None
    half: int | None = None
    day: date | None = None
    week_start: date | None = None
    date_from: date | None = None
    date_to: date | None = None
    format: Literal["xlsx", "pdf"] = "xlsx"
    compare: bool = False
    sections: list[str] | None = None
    intelligence_snapshot: IntelligenceSnapshot | None = None


def _resolve_period(
    period: str,
    *,
    year: int | None = None,
    month: int | None = None,
    quarter: int | None = None,
    half: int | None = None,
    day: date | None = None,
    week_start: date | None = None,
    date_from: date | None = None,
    date_to: date | None = None,
) -> periods.Period:
    try:
        first = last = None
        if period == "complete":
            with engine.connect() as conn:
                first, last = data_date_range(conn)
        return periods.resolve_period(
            period,
            year=year,
            month=month,
            quarter=quarter,
            half=half,
            day=day,
            week_start=week_start,
            date_from=date_from,
            date_to=date_to,
            data_first=first,
            data_last=last,
        )
    except periods.PeriodError as e:
        raise HTTPException(status_code=422, detail=str(e))


def period_from_query(period: str = Query("monthly"), year: int | None = None, month: int | None = None, quarter: int | None = None,
                      half: int | None = None, day: date | None = None, week_start: date | None = None,
                      date_from: date | None = None, date_to: date | None = None) -> periods.Period:
    return _resolve_period(
        period,
        year=year,
        month=month,
        quarter=quarter,
        half=half,
        day=day,
        week_start=week_start,
        date_from=date_from,
        date_to=date_to,
    )


def _filename(p: periods.Period, ext: str) -> str:
    return "fitness-report-" + re.sub(r"[^a-z0-9]+", "-", p.label.lower()).strip("-") + "." + ext


@router.get("/periods")
def list_periods():
    return {"periods": report_periods()}


@router.get("/summary")
def summary(p: periods.Period = Depends(period_from_query), compare: bool = False):
    with engine.connect() as conn:
        return build_summary(conn, p, compare=compare)


def _sections(raw: str | None):
    """`workouts,strength,body,lifestyle` (any subset). Missing means everything. Unknown or empty is refused."""
    if raw is None:
        return None
    chosen = [x.strip() for x in raw.split(",") if x.strip()]
    if not chosen or any(x not in SECTIONS for x in chosen):
        raise HTTPException(status_code=422, detail="sections must be a comma list of: " + ", ".join(SECTIONS))
    return set(chosen)


def _sections_list(raw: list[str] | None):
    if raw is None:
        return None
    chosen = [x.strip() for x in raw if x and x.strip()]
    if not chosen or any(x not in SECTIONS for x in chosen):
        raise HTTPException(status_code=422, detail="sections must be a list of: " + ", ".join(SECTIONS))
    return set(chosen)


def _render_export(
    p: periods.Period,
    fmt: str,
    compare: bool,
    chosen: set[str] | None,
    intelligence: ValidatedIntelligenceSnapshot | None = None,
) -> Response:
    with engine.connect() as conn:
        s = build_summary(conn, p, compare=compare)
        if fmt == "xlsx":
            body = build_workbook(conn, p, s, chosen, intelligence=intelligence)
            media = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        else:
            body = build_pdf(s, chosen, intelligence=intelligence)
            media = "application/pdf"
    return Response(
        content=body,
        media_type=media,
        headers={"Content-Disposition": f'attachment; filename="{_filename(p, fmt)}"'},
    )


@router.get("/export")
def export(p: periods.Period = Depends(period_from_query), format: str = Query("xlsx", pattern="^(xlsx|pdf)$"), compare: bool = False,
           sections: str | None = None):
    chosen = _sections(sections)
    return _render_export(p, format, compare, chosen)


@router.post("/export")
async def export_with_intelligence(request: Request):
    """Additive export accepting an optional, request-scoped Intelligence snapshot.

    Snapshots are strictly validated against authoritative IT-02 v1.1 rules,
    never logged verbatim, and never persisted.
    """
    raw = await request.body()
    if len(raw) > MAX_SNAPSHOT_BYTES:
        raise HTTPException(status_code=413, detail="report export payload exceeds 256 KiB limit")
    try:
        parsed_json = json.loads(raw)
        req = ReportExportRequest.model_validate(parsed_json)
    except (json.JSONDecodeError, UnicodeDecodeError):
        raise HTTPException(status_code=422, detail="invalid JSON body")
    except ValidationError as e:
        safe_errors = [
            {"loc": list(err.get("loc", ())), "msg": str(err.get("msg", "")), "type": str(err.get("type", ""))}
            for err in e.errors(include_input=False)
        ]
        raise HTTPException(status_code=422, detail=safe_errors)

    p = _resolve_period(
        req.period,
        year=req.year,
        month=req.month,
        quarter=req.quarter,
        half=req.half,
        day=req.day,
        week_start=req.week_start,
        date_from=req.date_from,
        date_to=req.date_to,
    )
    chosen = _sections_list(req.sections)
    validated_intel: ValidatedIntelligenceSnapshot | None = None
    if req.intelligence_snapshot is not None:
        try:
            validated_intel = validate_snapshot(req.intelligence_snapshot, p.start, p.end)
        except SnapshotValidationError as e:
            raise HTTPException(status_code=422, detail=str(e))
    return _render_export(p, req.format, req.compare, chosen, intelligence=validated_intel)
