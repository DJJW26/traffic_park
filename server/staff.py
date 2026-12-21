"""Staff operations on the single local lot."""

from datetime import timedelta, timezone
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException
from psycopg.errors import ExclusionViolation, UniqueViolation
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field

from .auth import Database, current_user

router = APIRouter(prefix="/staff")


def _staff(conn: Database, user: dict = Depends(current_user)):
    # Keep the assignment and role valid until this request commits.
    if not conn.execute(
        """SELECT 1 FROM lot_staff ls JOIN users u ON u.id = ls.user_id
           WHERE ls.lot_id = 'demo' AND ls.user_id = %s AND u.role = 'staff'
           FOR SHARE OF ls, u""",
        (user["id"],),
    ).fetchone():
        raise HTTPException(403, "forbidden")
    return user


Staff = Annotated[dict, Depends(_staff)]


class Visit(BaseModel):
    model_config = ConfigDict(extra="forbid")
    event: Literal["check_in", "check_out", "no_show"]


class Reason(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    reason: str = Field(min_length=1, max_length=240)


class Closure(Reason):
    space: int = Field(gt=0, le=2147483647, strict=True)
    start: AwareDatetime | None = None
    end: AwareDatetime


class Pause(Reason):
    paused: bool = Field(strict=True)


def _record(conn, actor, action, allocation=None, reason=None):
    row = allocation or {}
    conn.execute(
        """INSERT INTO audit_events
               (lot_id, actor_id, actor, action, allocation_id, space, reference, reason)
           VALUES ('demo', %s, %s, %s, %s, %s, %s, %s)""",
        (actor["id"], actor["username"], action, row.get("id"), row.get("space"),
         row.get("reference"), reason),
    )


@router.get("/audit")
def audit(conn: Database, staff: Staff):
    return conn.execute(
        """SELECT actor, action, at, space, reference, reason
           FROM audit_events WHERE lot_id = 'demo' ORDER BY at DESC, id DESC LIMIT 100"""
    ).fetchall()


def _status(row, now):
    if row["checked_out_at"]:
        return "departed"
    if row["no_show_at"]:
        return "no_show"
    if row["checked_in_at"]:
        return "overdue" if now >= row["end"] else "present"
    if now < row["start"]:
        return "upcoming"
    return "missed" if now >= row["end"] else "due"


@router.get("/roster")
def roster(conn: Database, staff: Staff):
    result = conn.execute(
        "SELECT clock_timestamp() AS server_time, paused FROM lots WHERE id = 'demo'"
    ).fetchone()
    now = result["server_time"]
    midnight = now.astimezone(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    result["spaces"] = [
        row["number"] for row in conn.execute(
            "SELECT number FROM spaces WHERE lot_id = 'demo' AND enabled ORDER BY number"
        )
    ]
    result["bookings"] = []
    result["closures"] = []
    rows = conn.execute(
        """SELECT a.id, a.space, a.kind, a.reason, a.reference, a.total_cents,
                  a.starts_at AS start, a.ends_at AS "end",
                  a.checked_in_at, a.checked_out_at, a.no_show_at
           FROM allocations a JOIN spaces s ON s.number = a.space
           WHERE s.lot_id = 'demo' AND a.cancelled_at IS NULL AND (
               (a.kind = 'closure' AND a.ends_at > %s) OR
               (a.kind = 'reservation' AND (
                   (a.ends_at > %s AND a.starts_at <= %s) OR
                   (a.checked_in_at IS NOT NULL AND a.checked_out_at IS NULL))))
           ORDER BY a.starts_at, a.space""",
        (now, midnight, now + timedelta(days=7)),
    )
    for row in rows:
        item = {k: row[k] for k in ("id", "space", "start", "end")}
        if row["kind"] == "closure":
            result["closures"].append({**item, "reason": row["reason"]})
        else:
            result["bookings"].append({
                **item, "reference": row["reference"], "total_cents": row["total_cents"],
                "status": _status(row, now),
            })
    return result


@router.post("/visits/{booking_id}")
def visit(booking_id: UUID, body: Visit, conn: Database, staff: Staff):
    row = conn.execute(
        """SELECT a.id, a.space, a.reference, a.starts_at AS start, a.ends_at AS "end",
                  a.checked_in_at, a.checked_out_at, a.no_show_at
           FROM allocations a JOIN spaces s ON s.number = a.space
           WHERE s.lot_id = 'demo' AND a.id = %s AND a.kind = 'reservation'
                 AND a.cancelled_at IS NULL FOR UPDATE OF a""",
        (booking_id,),
    ).fetchone()
    if not row:
        raise HTTPException(404, "booking_not_found")
    now = conn.execute("SELECT clock_timestamp() AS instant").fetchone()["instant"]
    allowed, column = {
        "check_in": ({"due"}, "checked_in_at"),
        "check_out": ({"present", "overdue"}, "checked_out_at"),
        "no_show": ({"due", "missed"}, "no_show_at"),
    }[body.event]
    if _status(row, now) not in allowed:
        raise HTTPException(409, "invalid_transition")
    try:
        conn.execute(f"UPDATE allocations SET {column} = %s WHERE id = %s", (now, booking_id))
    except UniqueViolation as error:
        # The occupancy index also covers simultaneous check-ins by different staff.
        raise HTTPException(409, "space_occupied") from error
    _record(conn, staff, body.event, row)
    row[column] = now
    return {"status": _status(row, now)}


@router.post("/closures", status_code=201)
def close_space(body: Closure, conn: Database, staff: Staff):
    # Use the same space lock and exclusion constraint as reservation requests.
    if not conn.execute(
        """SELECT 1 FROM spaces WHERE lot_id = 'demo' AND number = %s AND enabled
           FOR UPDATE""",
        (body.space,),
    ).fetchone():
        raise HTTPException(404, "space_not_found")
    now = conn.execute("SELECT clock_timestamp() AS instant").fetchone()["instant"]
    start = body.start or now
    if start < now or body.end <= start:
        raise HTTPException(422, "invalid_time")
    try:
        row = conn.execute(
            """INSERT INTO allocations (kind, space, starts_at, ends_at, reason)
               VALUES ('closure', %s, %s, %s, %s)
               RETURNING id, space, starts_at AS start, ends_at AS "end", reason""",
            (body.space, start, body.end, body.reason),
        ).fetchone()
    except ExclusionViolation as error:
        raise HTTPException(409, "space_taken") from error
    _record(conn, staff, "close", row, body.reason)
    return row


@router.post("/closures/{closure_id}/reopen")
def reopen(closure_id: UUID, body: Reason, conn: Database, staff: Staff):
    row = conn.execute(
        """UPDATE allocations a SET cancelled_at = clock_timestamp()
           FROM spaces s WHERE s.lot_id = 'demo' AND a.space = s.number
               AND a.id = %s AND a.kind = 'closure' AND a.cancelled_at IS NULL
               AND a.ends_at > clock_timestamp() RETURNING a.id, a.space""",
        (closure_id,),
    ).fetchone()
    if not row:
        raise HTTPException(404, "closure_not_found")
    _record(conn, staff, "reopen", row, body.reason)
    return row


@router.post("/pause")
def pause(body: Pause, conn: Database, staff: Staff):
    changed = conn.execute(
        """UPDATE lots SET paused = %s WHERE id = 'demo'
           AND paused <> %s RETURNING id""",
        (body.paused, body.paused),
    ).fetchone()
    if changed:
        _record(conn, staff, "pause" if body.paused else "resume", reason=body.reason)
    return {"paused": body.paused}
