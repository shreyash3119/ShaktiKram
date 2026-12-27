"""Validated, request-scoped Intelligence snapshot contract for PDF/Excel exports.

Trust boundary:
- This module validates and renders client-calculated AnalyticResult snapshots.
- It does NOT recompute scientific models, persist snapshots, or accept client
  claims of scientific eligibility, licensing, or activation as authoritative.
- Authoritative metadata is loaded read-only from the promoted IT-02 v1.2 assets
  under `application/assets/intelligence/` (frozen v1.1 files remain archived
  side-by-side untouched; overridable via `SKX_INTELLIGENCE_ASSETS_DIR`).
  Unknown, unimplemented, restricted, or gate-blocked outputs fail closed.
"""
from __future__ import annotations

import json
import math
import os
import re
from dataclasses import dataclass
from datetime import date, datetime, timezone
from functools import lru_cache
from pathlib import Path
from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

SNAPSHOT_SCHEMA_VERSION = "skx_intel_report_snapshot_v1.0"
MAX_SNAPSHOT_BYTES = 262_144  # 256 KiB
MAX_SNAPSHOT_RESULTS = 128
MAX_VALUE_MAP_KEYS = 32
MAX_CODE_LIST = 32

_ALLOWED_AVAILABILITY = frozenset(
    {"available", "limited", "insufficient", "abstained", "unavailable", "disabled"}
)
_VALUE_FORBIDDEN_AVAILABILITY = frozenset(
    {"insufficient", "abstained", "unavailable", "disabled"}
)
_VALUE_REQUIRED_AVAILABILITY = frozenset({"available", "limited"})
_ALLOWED_OUTPUT_CLASSES = frozenset(
    {
        "deterministic_calc",
        "formula_estimate",
        "measured",
        "research_prediction",
        "rule_observation",
        "statistical_baseline",
    }
)
_ALLOWED_ELIGIBILITY = frozenset(
    {
        "descriptive_only",
        "personal_baseline",
        "personal_deterministic",
        "personal_provisional_restricted",
        "research_only",
    }
)
_SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
_SAFE_ID_RE = re.compile(r"^[A-Za-z0-9._:/-]{1,128}$")

# Canonical gate-ID alias map kept identical to Dart's gate_resolution.dart
# for backward compatibility with frozen IT-02 v1.1 registries.
REGISTRY_TO_CANONICAL_GATE_ALIASES: dict[str, tuple[str, ...]] = {
    "M1-014": ("M1-014/M1-002",),
    "M1-002": ("M1-014/M1-002",),
    "D-E14": ("D-E14_PMDATA", "D-E14_SOCCERMON"),
    "D-F09_FUTURE_REDESIGN": ("D-F09_REDESIGN",),
    "D-F06_SEMANTIC_AUDIT": ("D-F06_AUDIT",),
    "M4-032": ("M4-032/M4-033",),
    "M4-033": ("M4-032/M4-033",),
    "D-F08_REAL_SEX_WAIST": ("D-F08_REAL_INPUTS",),
}
KNOWN_OWNER_DECISION_REFS: frozenset[str] = frozenset({"OD-08_HEIGHT_CONFIRMED_174CM"})


class SnapshotValidationError(ValueError):
    """Raised when an Intelligence snapshot fails schema or policy checks."""


def _is_valid_scalar(v: Any) -> bool:
    if v is None or isinstance(v, (bool, int)):
        return True
    if isinstance(v, float):
        return math.isfinite(v)
    if isinstance(v, str):
        return len(v) <= 512
    return False


def _ensure_tz_aware(dt: datetime, field_name: str) -> datetime:
    if dt.tzinfo is None or dt.utcoffset() is None:
        raise ValueError(f"{field_name} must include a timezone offset")
    return dt.astimezone(timezone.utc)


class DeploymentFlagsPayload(BaseModel):
    model_config = ConfigDict(extra="forbid")

    implemented: bool
    eligible: bool
    licence_ok: bool
    active: bool


