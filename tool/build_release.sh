#!/usr/bin/env bash
# The Android signing configuration reads secrets from the environment.
set +x
set -euo pipefail
cd "$(dirname "$0")/.."

python3 - <<'PY'
import os
from pathlib import Path
from urllib.parse import urlsplit

required = ("PARK_API", "PARK_KEYSTORE", "PARK_KEY_ALIAS", "PARK_STORE_PASSWORD", "PARK_KEY_PASSWORD")
missing = [name for name in required if not os.environ.get(name, "").strip()]
if missing:
    raise SystemExit("Missing environment variables: " + ", ".join(missing))

key = Path(os.environ["PARK_KEYSTORE"])
if not key.is_absolute() or not key.is_file() or not os.access(key, os.R_OK):
    raise SystemExit("PARK_KEYSTORE must be the absolute path of a readable keystore.")
if Path.cwd() in key.resolve().parents:
    raise SystemExit("Keep the release keystore outside the project directory.")

api = os.environ["PARK_API"]
try:
    url = urlsplit(api)
    valid = (
        api.startswith("https://") and url.hostname and url.port != 0
        and url.username is None and not url.netloc.endswith(":")
        and not any(c in api for c in "?#\\")
        and all(c.isprintable() and not c.isspace() for c in api)
    )
except ValueError:
    valid = False
if not valid:
    raise SystemExit("PARK_API must be an HTTPS base URL without credentials, query or fragment.")
PY

sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
signer="$sdk/build-tools/36.0.0/apksigner"
if [[ -z "$sdk" || ! -x "$signer" ]]; then
    echo "Set ANDROID_HOME or ANDROID_SDK_ROOT and install Android build-tools 36.0.0." >&2
    exit 1
fi

flutter pub get --enforce-lockfile
flutter build apk --release --no-pub --dart-define="PARK_API=${PARK_API%/}"
"$signer" verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk
