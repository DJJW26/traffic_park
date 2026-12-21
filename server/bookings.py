"""Single-lot pricing, availability and private reservation history."""

from datetime import datetime, timedelta, timezone
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from psycopg.errors import ExclusionViolation
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field

from .auth import Database, current_user, throttle_booking

router = APIRouter(dependencies=[Depends(current_user)])
Driver = Annotated[dict, Depends(current_user)]

# Keep the original price and duration on every read, even after a rate edit.
FIELDS = """
    id, reference, request_key, space, starts_at AS start, ends_at AS "end",
    (extract(epoch FROM ends_at - starts_at) / 3600)::int AS hours,
    hourly_cents, total_cents, rate_version, currency, cancelled_at
"""


class Selection(BaseModel):
    model_config = ConfigDict(extra="forbid")
    space: int = Field(gt=0, le=2147483647, strict=True)
    start: AwareDatetime
    hours: int = Field(ge=1, le=8, strict=True)


class Reservation(Selection):
    rate_version: int = Field(gt=0, strict=True)
    request_key: UUID


@router.get("/lot")
def lot(conn: Database):
    # A shared lock prevents pricing or pause changes during a reservation.
    return conn.execute(
        "SELECT *, clock_timestamp() AS server_time FROM lots WHERE id = 'demo' FOR SHARE"
    ).fetchone()


def _window(start: datetime, hours: int, config: dict):
    now = config["server_time"]
    if not now < start <= now + timedelta(days=7):
        raise HTTPException(422, "invalid_time")
    start = start.astimezone(timezone.utc)
    if start.minute not in (0, 30) or start.second or start.microsecond:
        raise HTTPException(422, "invalid_time")
    end = start + timedelta(hours=hours)
    midnight = start.replace(hour=0, minute=0)
    if (start.hour < config["open_hour"]
            or end > midnight + timedelta(hours=config["close_hour"])):
        raise HTTPException(422, "outside_hours")
    return start, end


@router.get("/availability")
def availability(conn: Database, start: AwareDatetime, hours: Annotated[int, Query(ge=1, le=8)]):
    config = lot(conn)
    start, end = _window(start, hours, config)
    # A long query interval can touch multiple adjacent allocations for one space.
    rows = conn.execute(
        """
        SELECT DISTINCT ON (s.number) s.number,
               CASE WHEN %s OR NOT s.enabled OR a.kind = 'closure' THEN 'closed'
                    WHEN a.kind = 'reservation' THEN 'reserved' ELSE 'available' END AS status
          FROM spaces s
          LEFT JOIN allocations a ON a.space = s.number AND a.cancelled_at IS NULL
            AND tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(%s, %s, '[)')
         WHERE s.lot_id = 'demo'
         ORDER BY s.number, a.kind
        """,
        (config["paused"], start, end),
    ).fetchall()
    return {"spaces": rows, "paused": config["paused"], "server_time": config["server_time"]}


@router.post("/quote")
def quote(body: Selection, conn: Database):
    config = lot(conn)
    if config["paused"]:
        raise HTTPException(409, "lot_paused")
    start, end = _window(body.start, body.hours, config)
    space = conn.execute(
        "SELECT enabled FROM spaces WHERE number = %s AND lot_id = 'demo' FOR UPDATE",
        (body.space,),
    ).fetchone()
    if space is None:
        raise HTTPException(404, "space_not_found")
    conflict = conn.execute(
        """
        SELECT kind FROM allocations WHERE space = %s AND cancelled_at IS NULL
           AND tstzrange(starts_at, ends_at, '[)') && tstzrange(%s, %s, '[)')
         ORDER BY kind LIMIT 1
        """,
        (body.space, start, end),
    ).fetchone()
    if not space["enabled"] or (conflict and conflict["kind"] == "closure"):
        raise HTTPException(409, "space_closed")
    if conflict:
        raise HTTPException(409, "space_taken")
    return {
        "space": body.space, "start": start, "end": end, "hours": body.hours,
        "rate_version": config["rate_version"], "currency": config["currency"],
        "hourly_cents": config["hourly_cents"], "total_cents": config["hourly_cents"] * body.hours,
    }


def _by_key(conn, driver_id, key):
    return conn.execute(
        f"SELECT {FIELDS} FROM allocations WHERE driver_id = %s AND request_key = %s",
        (driver_id, key),
    ).fetchone()


@router.post("/reservations", status_code=201)
def reserve(body: Reservation, conn: Database, user: Driver):
    # A retry can reach another worker before the first transaction has committed.
    # Serialize by account and key, then look up the result before revalidating.
    conn.execute(
        "SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))",
        (f"{user['id']}:{body.request_key}",),
    )
    saved = _by_key(conn, user["id"], body.request_key)
    if saved:
        if any(saved[k] != getattr(body, k) for k in ("space", "start", "hours", "rate_version")):
            raise HTTPException(409, "key_reused")
        return saved

    # Recover an existing confirmation even when new attempts are limited.
    throttle_booking(user["id"])
    price = quote(body, conn)
    if body.rate_version != price["rate_version"]:
        raise HTTPException(409, "price_changed")
    try:
        return conn.execute(
            f"""
            INSERT INTO allocations
                (kind, driver_id, request_key, space, starts_at, ends_at,
                 hourly_cents, total_cents, currency, rate_version)
            VALUES
                ('reservation', %(driver)s, %(key)s, %(space)s, %(start)s, %(end)s,
                 %(hourly_cents)s, %(total_cents)s, %(currency)s, %(rate_version)s)
            RETURNING {FIELDS}
            """,
            {**price, "driver": user["id"], "key": body.request_key},
        ).fetchone()
    except ExclusionViolation as error:
        # Covers e.g. a maintenance closure inserted after the quote.
        raise HTTPException(409, "space_taken") from error


@router.get("/reservations")
def history(conn: Database, user: Driver):
    return conn.execute(
        f"SELECT {FIELDS} FROM allocations WHERE driver_id = %s ORDER BY starts_at DESC",
        (user["id"],),
    ).fetchall()


@router.get("/reservations/by-key/{key}")
def by_key(key: UUID, conn: Database, user: Driver):
    saved = _by_key(conn, user["id"], key)
    if not saved:
        raise HTTPException(404, "booking_not_found")
    return saved


@router.post("/reservations/{booking_id}/cancel")
def cancel(booking_id: UUID, conn: Database, user: Driver):
    saved = conn.execute(
        f"SELECT {FIELDS} FROM allocations WHERE id = %s AND driver_id = %s FOR UPDATE",
        (booking_id, user["id"]),
    ).fetchone()
    if not saved:
        raise HTTPException(404, "booking_not_found")
    if saved["cancelled_at"] is not None:
        return saved
    result = conn.execute(
        f"""UPDATE allocations SET cancelled_at = clock_timestamp()
             WHERE id = %s AND starts_at > clock_timestamp() RETURNING {FIELDS}""",
        (booking_id,),
    ).fetchone()
    if not result:
        raise HTTPException(409, "too_late")
    return result
