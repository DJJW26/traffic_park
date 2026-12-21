#!/usr/bin/env bash
# No Compose commands, database URL, persistent mounts or published ports.
set -euo pipefail
umask 077
mkdir -p -m 700 -- "${GNUPGHOME:-$HOME/.gnupg}"

if [[ $# != 1 || $1 != /*.dump.gpg || ! -s $1 || ! -f $1 ]]; then
  echo "Usage: $0 /private/path/park-YYYYMMDD.dump.gpg" >&2
  exit 2
fi
options=(--no-options --no-symkey-cache)
if [[ -n ${PARK_BACKUP_PASSPHRASE_FILE:-} ]]; then
  key=$PARK_BACKUP_PASSPHRASE_FILE
  if [[ ! -f $key || -L $key || ! -O $key || ! $(stat -c %a "$key") =~ ^[46]00$ ]]; then
    echo "Use an owned 0400 or 0600 passphrase file." >&2
    exit 1
  fi
  options+=(--batch --pinentry-mode loopback --passphrase-file "$key")
fi

# Only the server inside this new container can use its Unix socket.
container=$(docker run --pull never --rm -d --network none --log-driver none \
  --tmpfs /var/lib/postgresql/data:rw,nosuid,nodev,noexec,mode=0700 \
  -e POSTGRES_HOST_AUTH_METHOD=trust -e POSTGRES_USER=park -e POSTGRES_DB=park \
  postgres:17-alpine -c listen_addresses=)
trap 'docker rm -fv "$container" >/dev/null' EXIT
trap 'exit 1' HUP INT TERM
run=(docker exec -i -u postgres "$container")
# Avoid connecting to the entrypoint's temporary initialization server.
for attempt in {1..60}; do
  if "${run[@]}" sh -c 'test "$(cat /proc/1/comm)" = postgres && pg_isready -q -U park -d park'; then
    break
  fi
  if [[ $attempt == 60 ]]; then
    echo "Isolated PostgreSQL failed to start." >&2
    exit 1
  fi
  sleep 1
done

# Wait for the final authentication tag before running any SQL. Leave the
# plaintext on the container's memory-backed filesystem only.
gpg "${options[@]}" --decrypt --output - "$1" |
  "${run[@]}" sh -c 'umask 077; cat > "$PGDATA/drill.dump"'
if ! "${run[@]}" sh -c 'pg_restore -U park -d park --no-owner --no-acl --single-transaction "$PGDATA/drill.dump"' 2>/dev/null; then
  echo "Restore failed. Check the archive, PostgreSQL version and available memory." >&2
  exit 1
fi

"${run[@]}" psql -X -q -v ON_ERROR_STOP=1 -U park -d park <<'SQL'
SELECT (SELECT count(*) FROM schema_migrations) AS migrations,
       (SELECT count(*) FROM users) AS accounts,
       (SELECT count(*) FROM spaces) AS spaces,
       count(*) FILTER (WHERE kind = 'reservation') AS reservations,
       count(*) FILTER (WHERE kind = 'closure') AS closures,
       count(*) FILTER (WHERE cancelled_at IS NOT NULL) AS cancelled
FROM allocations;

SELECT to_regclass('public.lot_staff') IS NOT NULL AS has_staff \gset
\if :has_staff
SELECT (SELECT count(*) FROM lot_staff) AS staff_assignments,
       (SELECT count(*) FROM audit_events) AS audit_events;
\endif
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM lots WHERE id = 'demo')
       OR NOT EXISTS (SELECT FROM spaces WHERE lot_id = 'demo')
       OR NOT EXISTS (SELECT FROM schema_migrations WHERE name = '002_bookings.sql')
       OR EXISTS (SELECT FROM sessions) THEN
        RAISE EXCEPTION 'Inventory, migration or session check failed';
    END IF;
    IF NOT EXISTS (
        SELECT FROM pg_constraint WHERE conrelid = 'allocations'::regclass
        AND conname = 'no_space_overlap' AND contype = 'x' AND convalidated
    ) OR EXISTS (
        SELECT FROM allocations a JOIN allocations b
          ON a.space = b.space AND a.id < b.id
         AND a.cancelled_at IS NULL AND b.cancelled_at IS NULL
         AND tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(b.starts_at, b.ends_at, '[)')
    ) THEN
        RAISE EXCEPTION 'Allocation overlap or missing exclusion constraint';
    END IF;
END $$;
SQL
echo "Restore drill passed. Compare counts with the snapshot date's lot records."
