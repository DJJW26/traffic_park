# How Park Smart works

Two phones can see Space 7 as available at the same time. Both can even
receive a $2 quote. The guarantee that only one driver gets the space
comes from a PostgreSQL constraint shared by reservations and maintenance
closures. The [two-driver exercise](USAGE.md#test-a-booking-conflict)
demonstrates that guarantee.

[Components](#components) · [Request flow](#one-reservation) ·
[Concurrency](#three-ways-requests-can-collide) · [Occupancy](#parking-time-and-physical-occupancy) ·
[Security](#accounts-and-access) · [Operations](#startup-and-recovery) · [Tests](#verification)

## Components

```mermaid
flowchart TD
    UI["Flutter screens"] --> Demo["Bundled demo and estimates"]
    UI --> Client["ParkClient"]
    Client --> Store["Android secure storage"]
    subgraph Host["Lot computer"]
        Proxy["Lot reverse proxy"] --> API
        API["Uvicorn and FastAPI"] -->|Psycopg| DB[("PostgreSQL 17")]
        Setup["One-time migration service"] --> DB
        DB -->|pg_dump and GnuPG| Archive["Encrypted snapshot"]
    end
    Client -->|USB forwarding| API
    Client -->|Private Wi-Fi over HTTPS| Proxy
```

The two network paths are alternatives. The downloaded test APK uses USB.
A build configured for the lot's HTTPS address needs a reverse proxy that
the operator supplies. Compose publishes the API on the host's loopback
interface and keeps PostgreSQL on its internal network. The proxy belongs
on the lot host when forwarding to that loopback address.

| Component | Responsibility | Start reading |
| --- | --- | --- |
| Flutter and Dart | Restore a session, select the signed-in or demo screens, display server responses | [App entry](../lib/main.dart), [screens](../lib/pages/) |
| ParkClient | Send JSON over HTTP, attach the session token, recover interrupted writes | [Client](../lib/client.dart) |
| Uvicorn, FastAPI and Pydantic | Serve requests, validate inputs and inject the current user and connection | [API entry](../server/main.py), [authentication](../server/auth.py) |
| Python and Psycopg | Calculate quotes, coordinate writes and apply staff permissions within transactions | [Bookings](../server/bookings.py), [staff](../server/staff.py) |
| PostgreSQL | Persist accounts, prices, bookings and audit records. Enforce overlap and occupancy rules | [SQL migrations](../server/migrations/) |
| Docker Compose | Start the database, provision credentials and launch the API | [Service definitions](../compose.yaml) |

The demo uses [bundled lot data](../lib/util/demo_lot.dart). The signed-in
screens use the server. There is no background sync between them. The
phone stores a session token and pending request details in secure storage.
The shared reservation history lives in PostgreSQL.

## One reservation

Suppose a driver chooses Space 7 tomorrow from 10:00 to 12:00 UTC.
The [reservation screen](../lib/pages/reserve.dart) uses the server clock
and lot settings to offer valid start times. Each step below can happen
seconds or minutes after the last one.

```mermaid
sequenceDiagram
    participant Phone as Driver app
    participant API as FastAPI
    participant DB as PostgreSQL
    Phone->>API: GET /lot and GET /availability
    API->>DB: Read settings and overlapping allocations
    API-->>Phone: Space 7 available
    Phone->>API: POST /quote
    API-->>Phone: 200 cents and rate version
    Phone->>Phone: Save pending request with a UUID
    Phone->>API: POST /reservations
    API->>DB: Lock request key and look up earlier result
    alt Saved request with matching inputs
        DB-->>API: Existing reservation
    else New request
        API->>DB: Recheck lot, space, time and price
        API->>DB: Insert allocation if valid
    end
    API-->>Phone: Saved reference or rejection
```

1. **Availability.** The API checks the entire requested interval and returns
   space numbers and statuses. It keeps other drivers' identities private.
2. **Quote.** The server calculates `hourly_cents × hours`. At the seeded
   rate, `100 × 2 = 200` cents. The quote transaction ends without holding
   a space while the driver reviews the screen.
3. **Confirmation.** The phone sends the space, start, duration, rate
   version and request key. The API derives ownership from the session.
   It locks the lot row for shared reading and the selected space for
   update during revalidation. Changing the hourly rate advances the rate
   version. A stale quote returns `price_changed` for another review.
4. **Receipt.** The database stores the rate and total with the reservation.
   The connection dependency completes the transaction before FastAPI
   sends the response. Later price changes leave the original amount intact.
   The attendant collects payment separately.

## Three ways requests can collide

### Different drivers want the same time

The [booking migration](../server/migrations/002_bookings.sql) uses
`btree_gist` to combine equality on the space number with overlap on
timestamp ranges. The `allocations` table enforces this rule.

```sql
CONSTRAINT no_space_overlap EXCLUDE USING gist (
    space WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&
) WHERE (cancelled_at IS NULL)
```

The opening bracket includes the start. The closing parenthesis excludes
the end. With Space 7 reserved from 10:00 to 12:00, these are the results
assuming no other allocations.

| New request | Result | Reason |
| --- | --- | --- |
| Space 7, 11:30–12:30 | Conflict | The intervals share 30 minutes. |
| Space 7, 12:00–13:00 | Allowed | The first interval has ended. |
| Space 8, 10:00–12:00 | Allowed | The space number differs. |
| Maintenance on Space 7, 09:30–10:30 | Conflict | Closures use the same table and constraint. |

Cancelling before the start sets `cancelled_at`. The row stays in history
and drops out of the overlap check. Reopening a closure works the same way.

### One phone submits twice

A lost HTTP response can leave a committed booking on the server. Before
the first submission, the client saves a UUID with the pending selection
under the server and account. On recovery it calls
`GET /reservations/by-key/{key}`. If the booking is missing, it resends
the same request with the same UUID.

The first submission may still be running when that lookup returns 404.
A transaction-scoped advisory lock serializes submissions for the same
driver and key. The second transaction checks the saved result after it
gets the lock. Matching input returns the original record. Different input
returns `key_reused`. A unique constraint on `(driver_id, request_key)`
also protects the database. A cancelled record stays cancelled on replay.

### An attendant closes a space during checkout

A closure takes the same space lock as confirmation. Whichever write
commits first prevents an overlapping allocation. A lot-wide pause instead
changes the lot row, which confirmation also locks. A pause stops new
reservations and preserves existing references. Recovering an already saved
request still works during a pause.

## Parking time and physical occupancy

The [staff migration](../server/migrations/003_staff.sql) tracks physical
visits separately from the time a driver purchased. The roster derives
status from the server clock and the visit timestamps.

| Current state | Staff action | Result |
| --- | --- | --- |
| Arrival due | Check in | Present |
| Present or overdue | Check out | Departed |
| Arrival due or missed arrival | Record no-show | No-show |

An early departure at 11:00 leaves the 10:00–12:00 interval reserved.
Conversely, a vehicle still present at 12:05 can block the next **check-in**
even if the next reservation is valid. A partial unique index permits only
one checked-in vehicle without a departure per space. Staff must inspect
the physical space. The app has no vehicle sensor.

Staff changes and their audit events share a transaction. If either write
fails, both roll back. The app displays the latest 100 events.

## Accounts and access

- [Registration and login](../server/auth.py) use Argon2id password hashes.
  The phone receives a bearer token. The database keeps its SHA-256 digest
  and expiry. Sessions last seven days unless revoked earlier.
- Drivers can read and cancel their own bookings. [Staff routes](../server/staff.py)
  check both the account role and a row in `lot_staff` for the lot.
  [Operator commands](../server/admin.py) create staff and reset passwords.
  Resetting a password revokes that account's sessions.
- Registration and sign-in share a 60-attempt window per client address
  per minute. New reservations have a separate 60-attempt window per
  account per minute. Replays of saved requests are checked first.
  These counters live in one API process and reset on restart.
- The server currently supports a single lot, UTC scheduling and USD
  pricing. PostgreSQL provides the shared state and locking. The stack
  requires no Redis service or hosted identity provider.

## Startup and recovery

Compose waits for PostgreSQL to become healthy. The migration service
runs [numbered SQL files](../server/migrate.py) and [sets up the restricted
API role](../server/provision.py). Applied migration checksums are recorded
in `schema_migrations`. Add a new file for a schema change. Editing an
applied file causes startup to fail.

The API uses `park_api` for normal requests. The owner credentials stay
with database administration and migration tasks. `GET /health` checks
that the API can read the seeded lot. Test it from the phone as well as
the host to check the network path.

The named Compose volume survives ordinary shutdown. A disk failure can
still destroy it. The [backup procedure](../server/BACKUP.md) encrypts a
PostgreSQL dump and verifies it in isolation. It omits active sessions,
so everyone signs in again after a restore.

## Verification

| Check | What it exercises |
| --- | --- |
| [Flutter tests](../test/) | Demo navigation, driver and staff screens, cancellation and account isolation |
| [PostgreSQL tests](../server/tests/) | Concurrent writes, permissions, price changes, closures and visit transitions |
| [Two Flutter clients](../tool/two_drivers_test.dart) | Competing requests and lost responses before and after a commit over real HTTP |
| [Android workflow](../.github/workflows/android.yml) | Debug and signed release builds, emulator navigation and test APK upload |

Run `flutter test` from the repository root after fetching dependencies.
For database and HTTP tests, follow the [disposable database setup](../server/README.md#integration-tests)
before running `bash tool/check_reservations.sh`. The tests write synthetic
records. Keep them separate from the working lot.

The emulator checks use the demo screens. For device storage, live Wi-Fi,
owner signing and physical reconciliation, follow the [pilot checklist](PILOT.md#shift-acceptance).
