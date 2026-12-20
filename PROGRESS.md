# Park Smart recovery notes

Branch `phases-2-4/local-reservations` builds on Phase 1 (`81d7901`, PR #1).
Keep this branch until the work is integrated. To recover on another machine,
clone the branch, check `git log -5 --oneline` and read this file and README.md.

1. Implemented and verified with 7 PostgreSQL integration tests — local FastAPI, PostgreSQL, local login, reservation exclusion,
   idempotent retries and server tests. Use one on-site host and no cloud services.
2. Implemented and tested with two Flutter clients on a real local database — connect Flutter sign-in, scheduling, space selection, quote and confirmation.
3. Implemented, checking restart and network failure cases — My bookings, cancellation, refresh and safe recovery after lost responses.

Each phase is checkpointed in its own commits. Keep app data on local devices
and the lot network. GitHub Actions is only for builds and tests with sample data.
