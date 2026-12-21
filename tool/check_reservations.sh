#!/usr/bin/env bash
# Run from the project root with a disposable PostgreSQL database and the
# dependencies in server/requirements-test.txt installed in .venv.
set -euo pipefail
python=.venv/bin/python
"$python" - <<'PY'
import os
import socket
import psycopg

with socket.socket() as check:
    check.bind(("127.0.0.1", 9876))

with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
    if not conn.info.dbname.endswith("_test"):
        raise SystemExit("Use a disposable database with a name ending in _test.")
PY
"$python" -m server.migrate
"$python" -m server.migrate
"$python" -m pytest -q server/tests
"$python" -m uvicorn server.main:app --host 127.0.0.1 --port 9876 --no-access-log &
api=$!
trap 'kill "$api" 2>/dev/null || true' EXIT
for attempt in {1..30}; do
  kill -0 "$api"
  if curl -fs http://127.0.0.1:9876/health >/dev/null; then break; fi
  sleep 1
done
kill -0 "$api"
curl -fsS http://127.0.0.1:9876/health >/dev/null
flutter test --no-pub -r expanded tool/two_drivers_test.dart
