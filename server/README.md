# Run the lot on one computer

From the repo root with Docker Compose v2 and OpenSSL installed, create a
local password once. Keep .env private and retain it with the database backup.

```sh
test -f .env || (umask 077 && printf 'PARK_DB_PASSWORD=%s\n' "$(openssl rand -hex 32)" > .env)
docker compose up -d --build
docker compose logs api
curl http://127.0.0.1:8787/health
```

Initial setup downloads packages. After setup the API, accounts and PostgreSQL
run locally. The API runs migrations at startup. The lot opens daily from
00:00 to 24:00 UTC with 20 spaces at USD 1 per hour. Reservations start on a
half hour within the next seven days, last 1–8 whole hours and end by midnight.
All quotes and times are validated again inside the booking transaction.
No card processing or remote identity service is used.

The database is internal to Compose. Only the API is published on loopback.
Use Android emulator host alias 10.0.2.2 or adb reverse for USB testing. For
Wi-Fi clients put an HTTPS reverse proxy in front of localhost:8787, with a
certificate trusted by the phones and access limited to the lot network.
Do not expose PostgreSQL, serve passwords over plain Wi-Fi or forward internet
traffic to this development stack. Use one API worker for the in-memory limiter.

Create accounts in the app. Optional demo accounts on an empty database
require three distinct private passwords in your environment (8–128 characters).
Run the following commands to seed or reset an account. Reset revokes sessions.

```sh
docker compose exec -e DEMO_DRIVER1_PASSWORD -e DEMO_DRIVER2_PASSWORD -e DEMO_STAFF_PASSWORD api python -m server.admin seed
docker compose exec api python -m server.admin reset driver1
```

Stop with `docker compose down`. The named volume persists. Never add
`--volumes` to a shutdown command for a lot with real bookings. Back up
locally with `docker compose exec -T db pg_dump -U park -Fc park > /secure/path/park.dump`.

## Integration tests

Use a **separate, disposable** PostgreSQL 17 database. Start with an empty database. The suite changes rates
and creates synthetic bookings. It refuses database names without the `_test` suffix.
From the repository root, with DATABASE_URL pointing to that database, run

```sh
python3.12 -m venv .venv
.venv/bin/pip install -r server/requirements-test.txt
flutter pub get --enforce-lockfile
bash tool/check_reservations.sh
```

The migration role must be able to install btree_gist. Never edit an applied SQL
file. Add a numbered migration and exercise it on the test database first.

The script applies the migrations twice, runs the API suite, starts an
isolated HTTP server on 127.0.0.1:9876 and runs the Flutter client tests.
It simulates failure before and after a reservation commit, restores sessions
and checks cancellation and rebooking by a competing driver. Synthetic
accounts remain in this disposable database. Use a fresh database if test
spaces have been allocated by a previous interrupted run.
