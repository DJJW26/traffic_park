# Park Smart recovery notes

[PR #2](https://github.com/DJJW26/traffic_park/pull/2) builds on Phase 1
([PR #1](https://github.com/DJJW26/traffic_park/pull/1), `81d7901`).
Integrate Phase 1 first and retarget PR #2 to main before merging it.
The full working branch is `phases-2-4/local-reservations`.

## Recover a checkout

```sh
git clone --branch phases-2-4/local-reservations https://github.com/DJJW26/traffic_park.git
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

Local verification covered 12 Flutter tests, 7 PostgreSQL integration tests
and 3 client tests against a live disposable API. See the PR checks for the
Android build and emulator smoke test. The next planned work is Phase 5,
the attendant controls. No live payment or traffic service is connected.
