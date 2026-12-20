"""Apply ordered migrations once, atomically, before starting the local API."""

import hashlib
import os
from pathlib import Path

import psycopg


def migrate():
    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        conn.execute("SELECT pg_advisory_xact_lock(737210)")
        conn.execute("""CREATE TABLE IF NOT EXISTS schema_migrations (
            name text PRIMARY KEY, digest text NOT NULL,
            applied_at timestamptz NOT NULL DEFAULT now())""")
        for path in sorted(Path(__file__).with_name("migrations").glob("*.sql")):
            source = path.read_text(encoding="utf-8")
            digest = hashlib.sha256(source.encode()).hexdigest()
            previous = conn.execute(
                "SELECT digest FROM schema_migrations WHERE name = %s", (path.name,)
            ).fetchone()
            if previous:
                if previous[0] != digest:
                    raise RuntimeError(f"Applied migration changed: {path.name}")
                continue
            conn.execute(source)
            conn.execute(
                "INSERT INTO schema_migrations(name, digest) VALUES (%s, %s)",
                (path.name, digest),
            )
            print(f"Applied {path.name}")


if __name__ == "__main__":
    migrate()
