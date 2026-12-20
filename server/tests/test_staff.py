"""Staff shift tests against an isolated, migrated *_test database."""

import os
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from threading import Barrier
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg.conninfo import conninfo_to_dict

from server.main import app
from server.tests.test_bookings import availability, booking


@pytest.fixture(scope="module")
def sql():
    dsn = os.environ.get("DATABASE_URL", "")
    if not conninfo_to_dict(dsn).get("dbname", "").endswith("_test"):
        pytest.fail("Set DATABASE_URL to a disposable migrated database ending in _test")
    with psycopg.connect(dsn, autocommit=True) as conn:
        assert conn.info.dbname.endswith("_test")
        yield conn


@pytest.fixture(scope="module")
def shift(sql):
    ids = []
    with TestClient(app) as driver, TestClient(app) as staff, TestClient(app) as outsider:
        try:
            for client in (driver, staff, outsider):
                response = client.post(
                    "/auth/register", json={"username": uuid4().hex, "password": uuid4().hex}
                )
                assert response.status_code == 200, response.text
                data = response.json()
                uid = data["user"]["id"]
                ids.append(uid)
                client.headers["Authorization"] = f"Bearer {data['token']}"
                if client is not driver:
                    sql.execute("UPDATE users SET role = 'staff' WHERE id = %s", (uid,))
                if client is staff:
                    sql.execute("INSERT INTO lot_staff(lot_id,user_id) VALUES ('demo',%s)", (uid,))
            yield driver, staff, outsider
        finally:
            for uid in ids:
                sql.execute("DELETE FROM audit_events WHERE actor_id = %s", (uid,))
                sql.execute("DELETE FROM lot_staff WHERE user_id = %s", (uid,))
                sql.execute("DELETE FROM allocations WHERE driver_id = %s", (uid,))
                sql.execute("DELETE FROM users WHERE id = %s", (uid,))


@pytest.fixture
def start():
    return (datetime.now(timezone.utc) + timedelta(days=1)).replace(
        hour=10, minute=0, second=0, microsecond=0
    )


@pytest.fixture
def reason(sql):
    tag = f"Maintenance {uuid4()}"
    yield tag
    sql.execute("DELETE FROM allocations WHERE kind='closure' AND reason=%s", (tag,))


def closure(start, space, reason):
    return {
        "space": space,
        "start": start.isoformat(),
        "end": (start + timedelta(hours=1)).isoformat(),
        "reason": reason,
    }


def reserve(driver, start, space):
    result = driver.post("/reservations", json=booking(driver, start, space))
    assert result.status_code == 201, result.text
    return result.json()


def roster_entry(staff, saved):
    rows = staff.get("/staff/roster").json()["bookings"]
    matching = [r for r in rows if r["reference"] == saved["reference"]]
    assert len(matching) == 1
    row = matching[0]
    assert (row["id"], row["space"], row["total_cents"]) == (
        saved["id"], saved["space"], saved["total_cents"]
    )
    return row


def make_due(sql, saved):
    sql.execute(
        """UPDATE allocations SET starts_at=now()-interval '1 hour',
           ends_at=now()+interval '1 hour' WHERE id=%s""",
        (saved["id"],),
    )


def test_driver_and_unassigned_staff_denied(shift, start, reason):
    driver, _, outsider = shift
    for client in (driver, outsider):
        assert client.get("/staff/roster").status_code == 403
        assert client.get("/staff/audit").status_code == 403
        for path, body in [
            (f"visits/{uuid4()}", {"event": "check_in"}),
            ("closures", closure(start, 2, reason)),
            (f"closures/{uuid4()}/reopen", {"reason": reason}),
            ("pause", {"paused": False, "reason": reason}),
        ]:
            assert client.post(f"/staff/{path}", json=body).status_code == 403


def test_shift_reconciles_reference_and_rejects_invalid_visits(shift, start, sql):
    driver, staff, _ = shift
    saved = reserve(driver, start, 1)
    visit = f"/staff/visits/{saved['id']}"
    assert roster_entry(staff, saved)["status"] == "upcoming"
    assert staff.post(visit, json={"event": "check_in"}).status_code == 409
    make_due(sql, saved)
    assert roster_entry(staff, saved)["status"] == "due"
    assert staff.post(visit, json={"event": "check_out"}).status_code == 409
    assert staff.post(visit, json={"event": "check_in"}).status_code == 200
    assert roster_entry(staff, saved)["status"] == "present"
    for event in ("check_in", "no_show"):
        assert staff.post(visit, json={"event": event}).status_code == 409
    assert staff.post(visit, json={"event": "check_out"}).status_code == 200
    assert roster_entry(staff, saved)["status"] == "departed"
    assert staff.post(visit, json={"event": "check_out"}).status_code == 409
    assert sql.execute(
        "SELECT cancelled_at IS NULL FROM allocations WHERE id = %s", (saved["id"],)
    ).fetchone()[0]
    audit = staff.get("/staff/audit").json()
    recorded = [a for a in audit if a["reference"] == saved["reference"]]
    assert sorted(a["action"] for a in recorded) == ["check_in", "check_out"]
    assert {a["actor"] for a in recorded} == {staff.get("/auth/me").json()["username"]}


