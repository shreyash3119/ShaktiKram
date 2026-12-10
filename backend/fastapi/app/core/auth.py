
"""Owner check using Supabase Auth and database ownership."""

import logging
from dataclasses import dataclass
from urllib.parse import urlparse

import httpx
from fastapi import Depends, HTTPException
from fastapi.concurrency import run_in_threadpool
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from sqlalchemy import text

from app.core.config import settings
from app.database.connection import engine


# Registers Bearer authentication in OpenAPI / Swagger.
bearer_scheme = HTTPBearer(auto_error=False)


@dataclass
class Owner:
    user_id: str
    token: str


log = logging.getLogger("shaktikram.auth")


def _upstream_reason(r: httpx.Response) -> tuple[str, str]:
    """(error_code, message) from a Supabase Auth / gateway answer. Never includes the token."""
    try:
        body = r.json()
    except ValueError:
        return "", ""
    if not isinstance(body, dict):
        return "", ""
    code = str(body.get("error_code") or body.get("code") or "")
    msg = str(body.get("msg") or body.get("message") or body.get("error_description") or body.get("error") or "")
    return code[:60], msg[:120]


def classify_auth_answer(status: int, code: str, msg: str) -> tuple[int, str]:
    """Maps what Supabase answered to (status for the app, a short reason the app can show).

    The gateway answers a wrong or missing API key with 401 too, so a 401 alone does not mean the owner's sign-in is
    bad. That case is this service's own configuration problem and must not tell the owner to sign out.
    """
    text_ = f"{code} {msg}".lower()
    if "api key" in text_ or "apikey" in text_ or "invalid authentication credentials" in text_:
        return 503, "service_misconfigured: Supabase did not accept this service's SUPABASE_PUBLISHABLE_KEY"
    if status == 404:
        return 503, "service_misconfigured: SUPABASE_URL does not point at a Supabase API (404 on /auth/v1/user)"
    if status in (401, 403):
        reason = code or "token_rejected"
        return 401, f"token_rejected: {reason}"
    return 503, f"auth_unavailable: Supabase Auth answered {status}"


async def verify_token(token: str) -> str:
    """Returns the Supabase user id for a valid access token."""

    if not settings.SUPABASE_URL or not settings.SUPABASE_PUBLISHABLE_KEY:
        raise HTTPException(
            status_code=503,
            detail="service_misconfigured: SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY is not set"
        )

    try:
        async with httpx.AsyncClient(timeout=10) as client:
            r = await client.get(
                f"{settings.SUPABASE_URL.rstrip('/')}/auth/v1/user",
                headers={
                    "Authorization": f"Bearer {token}",
                    "apikey": settings.SUPABASE_PUBLISHABLE_KEY,
                },
            )
    except httpx.HTTPError as e:
        log.warning("Supabase Auth unreachable: %s", type(e).__name__)
        raise HTTPException(status_code=503, detail="auth_unreachable: this service cannot reach Supabase Auth")

    if r.status_code != 200:
        code, msg = _upstream_reason(r)
        status, detail = classify_auth_answer(r.status_code, code, msg)
        log.warning("Sign-in check refused: upstream=%s code=%s msg=%s -> %s", r.status_code, code, msg, status)
        raise HTTPException(
            status_code=status,
            detail=detail,
            headers={"WWW-Authenticate": "Bearer"} if status == 401 else None,
        )

    return r.json()["id"]


async def check_auth_backend() -> dict:
    """What `/health/auth` reports: can this service ask Supabase Auth about a token? No token and no key is returned."""
    if not settings.SUPABASE_URL or not settings.SUPABASE_PUBLISHABLE_KEY:
        return {"status": "not_configured"}
    host = urlparse(settings.SUPABASE_URL).netloc
    try:
        async with httpx.AsyncClient(timeout=5) as client:
            r = await client.get(
                f"{settings.SUPABASE_URL.rstrip('/')}/auth/v1/health",
                headers={"apikey": settings.SUPABASE_PUBLISHABLE_KEY},
            )
    except httpx.HTTPError:
        return {"status": "unreachable", "supabase_host": host}
    if r.status_code == 200 and "GoTrue" in r.text:
        return {"status": "ok", "supabase_host": host}
    if r.status_code in (401, 403):
        return {"status": "key_rejected", "supabase_host": host}
    return {"status": "wrong_service", "supabase_host": host, "upstream_status": r.status_code}


def is_owner(user_id: str) -> bool:
    with engine.connect() as conn:
        return conn.execute(
            text(
                "select 1 from app_owner "
                "where auth_user_id = cast(:u as uuid)"
            ),
            {"u": user_id},
        ).first() is not None


async def require_owner(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
) -> Owner:

    if credentials is None:
        raise HTTPException(
            status_code=401,
            detail="Sign in required",
            headers={"WWW-Authenticate": "Bearer"},
        )

    token = credentials.credentials

    user_id = await verify_token(token)

    if not await run_in_threadpool(is_owner, user_id):
        raise HTTPException(
            status_code=403,
            detail="This account is not the owner"
        )

    return Owner(user_id=user_id, token=token)
