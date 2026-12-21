"""Run only in the on-site migration service, never in the HTTP process."""
import os

import psycopg
from psycopg import sql

from .migrate import migrate


def provision():
    password = os.environ["PARK_API_PASSWORD"]
    if len(password) < 32:
        raise ValueError("Set a separate random API database password.")
    migrate()
    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        conn.execute("SELECT pg_advisory_xact_lock(737210)")
        if not conn.execute("SELECT 1 FROM pg_roles WHERE rolname='park_api'").fetchone():
            conn.execute("CREATE ROLE park_api LOGIN")
        conn.execute(sql.SQL(
            "ALTER ROLE park_api NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION "
            "NOBYPASSRLS PASSWORD {}"
        ).format(sql.Literal(password)))
        conn.execute("""
            GRANT USAGE ON SCHEMA public TO park_api;
            GRANT SELECT ON lots, spaces, users, sessions, allocations, lot_staff,
                audit_events TO park_api;
            GRANT INSERT (username, password_hash) ON users TO park_api;
            GRANT INSERT, DELETE ON sessions TO park_api;
            GRANT INSERT, UPDATE (cancelled_at, checked_in_at, checked_out_at, no_show_at)
                ON allocations TO park_api;
            GRANT UPDATE (paused) ON lots TO park_api;
            GRANT INSERT ON audit_events TO park_api;
            -- PostgreSQL row locking requires UPDATE on at least one column.
            -- No grant to update user roles or insert staff assignments.
            GRANT UPDATE (created_at) ON users TO park_api;
            GRANT UPDATE (lot_id) ON spaces, lot_staff TO park_api;
        """)


if __name__ == "__main__":
    provision()