class IntelligenceSnapshotResult(BaseModel):
    model_config = ConfigDict(extra="forbid")

    model_id: str = Field(min_length=1, max_length=32)
    output_id: str = Field(min_length=1, max_length=96)
    subject: str = Field(default="owner", min_length=1, max_length=128)
    method_id: str = Field(min_length=1, max_length=96)
    method_version: str = Field(min_length=1, max_length=32)
    config_version: str = Field(min_length=1, max_length=32)
    output_class: str = Field(min_length=1, max_length=48)
    availability_status: str = Field(min_length=1, max_length=32)
    scientific_eligibility: str = Field(min_length=1, max_length=48)
    evidence_tier: str | None = Field(default=None, max_length=48)
    recommendation_eligible: bool = False
    deployment_flags: DeploymentFlagsPayload
    value: Any = None
    unit: str | None = Field(default=None, max_length=32)
    formula_id: str | None = Field(default=None, max_length=48)
    history_window: str | None = Field(default=None, max_length=64)
    observation_timestamp: datetime | None = None
    data_sufficiency: dict[str, Any] | None = None
    reason_codes: list[str] = Field(default_factory=list, max_length=MAX_CODE_LIST)
    restriction_codes: list[str] = Field(default_factory=list, max_length=MAX_CODE_LIST)
    disclosure_ids: list[str] = Field(default_factory=list, max_length=MAX_CODE_LIST)
    inputs_hash: str | None = Field(default=None, max_length=128)
    artifact_id: str | None = Field(default=None, max_length=96)
    artifact_sha256: str | None = Field(default=None, max_length=64)

    @field_validator("model_id", "output_id", "method_id")
    @classmethod
    def _check_id(cls, v: str) -> str:
        if not _SAFE_ID_RE.match(v):
            raise ValueError(f"invalid identifier: {v!r}")
        return v

    @field_validator("output_class")
    @classmethod
    def _check_output_class(cls, v: str) -> str:
        if v not in _ALLOWED_OUTPUT_CLASSES:
            raise ValueError(f"unsupported output_class: {v}")
        return v

    @field_validator("availability_status")
    @classmethod
    def _check_availability(cls, v: str) -> str:
        if v not in _ALLOWED_AVAILABILITY:
            raise ValueError(f"unsupported availability_status: {v}")
        return v

    @field_validator("scientific_eligibility")
    @classmethod
    def _check_eligibility(cls, v: str) -> str:
        if v not in _ALLOWED_ELIGIBILITY:
            raise ValueError(f"unsupported scientific_eligibility: {v}")
        return v

    @field_validator("artifact_sha256")
    @classmethod
    def _check_sha(cls, v: str | None) -> str | None:
        if v is not None and not _SHA256_RE.match(v):
            raise ValueError("artifact_sha256 must be 64 lowercase hex characters")
        return v

    @field_validator("observation_timestamp")
    @classmethod
    def _check_obs_ts(cls, v: datetime | None) -> datetime | None:
        return None if v is None else _ensure_tz_aware(v, "observation_timestamp")

    @field_validator("value")
    @classmethod
    def _check_value(cls, v: Any) -> Any:
        if _is_valid_scalar(v):
            return v
        if isinstance(v, dict):
            if len(v) > MAX_VALUE_MAP_KEYS:
                raise ValueError(f"value object exceeds {MAX_VALUE_MAP_KEYS} keys")
            for k, item in v.items():
                if not isinstance(k, str) or len(k) > 64:
                    raise ValueError("value object keys must be short strings")
                if not _is_valid_scalar(item):
                    raise ValueError(f"value['{k}'] must be a finite scalar or null")
            return v
        raise ValueError("value must be a finite scalar, null, or flat scalar object")

    @field_validator("data_sufficiency")
    @classmethod
    def _check_sufficiency(cls, v: dict[str, Any] | None) -> dict[str, Any] | None:
        if v is None:
            return None
        if len(v) > MAX_VALUE_MAP_KEYS:
            raise ValueError(f"data_sufficiency exceeds {MAX_VALUE_MAP_KEYS} keys")
        for k, item in v.items():
            if not isinstance(k, str) or len(k) > 64 or not _is_valid_scalar(item):
                raise ValueError("data_sufficiency values must be finite scalars or null")
        return v

    @field_validator("reason_codes", "restriction_codes", "disclosure_ids")
    @classmethod
    def _check_codes(cls, v: list[str]) -> list[str]:
        for item in v:
            if not isinstance(item, str) or not _SAFE_ID_RE.match(item):
                raise ValueError(f"invalid code identifier: {item!r}")
        return v

    @model_validator(mode="after")
    def _check_value_consistency(self) -> IntelligenceSnapshotResult:
        if self.availability_status in _VALUE_FORBIDDEN_AVAILABILITY and self.value is not None:
            raise ValueError(
                f"availability_status={self.availability_status} must not carry a value"
            )
        if self.availability_status in _VALUE_REQUIRED_AVAILABILITY and self.value is None:
            raise ValueError(
                f"availability_status={self.availability_status} requires a non-null value"
            )
        return self