def test_overdue_vehicle_blocks_admission_and_no_show_is_final(shift, start, sql):
    driver, staff, _ = shift
    first = reserve(driver, start, 3)
    make_due(sql, first)
    visit = f"/staff/visits/{first['id']}"
    assert staff.post(visit, json={"event": "check_in"}).status_code == 200
    sql.execute(
        """UPDATE allocations SET starts_at=now()-interval '26 hours',
           checked_in_at=now()-interval '25 hours', ends_at=now()-interval '24 hours'
           WHERE id=%s""",
        (first["id"],),
    )
    assert roster_entry(staff, first)["status"] == "overdue"
    second = reserve(driver, start, 3)
    admission = f"/staff/visits/{second['id']}"
    assert staff.post(admission, json={"event": "no_show"}).status_code == 409
    make_due(sql, second)
    blocked = staff.post(admission, json={"event": "check_in"})
    assert blocked.status_code == 409 and blocked.json()["detail"] == "space_occupied"
    assert staff.post(visit, json={"event": "check_out"}).status_code == 200
    assert staff.post(admission, json={"event": "no_show"}).status_code == 200
    assert roster_entry(staff, second)["status"] == "no_show"
    assert sql.execute(
        "SELECT cancelled_at IS NULL FROM allocations WHERE id = %s", (second["id"],)
    ).fetchone()[0]
    assert staff.post(admission, json={"event": "check_in"}).status_code == 409


def test_maintenance_preserves_confirmed_reservations(shift, start, reason):
    driver, staff, _ = shift
    existing = reserve(driver, start, 4)
    denied = staff.post("/staff/closures", json=closure(start, 4, reason))
    assert denied.status_code == 409 and denied.json()["detail"] == "space_taken"
    assert existing in driver.get("/reservations").json()
    request = closure(start, 5, reason)
    assert staff.post("/staff/closures", json={**request, "reason": " "}).status_code == 422
    response = staff.post("/staff/closures", json=request)
    assert response.status_code == 201, response.text
    cid = response.json()["id"]
    assert cid in {c["id"] for c in staff.get("/staff/roster").json()["closures"]}
    assert availability(driver, start)[5] == "closed"
    reopened = staff.post(f"/staff/closures/{cid}/reopen", json={"reason": reason})
    assert reopened.status_code == 200
    assert availability(driver, start)[5] == "available"
    assert cid not in {c["id"] for c in staff.get("/staff/roster").json()["closures"]}
    events = staff.get("/staff/audit").json()
    assert sorted(e["action"] for e in events if e["reason"] == reason) == ["close", "reopen"]


def test_maintenance_races_reservation(shift, start, reason, sql):
    driver, staff, _ = shift
    gate = Barrier(2, timeout=10)

    def submit(client, path, data):
        gate.wait()
        return client.post(path, json=data)

    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(submit, driver, "/reservations", booking(driver, start, 6))
        b = pool.submit(submit, staff, "/staff/closures", closure(start, 6, reason))
        assert sorted([a.result().status_code, b.result().status_code]) == [201, 409]
    assert sql.execute(
        "SELECT count(*) FROM allocations WHERE space=6 AND starts_at=%s AND cancelled_at IS NULL",
        (start,),
    ).fetchone()[0] == 1


def test_pause_and_resume_keep_existing_reservations(shift, start, reason, sql):
    driver, staff, _ = shift
    previous = driver.get("/lot").json()["paused"]
    assert previous is False, "Use a fresh unpaused demo lot"
    request = booking(driver, start, 10)
    saved = driver.post("/reservations", json=request).json()
    another = booking(driver, start, 12)
    try:
        assert staff.post("/staff/pause", json={"paused": True, "reason": reason}).status_code == 200
        assert staff.get("/staff/roster").json()["paused"] is True
        assert driver.post("/reservations", json=request).json() == saved
        denied = driver.post("/reservations", json=another)
        assert denied.status_code == 409 and denied.json()["detail"] == "lot_paused"
        assert staff.post("/staff/pause", json={"paused": False, "reason": reason}).status_code == 200
        assert driver.post("/reservations", json=another).status_code == 201
        assert saved in driver.get("/reservations").json()
        events = staff.get("/staff/audit").json()
        assert sorted(e["action"] for e in events if e["reason"] == reason) == ["pause", "resume"]
    finally:
        sql.execute("UPDATE lots SET paused=false WHERE id='demo'")
