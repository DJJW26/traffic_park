"""Local accounts and revocable bearer sessions for the lot API."""

import os
import secrets
from collections import OrderedDict, deque
from collections.abc import Iterator
from hashlib import sha256
from threading import BoundedSemaphore, Lock
from time import monotonic
from typing import Annotated
from uuid import UUID

import psycopg
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import APIRouter, Depends, HTTPException, Request, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from psycopg.rows import dict_row
from pydantic import BaseModel, ConfigDict, Field, SecretStr

router = APIRouter(prefix="/auth")
_bearer = HTTPBearer(auto_error=False)
_hasher = PasswordHasher()
# Bound memory use during concurrent Argon2 operations.
_hash_slots = BoundedSemaphore(2)
_auth_attempts: OrderedDict[str, deque[float]] = OrderedDict()
_booking_attempts: OrderedDict[str, deque[float]] = OrderedDict()
_attempt_lock = Lock()


class Credentials(BaseModel):
    model_config = ConfigDict(extra="forbid")

    username: str = Field(pattern=r"^[a-zA-Z0-9_.-]{3,32}$")
    password: SecretStr = Field(min_length=8, max_length=128)


def db() -> Iterator[psycopg.Connection]:
    with psycopg.connect(os.environ["DATABASE_URL"], row_factory=dict_row) as conn:
        yield conn


# Commit before FastAPI sends a confirmation to the phone.
Database = Annotated[psycopg.Connection, Depends(db, scope="function")]


def _limit(windows: OrderedDict[str, deque[float]], key: str) -> None:
    """Per-process sliding window for the single on-site API instance."""
    with _attempt_lock:
        now = monotonic()
        attempts = windows.setdefault(key, deque())
        windows.move_to_end(key)
        if len(windows) > 1024:
            windows.popitem(last=False)
        while attempts and attempts[0] <= now - 60:
            attempts.popleft()
        if len(attempts) >= 60:
            raise HTTPException(429, "too_many_attempts", headers={"Retry-After": "60"})
        attempts.append(now)


def _throttle(request: Request) -> None:
    _limit(_auth_attempts, request.client.host if request.client else "unknown")


def throttle_booking(user_id: UUID) -> None:
    _limit(_booking_attempts, str(user_id))


def _token_digest(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
) -> bytes:
    if credentials is None:
        raise HTTPException(401, "unauthorized")
    return sha256(credentials.credentials.encode()).digest()


Digest = Annotated[bytes, Depends(_token_digest)]


def current_user(conn: Database, digest: Digest) -> dict:
    user = conn.execute(
        """SELECT u.id, u.username, u.role FROM users u
           JOIN sessions s ON s.user_id = u.id
           WHERE s.token_digest = %s AND s.expires_at > now()""",
        (digest,),
    ).fetchone()
    if not user:
        raise HTTPException(401, "unauthorized")
    return user


def _issue(conn: psycopg.Connection, user: dict) -> dict:
    token = secrets.token_urlsafe(32)
    conn.execute(
        "DELETE FROM sessions WHERE user_id = %s AND expires_at <= now()",
        (user["id"],),
    )
    conn.execute(
        "INSERT INTO sessions (user_id, token_digest) VALUES (%s, %s)",
        (user["id"], sha256(token.encode()).digest()),
    )
    return {"token": token, "user": user}


@router.post("/register", dependencies=[Depends(_throttle)])
def register(data: Credentials, conn: Database) -> dict:
    with _hash_slots:
        encoded = _hasher.hash(data.password.get_secret_value())
    user = conn.execute(
        """INSERT INTO users (username, password_hash) VALUES (%s, %s)
           ON CONFLICT (username) DO NOTHING RETURNING id, username, role""",
        (data.username.lower(), encoded),
    ).fetchone()
    if not user:
        raise HTTPException(409, "username_taken")
    return _issue(conn, user)


@router.post("/login", dependencies=[Depends(_throttle)])
def login(data: Credentials, conn: Database) -> dict:
    # Serialize login with admin resets so an old password cannot mint a new session.
    user = conn.execute(
        "SELECT id, username, role, password_hash FROM users WHERE username = %s FOR UPDATE",
        (data.username.lower(),),
    ).fetchone()
    password = data.password.get_secret_value()
    with _hash_slots:
        if not user:
            _hasher.hash(password)  # Match the work of checking an existing account.
            raise HTTPException(401, "invalid_credentials")
        try:
            _hasher.verify(user.pop("password_hash"), password)
        except VerifyMismatchError:
            raise HTTPException(401, "invalid_credentials") from None
    return _issue(conn, user)


@router.get("/me")
def me(user: dict = Depends(current_user)) -> dict:
    return user


@router.post("/logout")
def logout(conn: Database, digest: Digest, user: dict = Depends(current_user)) -> Response:
    conn.execute(
        "DELETE FROM sessions WHERE token_digest = %s AND user_id = %s",
        (digest, user["id"]),
    )
    return Response(status_code=204)
