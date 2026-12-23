# Park Smart

Park Smart is an Android app for reserving parking spaces at a single lot.
Drivers choose a time and space, review the price and pay the attendant on
arrival. Staff can check vehicles in and out, record no-shows, close spaces
for maintenance and pause new bookings.

**Only Explore demo works offline.** Creating an account, signing in and
booking a space require the lot's FastAPI server and PostgreSQL database.
Both run on a local computer. The APK does not include a server.

[Usage guide](docs/USAGE.md) · [Architecture](docs/ARCHITECTURE.md) · [All documentation](docs/README.md)

## Install the Android test app

1. Sign in to GitHub and open the latest successful [Android build on main](https://github.com/DJJW26/traffic_park/actions/workflows/android.yml?query=branch%3Amain+is%3Asuccess).
2. Under **Artifacts**, download **app-debug.apk**. Each build is available for 30 days.
3. Install the APK on a test phone. If you allow installs from your browser, turn that permission off afterward.
4. Tap **Explore demo** to try the parking grid, price estimate and sample traffic guide. No account or Android Studio is required.

Use test accounts with debug builds. Signing keys may change between builds.
Check **My bookings** and resolve any pending confirmations before removing an older installation.

## Connect the downloaded APK

The downloaded APK connects to `127.0.0.1:8787` on the phone. Wi-Fi alone
won't connect this build to your computer. Use USB port forwarding.

On the computer, install Docker with Compose, Bash, OpenSSL and
[Android Platform Tools](https://developer.android.com/tools/releases/platform-tools).
For a fresh installation, run these commands in Bash. For an existing lot,
follow the [upgrade and backup instructions](server/README.md) first.

```sh
git clone https://github.com/DJJW26/traffic_park.git
cd traffic_park
bash tool/init_env.sh
docker compose build api
docker compose up -d --wait
curl -fsS http://127.0.0.1:8787/health
```

Expect `{"status":"ok"}`. Enable USB debugging on the phone, connect it
by USB and approve the computer. With one phone attached, run the following commands.

```sh
adb devices
adb reverse tcp:8787 tcp:8787
```

Keep the cable connected. Open the app and tap **Create an account**.
Choose a username of 3–32 letters, digits, dots, underscores or hyphens
and a password of 8–128 characters. Disable USB debugging when finished.

### If sign-in or registration fails

- Open `http://127.0.0.1:8787/health` in the phone's browser. If it works only on the computer, check that `adb devices` shows `device` and repeat the forwarding command after reconnecting.
- If the health check fails on the computer, run `docker compose ps` and `docker compose logs migrate api` from the repository root.
- If the server responds, use an account created on that server. The [operator guide](server/README.md) covers password resets and staff accounts.

## Book and manage spaces

The default lot has 20 spaces at USD 1 per hour. Times are in UTC.
Select a start time and duration, choose an available space and confirm
the quote. Show the booking reference to the attendant on arrival.

- **My bookings** lists current and past reservations. Cancel before the start time to release a space.
- **Check and retry** recovers an interrupted confirmation. Sign in to the same account and use this option before making another booking.
- **Manage lot** lets assigned staff search the roster by reference or space, record visits and review the audit log. Verify the space is empty before admitting a vehicle. Early departure leaves the reserved interval in place.

## Run on Android

To build from source, use Flutter 3.38.9, JDK 17, Android SDK 36,
Build Tools 36.0.0 and NDK 28.2.13676358. Start the local server first.
The default Flutter debug build uses the emulator host at `10.0.2.2:8787`.

```sh
flutter doctor -v
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

For a USB phone, set up forwarding as above and run
`flutter run --dart-define=PARK_API=http://127.0.0.1:8787`.
For private Wi-Fi, build with `--dart-define=PARK_API=https://lot.example.lan`,
replacing the example with the lot's trusted HTTPS endpoint.

## Operations

- [Server setup, account management and integration tests](server/README.md)
- [Encrypted backups and recovery](server/BACKUP.md)
- [Android signing, installation and on-site testing](docs/PILOT.md)
