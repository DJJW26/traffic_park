"""API integration checks. Run against a migrated, disposable *_test database."""

import os
from collections import OrderedDict
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from threading import Barrier
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg.conninfo import conninfo_to_dict

from server import auth
from server.main import app


@pytest.fixture(scope="module")
def sql():
    dsn = os.environ.get("DATABASE_URL", "")
    if not conninfo_to_dict(dsn).get("dbname", "").endswith("_test"):
        pytest.fail("Set DATABASE_URL to a disposable migrated database ending in _test")
    with psycopg.connect(dsn, autocommit=True) as conn:
        assert conn.info.dbname.endswith("_test")
        yield conn


@pytest.fixture(scope="module")
def drivers(sql):
    ids = []
    with TestClient(app) as first, TestClient(app) as second:
        try:
            for client in (first, second):
                body = {"username": uuid4().hex, "password": uuid4().hex}
                registered = client.post("/auth/register", json=body)
                assert registered.status_code == 200, registered.text
                data = registered.json()
                ids.append(data["user"]["id"])
                client.headers["Authorization"] = f"Bearer {data['token']}"
            yield first, second
        finally:
            for uid in ids:
                sql.execute("DELETE FROM allocations WHERE driver_id = %s", (uid,))
                sql.execute("DELETE FROM users WHERE id = %s", (uid,))


@pytest.fixture
def start():
    tomorrow = datetime.now(timezone.utc) + timedelta(days=1)
    return tomorrow.replace(hour=10, minute=0, second=0, microsecond=0)


def booking(client, start, space=7):
    return {
        "space": space,
        "start": start.isoformat(),
        "hours": 2,
        "rate_version": client.get("/lot").json()["rate_version"],
        "request_key": str(uuid4()),
    }


def availability(client, start):
    params = {"start": start.isoformat(), "hours": 1}
    response = client.get("/availability", params=params)
    assert response.status_code == 200, response.text
    return {s["number"]: s["status"] for s in response.json()["spaces"]}


def race(*attempts):
    gate = Barrier(len(attempts), timeout=10)

    def submit(attempt):
        client, payload = attempt
        gate.wait()
        return client.post("/reservations", json=payload)

    with ThreadPoolExecutor(max_workers=len(attempts)) as workers:
        return list(workers.map(submit, attempts))


def test_competing_drivers_and_ownership(drivers, start):
    payloads = [booking(driver, start) for driver in drivers]
    replies = race(*zip(drivers, payloads))
    codes = [r.status_code for r in replies]
    assert sorted(codes) == [201, 409]
    i = codes.index(201)
    owner, other = drivers[i], drivers[1 - i]
    assert replies[1 - i].json()["detail"] == "space_taken"
    saved = replies[i].json()
    by_key = f"/reservations/by-key/{saved['request_key']}"
    cancel = f"/reservations/{saved['id']}/cancel"

    assert owner.get(by_key).json() == saved
    assert other.get(by_key).status_code == 404
    assert saved["id"] not in {r["id"] for r in other.get("/reservations").json()}
    assert other.post(cancel).status_code == 404
    slots = availability(other, start + timedelta(minutes=90))
    assert len(slots) == 20 and slots[7] == "reserved" and slots[8] == "available"
    assert availability(other, start + timedelta(hours=2))[7] == "available"

    cancelled = owner.post(cancel).json()
    assert cancelled["cancelled_at"]
    assert owner.post(cancel).json() == cancelled
    assert availability(other, start)[7] == "available"
    assert other.post("/reservations", json=payloads[1 - i]).status_code == 201


def test_concurrent_retry_returns_one_reference(drivers, start):
    owner = drivers[0]
    payload = booking(owner, start, space=11)
    with TestClient(app, headers=dict(owner.headers)) as retry:
        one, two = race((owner, payload), (retry, payload))
    assert one.status_code == two.status_code == 201
    assert one.json() == two.json()
    history = owner.get("/reservations").json()
    assert [r["reference"] for r in history].count(one.json()["reference"]) == 1
    changed = owner.post("/reservations", json={**payload, "space": 12})
    assert changed.status_code == 409 and changed.json()["detail"] == "key_reused"


