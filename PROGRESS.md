# Park Smart recovery notes

[PR #2](https://github.com/DJJW26/traffic_park/pull/2) builds on Phase 1
([PR #1](https://github.com/DJJW26/traffic_park/pull/1), `81d7901`).
[PR #3](https://github.com/DJJW26/traffic_park/pull/3) adds the remaining phases.
Integrate in order, retargeting each following PR to main once its base lands.
The full working branch is `phases-5-6/attendant-pilot`.

## Recover a checkout

```sh
git clone --branch phases-5-6/attendant-pilot https://github.com/DJJW26/traffic_park.git
cd traffic_park
git log -6 --oneline
```

Follow [server setup](server/README.md), then [Android setup](README.md).
Git contains the code and database migrations. The local volume, private
credentials and backups stay on the lot computer. Reuse that host to retain
existing bookings. Rebuilding on a fresh machine creates empty inventory
unless you restore a local backup.

## Checkpoints

- **Phase 2** · `9baf9fa` adds local FastAPI, PostgreSQL, accounts, availability,
  server pricing, overlap prevention and idempotent reservations.
- **Phase 3** · `8cab5f1` connects the Flutter session, schedule, grid,
  quote and confirmation screens.
- **Phase 4** · `a9de960` adds history, cancellation and durable retries. Later
  commits cover lost responses, cancellation during refresh and session isolation.

- **Phase 5** · `58de1d6` adds the attendant roster, check-in and departure,
  no-shows, closures, pausing, permission checks and an audit trail.
- **Phase 6** · `5e45251` adds Android release signing and emulator checks.
  The final operations changes separate the database roles and provide
  encrypted backups, an isolated restore drill and a supervised pilot checklist.

## Verification and remaining pilot work

20 Flutter tests, 14 PostgreSQL tests and 3 real HTTP client tests cover the
automated flows. The Android workflow builds debug and signed release APKs
using a temporary test certificate and opens the demo screens on emulators.
The local staging drill exercised staff and driver accounts, paused and resumed
bookings and verified encrypted recovery without restoring live sessions.

The [physical shift checklist](docs/PILOT.md) remains for the release owner and
lot operator. It needs their private endpoint, signing key, authorized phones
and on-site reconciliation. No pilot sign-off or public deployment is recorded.
