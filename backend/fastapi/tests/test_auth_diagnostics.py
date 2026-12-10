import httpx
import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

from app.core import auth
from app.core.auth import classify_auth_answer
from app.main import app

client = TestClient(app)
_REAL_CLIENT = httpx.AsyncClient


def test_a_bad_key_is_this_services_problem_not_the_owners_sign_in():
    status, detail = classify_auth_answer(401, "", "Invalid authentication credentials")
    assert status == 503 and detail.startswith("service_misconfigured")
    status, detail = classify_auth_answer(401, "", "No API key found in request")
    assert status == 503


def test_a_rejected_token_is_401_with_the_reason():
    assert classify_auth_answer(403, "session_not_found", "Session from session_id claim in JWT does not exist") == (
        401,
        "token_rejected: session_not_found",
    )
    assert classify_auth_answer(401, "bad_jwt", "invalid JWT")[0] == 401


def test_a_wrong_url_and_upstream_errors_are_503():
    assert classify_auth_answer(404, "", "")[0] == 503
    assert classify_auth_answer(502, "", "")[0] == 503


def _patch_supabase(monkeypatch, handler):
    transport = httpx.MockTransport(handler)
    real = _REAL_CLIENT
    monkeypatch.setattr(auth.httpx, "AsyncClient", lambda **kw: real(transport=transport, **kw))
    monkeypatch.setattr(auth.settings, "SUPABASE_URL", "https://example.ts.net")
    monkeypatch.setattr(auth.settings, "SUPABASE_PUBLISHABLE_KEY", "sb_publishable_test")


@pytest.mark.anyio
async def test_verify_token_returns_the_user_id(monkeypatch):
    seen = {}

    def handler(request):
        seen["auth"] = request.headers["authorization"]
        seen["key"] = request.headers["apikey"]
        return httpx.Response(200, json={"id": "user-1"})

    _patch_supabase(monkeypatch, handler)
    assert await auth.verify_token("SECRET-JWT-VALUE") == "user-1"
    assert seen == {"auth": "Bearer SECRET-JWT-VALUE", "key": "sb_publishable_test"}


@pytest.mark.anyio
async def test_verify_token_explains_a_refusal(monkeypatch):
    _patch_supabase(monkeypatch, lambda r: httpx.Response(403, json={"error_code": "session_not_found", "msg": "x"}))
    with pytest.raises(HTTPException) as e:
        await auth.verify_token("SECRET-JWT-VALUE")
    assert e.value.status_code == 401 and "session_not_found" in e.value.detail
    assert "SECRET-JWT-VALUE" not in e.value.detail


@pytest.mark.anyio
async def test_verify_token_unreachable_supabase_is_503(monkeypatch):
    def handler(request):
        raise httpx.ConnectError("down")

    _patch_supabase(monkeypatch, handler)
    with pytest.raises(HTTPException) as e:
        await auth.verify_token("SECRET-JWT-VALUE")
    assert e.value.status_code == 503 and e.value.detail.startswith("auth_unreachable")


@pytest.mark.anyio
async def test_verify_token_without_configuration_is_503(monkeypatch):
    monkeypatch.setattr(auth.settings, "SUPABASE_URL", "")
    with pytest.raises(HTTPException) as e:
        await auth.verify_token("SECRET-JWT-VALUE")
    assert e.value.status_code == 503


@pytest.mark.anyio
async def test_health_auth_reports_status_without_secrets(monkeypatch):
    _patch_supabase(monkeypatch, lambda r: httpx.Response(401, json={"message": "Invalid authentication credentials"}))
    result = await auth.check_auth_backend()
    assert result == {"status": "key_rejected", "supabase_host": "example.ts.net"}
    _patch_supabase(monkeypatch, lambda r: httpx.Response(200, json={"name": "GoTrue"}))
    assert (await auth.check_auth_backend())["status"] == "ok"