def test_booking_limit_preserves_replay_and_isolates_accounts(drivers, start, monkeypatch):
    monkeypatch.setattr(auth, "_booking_attempts", OrderedDict())
    now = 100.0
    monkeypatch.setattr(auth, "monotonic", lambda: now)
    owner, other = drivers
    payload = booking(owner, start, space=9)
    saved = owner.post("/reservations", json=payload)
    assert saved.status_code == 201
    for _ in range(59):
        conflict = {**payload, "request_key": str(uuid4())}
        assert owner.post("/reservations", json=conflict).status_code == 409

    next_booking = booking(owner, start, space=10)
    limited = owner.post("/reservations", json=next_booking)
    assert limited.status_code == 429 and limited.headers["Retry-After"] == "60"
    assert owner.post("/reservations", json=payload).json() == saved.json()
    assert other.post("/reservations", json=booking(other, start, space=12)).status_code == 201

    now += 60
    assert owner.post("/reservations", json=next_booking).status_code == 201


def test_price_change_requires_review_and_keeps_saved_price(drivers, start, sql):
    driver = drivers[0]
    payload = booking(driver, start, space=14)
    old = driver.get("/lot").json()["hourly_cents"]
    new = old + 150
    try:
        sql.execute("UPDATE lots SET hourly_cents = %s WHERE id = 'demo'", (new,))
        changed = driver.post("/reservations", json=payload)
        assert changed.status_code == 409 and changed.json()["detail"] == "price_changed"
        draft = {"space": 14, "start": start.isoformat(), "hours": 3}
        quote = driver.post("/quote", json=draft).json()
        assert quote["total_cents"] == 3 * new
        payload.update(draft, rate_version=quote["rate_version"])
        assert driver.post("/reservations", json=payload).status_code == 201
    finally:
        sql.execute("UPDATE lots SET hourly_cents = %s WHERE id = 'demo'", (old,))
    retry = driver.post("/reservations", json=payload)
    assert retry.status_code == 201 and retry.json()["total_cents"] == 3 * new


def test_closure_blocks_overlapping_reservation(drivers, start, sql):
    driver = drivers[1]
    closure_id = sql.execute(
        """INSERT INTO allocations (kind, space, starts_at, ends_at, reason)
           VALUES ('closure', 15, %s, %s, 'test') RETURNING id""",
        (start, start + timedelta(hours=1)),
    ).fetchone()[0]
    try:
        assert availability(driver, start)[15] == "closed"
        result = driver.post("/reservations", json=booking(driver, start, space=15))
        assert result.status_code == 409 and result.json()["detail"] == "space_closed"
    finally:
        sql.execute("DELETE FROM allocations WHERE id = %s", (closure_id,))


def test_server_validates_time_window_and_rejects_forged_price(drivers, start):
    driver = drivers[0]
    draft = {"space": 17, "start": start.isoformat(), "hours": 1}
    for change in [
        {"hours": 0},
        {"hours": 9},
        {"start": start.replace(minute=15).isoformat()},
        {"start": start.replace(tzinfo=None).isoformat()},
        {"start": (start - timedelta(days=2)).isoformat()},
        {"start": (start + timedelta(days=8)).isoformat()},
        {"start": start.replace(hour=23, minute=30).isoformat()},
        {"total_cents": 1},
    ]:
        assert driver.post("/quote", json={**draft, **change}).status_code == 422
    draft["start"] = start.replace(hour=23).isoformat()
    assert driver.post("/quote", json=draft).status_code == 200


def test_cancellation_rejected_after_start(drivers, start, sql):
    driver = drivers[1]
    result = driver.post("/reservations", json=booking(driver, start, space=18))
    assert result.status_code == 201
    rid = result.json()["id"]
    sql.execute(
        """UPDATE allocations SET starts_at = now() - interval '1 hour',
           ends_at = now() + interval '1 hour' WHERE id = %s""",
        (rid,),
    )
    denied = driver.post(f"/reservations/{rid}/cancel")
    assert denied.status_code == 409 and denied.json()["detail"] == "too_late"


def test_authentication_and_logout(sql):
    credentials = {"username": uuid4().hex, "password": uuid4().hex}
    with TestClient(app) as client:
        assert client.get("/reservations").status_code == 401
        forged = client.post("/auth/register", json={**credentials, "role": "staff"})
        assert forged.status_code == 422
        signup = client.post("/auth/register", json=credentials)
        assert signup.status_code == 200
        user = signup.json()["user"]
        try:
            assert user["role"] == "driver"
            assert client.post("/auth/register", json=credentials).status_code == 409
            wrong = {**credentials, "password": uuid4().hex}
            assert client.post("/auth/login", json=wrong).status_code == 401
            token = client.post("/auth/login", json=credentials).json()["token"]
            client.headers["Authorization"] = f"Bearer {token}"
            assert client.get("/auth/me").json() == user
            assert client.post("/auth/logout").status_code == 204
            assert client.get("/auth/me").status_code == 401
        finally:
            sql.execute("DELETE FROM users WHERE id = %s", (user["id"],))