class IntelligenceSnapshot(BaseModel):
    model_config = ConfigDict(extra="forbid")

    schema_version: Literal["skx_intel_report_snapshot_v1.0"] = SNAPSHOT_SCHEMA_VERSION
    calculated_at_utc: datetime
    as_of_utc: datetime
    period_start: date
    period_end: date
    source_scope: Literal["client_local_snapshot"] = "client_local_snapshot"
    pending_changes: int | None = Field(default=None, ge=0, le=1_000_000)
    last_full_sync_utc: datetime | None = None
    sync_incomplete: bool | None = None
    results: list[IntelligenceSnapshotResult] = Field(
        default_factory=list, max_length=MAX_SNAPSHOT_RESULTS
    )

    @field_validator("calculated_at_utc", "as_of_utc")
    @classmethod
    def _check_required_ts(cls, v: datetime) -> datetime:
        return _ensure_tz_aware(v, "timestamp")

    @field_validator("last_full_sync_utc")
    @classmethod
    def _check_sync_ts(cls, v: datetime | None) -> datetime | None:
        return None if v is None else _ensure_tz_aware(v, "last_full_sync_utc")

    @model_validator(mode="after")
    def _check_period_and_duplicates(self) -> IntelligenceSnapshot:
        if self.period_end < self.period_start:
            raise ValueError("period_end must not be before period_start")
        if self.as_of_utc.date() < self.period_start or self.as_of_utc.date() > self.period_end:
            raise ValueError("as_of_utc must fall within [period_start, period_end]")
        if self.as_of_utc > self.calculated_at_utc:
            raise ValueError("as_of_utc must not be after calculated_at_utc")
        seen: set[tuple[str, str, str]] = set()
        for r in self.results:
            key = (r.model_id, r.output_id, r.subject)
            if key in seen:
                raise ValueError(
                    f"duplicate output identity in snapshot: {r.model_id}/{r.output_id}/{r.subject}"
                )
            seen.add(key)
        return self


@dataclass(frozen=True)
class AuthoritativePolicy:
    outputs: dict[tuple[str, str], dict[str, Any]]
    gates: dict[str, dict[str, Any]]
    disclosures: dict[str, str]


@dataclass(frozen=True)
class ValidatedSnapshotResult:
    model_id: str
    output_id: str
    subject: str
    method_id: str
    method_version: str
    config_version: str
    output_class: str
    availability_status: str
    scientific_eligibility: str
    evidence_tier: str | None
    recommendation_eligible: bool
    value: Any
    unit: str | None
    formula_id: str | None
    history_window: str | None
    observation_timestamp: datetime | None
    data_sufficiency: dict[str, Any] | None
    reason_codes: tuple[str, ...]
    restriction_codes: tuple[str, ...]
    disclosure_ids: tuple[str, ...]
    inputs_hash: str | None
    artifact_id: str | None
    artifact_sha256: str | None


@dataclass(frozen=True)
class ValidatedIntelligenceSnapshot:
    schema_version: str
    calculated_at_utc: datetime
    as_of_utc: datetime
    period_start: date
    period_end: date
    source_scope: str
    pending_changes: int | None
    last_full_sync_utc: datetime | None
    sync_incomplete: bool | None
    results: tuple[ValidatedSnapshotResult, ...]
    disclosures: dict[str, str]


