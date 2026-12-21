# Run the lot on one computer

From the repo root use Docker Compose 2.20.2 or later, Bash and OpenSSL.
For an existing deployment, keep the original project name, volume and
`.env`. [Back up the existing DB](BACKUP.md) before upgrading. Run the
initializer first to add the separate API password. It preserves existing
credentials. Protect the file and keep recovery copies outside Git.

```sh
bash tool/init_env.sh
docker compose build api
docker compose up -d --wait
docker compose logs migrate api
curl -fsS http://127.0.0.1:8787/health
```

Initial setup downloads packages. After setup the API, accounts and PostgreSQL
run locally. A one-shot migration service provisions the database before the API starts.
It uses the owner password. Only the limited `park_api` credential reaches
the web process. The API and database restart when Docker restarts.
Keep Docker enabled on the lot host. Set `PARK_PORT` in `.env` to change
the loopback port, then adjust the proxy or debug endpoint to match.
The lot opens daily from
00:00 to 24:00 UTC with 20 spaces at USD 1 per hour. Reservations start on a
half hour within the next seven days, last 1–8 whole hours and end by midnight.
All quotes and times are validated again inside the booking transaction.
No card processing or remote identity service is used.

The database is internal to Compose. Only the API is published on loopback.
Use Android emulator host alias 10.0.2.2 or adb reverse for USB testing. For
Wi-Fi clients put an HTTPS reverse proxy in front of localhost:8787, with a
certificate trusted by the phones and access limited to the lot network.
Do not expose PostgreSQL, serve passwords over plain Wi-Fi or forward internet
traffic to this development stack. Use one API worker for the in-memory limits.
Registration and sign-in share a limit of 60 attempts per minute per client
address. New reservation attempts have a separate limit of 60 per minute
per account. Replaying a saved confirmation still returns its reference.
After a rate limit, wait one minute and retry the original request.

Drivers create accounts in the app. Staff access requires a new account
provisioned on the lot host. The command prompts for a password and assigns
the attendant to this lot. It refuses to promote an existing account.

```sh
docker compose run --rm migrate python -m server.admin create-staff attendant01
```

Optional demo accounts on an empty database
require three distinct private passwords in your environment (8–128 characters).
Run the following commands to seed or reset an account. Reset revokes sessions.

```sh
docker compose run --rm -e DEMO_DRIVER1_PASSWORD -e DEMO_DRIVER2_PASSWORD -e DEMO_STAFF_PASSWORD migrate python -m server.admin seed
docker compose run --rm migrate python -m server.admin reset driver1
```

Stop with `docker compose down`. The named volume persists. Never add
`--volumes` to a shutdown command for a lot with real bookings. See [encrypted backups and restore drills](BACKUP.md) and the [pilot runbook](../docs/PILOT.md).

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
