# Local backup and recovery

Run from the project root on Linux with Bash, Docker Compose v2 and GnuPG
2.4 with OCB support. Check `docker context show` and `docker compose ps` first.
Use the local lot host and the correct Compose project. The restore drill
requires the locally cached `postgres:17-alpine` image. It never pulls images.

## Save a snapshot

Take a snapshot at the end of each shift and before upgrades. Choose a
private folder outside the checkout on a filesystem supporting Unix permissions
and hard links. Keep a second encrypted copy on separate offline media.
Store the passphrase separately in an operator-controlled password manager.
Losing the passphrase makes the backup unusable.

```bash
umask 077
dir="$HOME/park-backups"
mkdir -p "$dir"
archive="$dir/park-$(date -u +%Y%m%dT%H%M%SZ).dump.gpg"
bash tool/backup.sh "$archive"
bash tool/restore_drill.sh "$archive"
```

Enter the same long, unique passphrase at the GnuPG prompts. For unattended
runs, set `PARK_BACKUP_PASSPHRASE_FILE` to an absolute path to an owned
0400 or 0600 file outside Git and the backup media. Both scripts read the
first line. Use a high-entropy secret of at least 16 characters. Keep it
stable across runs. Never pass the secret itself on the command line or log it.

The snapshot includes accounts, password hashes, parking data, staff records,
audit history and migrations present at dump time. It omits session rows so
everyone signs in again after recovery. Keep the corresponding Git revision,
private deployment settings and signing keys separately. The dump streams
straight into AES-256 OCB encryption. The script refuses to replace any
existing file. A nonzero exit requires investigation before rotating older copies.

## Verify recovery

The drill starts a disposable PostgreSQL instance on a memory-backed
filesystem without network access, host mounts or published ports. Provide
enough free memory for both the archive and database. Use encrypted swap
or disable swap on sensitive hosts. The script authenticates the archive
before restoring it in one transaction and removes the container on exit.
Use only archives from the lot, as PostgreSQL dumps can contain executable SQL.

Record the time, code revision, counts and outcome in the shift log. Compare
counts to the lot records **as of the snapshot**, allowing for later writes.
A successful drill requires valid inventory, the booking migration, zero
restored sessions, a working exclusion constraint and no overlapping active
allocations, including closures. Rerun the drill on the offline copy before
relying on it. To rehearse failure, run the drill with a different passphrase.
Expect a nonzero exit and no success message.

## Recover after an outage

1. Pause new bookings and stop the original API. Preserve the old database
   volume. If readable, take a final encrypted copy. Record any bookings,
   closures, check-ins, cancellations and password or staff changes made
   after the selected snapshot.
2. Use a **fresh isolated replacement host**, the matching checkout, a new
   private `.env` as described in [server setup](README.md), and a trusted
   copy of the archive. Keep driver traffic disconnected. Repeat the drill.
3. Build the local services with `docker compose build api`. Start only the replacement database. From the project root, set `archive`
   to the verified file and run the following in Bash. GnuPG will prompt
   for the passphrase. Stop if any check fails.

```bash
(
  set -euo pipefail
  docker compose up -d --wait db
  empty=$(docker compose exec -T db psql -XAt -U park -d park -c \
    "SELECT count(*) FROM pg_tables WHERE schemaname = 'public'")
  [[ "$empty" == 0 ]] || { echo 'Replacement database must be empty.' >&2; exit 1; }
  gpg --no-options --no-symkey-cache --decrypt --output - "$archive" |
    docker compose exec -T db pg_restore -U park -d park \
      --single-transaction --no-owner --no-acl
  docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U park -d park -c \
    "UPDATE lots SET paused = true; SELECT count(*) FROM allocations;"
)
```

4. Keep the replacement isolated. The dump omits database roles and grants.
   After the restore, run `docker compose run --rm migrate` to provision
   the restricted `park_api` role from the new settings. Never run migrations
   before loading the dump into the empty database. Start the API as in
   [server setup](README.md), check migrations and the roster, then
   reconcile the shift log against physical occupancy. Reset
   credentials changed since the snapshot and review staff access. Confirm
   accounts, prices, references and future bookings. Only after reconciliation
   should the operator switch clients to the replacement and resume bookings.
5. If validation fails, keep the replacement offline. Return to the old
   host and matching API revision only if its data is intact. Otherwise try
   an earlier verified copy on another fresh database. Once new writes have
   been accepted, pause again and reconcile them before any rollback.
   Never run both lots as writable or remove the original volume during recovery.
