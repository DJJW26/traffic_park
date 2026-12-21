#!/usr/bin/env bash
# Preserve the owner password for existing PostgreSQL volumes.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
if [[ -L .env || ( -e .env && ! -f .env ) ]]; then
  echo 'Use a regular .env file in the repository root.' >&2
  exit 1
fi
touch .env
chmod 600 .env
for name in PARK_DB_PASSWORD PARK_API_PASSWORD; do
  if ! grep -qE "^[[:space:]]*(export[[:space:]]+)?$name[[:space:]]*=" .env; then
    password=$(openssl rand -hex 32)
    printf '\n%s=%s\n' "$name" "$password" >>.env
    echo "Added $name to .env"
  fi
done