def _default_assets_dir() -> Path:
    from app.core.config import settings

    env = os.environ.get("SKX_INTELLIGENCE_ASSETS_DIR") or settings.SKX_INTELLIGENCE_ASSETS_DIR
    if env:
        return Path(env)
    return Path(__file__).resolve().parents[4] / "application" / "assets" / "intelligence"


@lru_cache(maxsize=2)
def _load_policy_files(registry_file: str, restrictions_file: str) -> AuthoritativePolicy:
    assets = _default_assets_dir()
    reg = json.loads((assets / registry_file).read_text(encoding="utf-8"))
    res = json.loads((assets / restrictions_file).read_text(encoding="utf-8"))
    disc = json.loads((assets / "disclosures_v1.0.json").read_text(encoding="utf-8"))

    outputs = {(o["model_id"], o["output_id"]): o for o in reg["outputs"]}
    gates = {g["gate_id"]: g for g in res["gates"]}
    disclosures: dict[str, str] = {}
    raw_disc = disc.get("disclosures", disc)
    if isinstance(raw_disc, list):
        for item in raw_disc:
            did = item.get("disclosure_id") or item.get("id")
            text = item.get("text") or item.get("message") or ""
            if isinstance(did, str) and did:
                disclosures[did] = str(text)
    elif isinstance(raw_disc, dict):
        for k, v in raw_disc.items():
            disclosures[str(k)] = str(v.get("text", v) if isinstance(v, dict) else v)

    return AuthoritativePolicy(outputs=outputs, gates=gates, disclosures=disclosures)


def load_authoritative_policy() -> AuthoritativePolicy:
    """Loads the active promoted v1.3 policy (zero outputs globally activated; F1-F8 recorded)."""
    return _load_policy_files("method_registry_v1.3.json", "restriction_config_v1.3.json")


def load_frozen_v11_policy() -> AuthoritativePolicy:
    """Loads the preserved frozen IT-02 v1.1 policy for archival verification."""
    return _load_policy_files("method_registry_v1.0.json", "restriction_config_v1.0.json")


def resolve_gates_fail_closed(
    raw_gate_ids: list[str], policy: AuthoritativePolicy
) -> tuple[bool, list[str]]:
    """Returns (can_activate, unresolved_ids) using the shared alias map."""
    unresolved: list[str] = []
    resolved: list[dict[str, Any]] = []
    seen: set[str] = set()
    for raw_id in raw_gate_ids:
        if raw_id in policy.gates:
            if raw_id not in seen:
                seen.add(raw_id)
                resolved.append(policy.gates[raw_id])
            continue
        aliases = REGISTRY_TO_CANONICAL_GATE_ALIASES.get(raw_id)
        if aliases:
            all_found = True
            for canon in aliases:
                if canon not in policy.gates:
                    all_found = False
                elif canon not in seen:
                    seen.add(canon)
                    resolved.append(policy.gates[canon])
            if not all_found:
                unresolved.append(raw_id)
            continue
        if raw_id in KNOWN_OWNER_DECISION_REFS:
            continue
        unresolved.append(raw_id)

    can_activate = (not unresolved) and all(
        bool(g.get("eng_ok")) and bool(g.get("personal_active")) for g in resolved
    )
    return can_activate, unresolved


