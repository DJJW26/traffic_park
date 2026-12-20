"""Operator-only commands. Run on the lot host with `python -m server.admin`."""

import argparse
import os
import sys
from getpass import getpass

import psycopg
from argon2 import PasswordHasher
from pydantic import ValidationError

from .auth import Credentials


def _encode(username: str, password: str) -> str:
    try:
        Credentials(username=username, password=password)
    except ValidationError:
        raise ValueError("Expected a valid username and an 8–128 character password.") from None
    return PasswordHasher().hash(password)


def reset_password(username: str, password: str) -> None:
    encoded = _encode(username, password)
    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        user = conn.execute(
            "UPDATE users SET password_hash = %s WHERE username = %s RETURNING id",
            (encoded, username.lower()),
        ).fetchone()
        if not user:
            raise ValueError("Unknown account.")
        conn.execute("DELETE FROM sessions WHERE user_id = %s", (user[0],))


def seed() -> None:
    """Create the three demo accounts together. Never elevate an existing driver."""
    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        for username in ("driver1", "driver2", "staff"):
            variable = f"DEMO_{username.upper()}_PASSWORD"
            password = os.environ.get(variable)
            if not password:
                raise ValueError(f"Set {variable} before seeding.")
            role = "staff" if username == "staff" else "driver"
            created = conn.execute(
                """INSERT INTO users (username, password_hash, role) VALUES (%s, %s, %s)
                   ON CONFLICT (username) DO NOTHING RETURNING id""",
                (username, _encode(username, password), role),
            ).fetchone()
            if not created:
                raise ValueError(f"Account {username} already exists. Seed rolled back.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("seed", help="Add driver1, driver2 and staff on a fresh demo database.")
    commands.add_parser("reset", help="Reset a password and revoke all sessions.").add_argument(
        "username"
    )
    args = parser.parse_args()
    try:
        if args.action == "seed":
            seed()
            print("Created driver1, driver2 and staff.")
        else:
            if not sys.stdin.isatty():
                raise ValueError("Password reset requires an interactive terminal.")
            password = getpass("New password: ")
            if getpass("Repeat new password: ") != password:
                raise ValueError("Passwords do not match.")
            reset_password(args.username, password)
            print("Password reset. All sessions revoked.")
    except ValueError as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
