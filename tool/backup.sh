#!/usr/bin/env bash
# Run from the Compose project root. Only encrypted bytes reach the host file.
set -euo pipefail
umask 077
mkdir -p -m 700 -- "${GNUPGHOME:-$HOME/.gnupg}"

if [[ $# != 1 || $1 != /*.dump.gpg ]]; then
  echo "Usage: $0 /private/path/park-YYYYMMDD.dump.gpg" >&2
  exit 2
fi
target=$1
if [[ -e $target || -L $target ]]; then
  echo "Choose a new backup filename." >&2
  exit 1
fi

options=(--no-options --no-symkey-cache)
if [[ -n ${PARK_BACKUP_PASSPHRASE_FILE:-} ]]; then
  key=$PARK_BACKUP_PASSPHRASE_FILE
  if [[ ! -f $key || -L $key || ! -O $key || ! $(stat -c %a "$key") =~ ^[46]00$ ]] ||
     ! awk 'NR == 1 {exit (length < 16)} END {if (!NR) exit 1}' "$key"; then
    echo "Use an owned 0400 or 0600 passphrase file with at least 16 characters." >&2
    exit 1
  fi
  options+=(--batch --pinentry-mode loopback --passphrase-file "$key")
fi

partial=$(mktemp "$(dirname "$target")/.park-XXXXXXXX")
trap 'rm -f -- "$partial"' EXIT
trap 'exit 1' HUP INT TERM

docker compose exec -T db pg_dump -U park -d park --format=custom \
    --no-owner --no-acl --exclude-table-data=public.sessions |
  gpg "${options[@]}" --symmetric --cipher-algo AES256 --force-aead \
    --aead-algo OCB --s2k-count 65011712 --compress-algo none --output - > "$partial"
# Publish only after the whole pipeline succeeds, without replacing an older copy.
ln -T -- "$partial" "$target"
echo "Encrypted snapshot saved. Run tool/restore_drill.sh before relying on it."