def validate_snapshot(
    snapshot: IntelligenceSnapshot,
    period_start: date,
    period_end: date,
    policy: AuthoritativePolicy | None = None,
) -> ValidatedIntelligenceSnapshot:
    """Strictly validates a client snapshot against authoritative policy (fail-closed)."""
    pol = policy or load_authoritative_policy()
    if snapshot.period_start != period_start or snapshot.period_end != period_end:
        raise SnapshotValidationError(
            "intelligence_snapshot period does not match requested report period"
        )

    validated: list[ValidatedSnapshotResult] = []
    rendered_disclosures: dict[str, str] = {}

    for item in snapshot.results:
        entry = pol.outputs.get((item.model_id, item.output_id))
        if entry is None:
            raise SnapshotValidationError(
                f"unknown intelligence output: {item.model_id}/{item.output_id}"
            )

        allowed_avail = set(entry.get("allowed_availability_states", ()))
        if item.availability_status not in allowed_avail:
            raise SnapshotValidationError(
                f"disallowed availability_status '{item.availability_status}' for "
                f"{item.model_id}/{item.output_id}"
            )

        auth_flags = entry.get("deployment_flags", {})
        gates_ok, unresolved = resolve_gates_fail_closed(
            list(entry.get("gate_ids", ())), pol
        )
        auth_allows_values = (
            bool(auth_flags.get("implemented"))
            and bool(auth_flags.get("eligible"))
            and bool(auth_flags.get("licence_ok"))
            and gates_ok
        )
        auth_allows_rec = bool(entry.get("recommendation_eligible")) and auth_allows_values

        # Trust boundary: client flags must never bypass authoritative restrictions.
        if item.recommendation_eligible and not auth_allows_rec:
            raise SnapshotValidationError(
                f"recommendation_eligible not permitted for {item.model_id}/{item.output_id}"
            )
        if item.deployment_flags.active and not (
            auth_allows_values and bool(auth_flags.get("active"))
        ):
            raise SnapshotValidationError(
                f"active flag not permitted for {item.model_id}/{item.output_id}"
            )
        if item.availability_status in _VALUE_REQUIRED_AVAILABILITY:
            if not auth_allows_values:
                detail = (
                    f"unresolved gates {unresolved}"
                    if unresolved
                    else "authoritative registry/gate restriction"
                )
                raise SnapshotValidationError(
                    f"exporting values is not permitted for {item.model_id}/{item.output_id} ({detail})"
                )

        required_disc = list(entry.get("disclosure_ids", ()))
        client_disc_set = set(item.disclosure_ids)
        missing_disc = [d for d in required_disc if d not in client_disc_set]
        if missing_disc:
            raise SnapshotValidationError(
                f"missing required disclosure_ids for {item.model_id}/{item.output_id}: {missing_disc}"
            )
        for did in item.disclosure_ids:
            if did not in pol.disclosures:
                raise SnapshotValidationError(f"unknown disclosure_id: {did}")
            rendered_disclosures[did] = pol.disclosures[did]

        # Authoritative metadata overrides client-supplied class/eligibility labels.
        validated.append(
            ValidatedSnapshotResult(
                model_id=item.model_id,
                output_id=item.output_id,
                subject=item.subject,
                method_id=str(entry.get("method_id", item.method_id)),
                method_version=str(entry.get("method_version", item.method_version)),
                config_version=str(entry.get("config_version", item.config_version)),
                output_class=str(entry.get("output_class", item.output_class)),
                availability_status=item.availability_status,
                scientific_eligibility=str(
                    entry.get("scientific_eligibility", item.scientific_eligibility)
                ),
                evidence_tier=entry.get("evidence_tier"),
                recommendation_eligible=auth_allows_rec and item.recommendation_eligible,
                value=item.value,
                unit=item.unit,
                formula_id=item.formula_id,
                history_window=item.history_window,
                observation_timestamp=item.observation_timestamp,
                data_sufficiency=item.data_sufficiency,
                reason_codes=tuple(item.reason_codes),
                restriction_codes=tuple(entry.get("restriction_codes", item.restriction_codes)),
                disclosure_ids=tuple(item.disclosure_ids),
                inputs_hash=item.inputs_hash,
                artifact_id=item.artifact_id,
                artifact_sha256=item.artifact_sha256,
            )
        )

    return ValidatedIntelligenceSnapshot(
        schema_version=snapshot.schema_version,
        calculated_at_utc=snapshot.calculated_at_utc,
        as_of_utc=snapshot.as_of_utc,
        period_start=snapshot.period_start,
        period_end=snapshot.period_end,
        source_scope=snapshot.source_scope,
        pending_changes=snapshot.pending_changes,
        last_full_sync_utc=snapshot.last_full_sync_utc,
        sync_incomplete=snapshot.sync_incomplete,
        results=tuple(validated),
        disclosures=rendered_disclosures,
    )
