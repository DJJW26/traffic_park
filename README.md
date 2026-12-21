# Park Smart

## Try it on Android without Android Studio

Sign in to GitHub and open the latest successful [main build](https://github.com/DJJW26/traffic_park/actions/workflows/android.yml?query=branch%3Amain).
Under **Artifacts**, download **app-debug.apk** within 30 days. Install it on
a test phone and tap **Explore demo** to try the screens offline. If Android
asks for permission to install from your browser, turn it off again afterward.

For live bookings with this APK, start the [local server](server/README.md)
on port 8787. Install Android SDK Platform Tools on that computer, connect
the phone by USB, enable USB debugging and authorize the computer. Run
`adb reverse tcp:8787 tcp:8787` and keep USB connected while using the app.
Disable debugging afterward. Use test accounts only. Signing keys can differ
between builds. Resolve pending bookings before removing any older install.

## Build from source

Run the [local API and PostgreSQL](server/README.md) first. Open the app
on Android, create a local account, select a time and space, check the
server quote and confirm. The reference is saved at the lot. The default
demo lot uses UTC and USD, with payment handled by the attendant.

The Android debug build connects to the emulator host at
`http://10.0.2.2:8787`. For a phone attached by USB run
`adb reverse tcp:8787 tcp:8787` followed by
`flutter run --dart-define=PARK_API=http://127.0.0.1:8787`.
For two phones on private Wi-Fi, use
`flutter run --dart-define=PARK_API=https://lot.example.lan` with your
on-site HTTPS endpoint and a trusted certificate. HTTP is restricted to
loopback and the emulator bridge in debug mode. Set PARK_API at build time
for release. Keep passwords, host keys and database URLs out of the app.

**Explore demo** opens the offline estimate and sample traffic schedule.
It never creates real reservations. On-device session tokens are held in
secure storage. No external login, map or payment provider is required.

## Manage the lot

Create a named attendant using the [operator commands](server/README.md).
Sign in and open **Manage lot** to search today's roster by space or booking
reference. Use **Include future** for upcoming days. Verify the physical
space before checking a vehicle in. An overdue occupant blocks a second
check-in. Record departures and no-shows without releasing the remaining
reservation time.

Use **Closures** to schedule maintenance or reopen a space. The server rejects
overlaps with active reservations. Pause new bookings during an incident.
The **Audit** view shows the latest 100 staff actions. Never enter credentials
or personal information in a reason field.

## Check or cancel a booking

Open **My bookings** for upcoming, current, past and cancelled stays. An
upcoming booking can be cancelled until the server's start time. Confirm
cancellation to release the space. Refresh after a connection failure to
see whether the cancellation reached the server.

If a confirmation is interrupted, use **Retry** on the review screen or
**Check and retry** on the home screen after restarting. Sign back in to
the same account and lot. Park Smart looks up the original request first
and reuses its ID if a retry is needed. Losing the app's secure storage
also loses pending request IDs. Check history before booking again on a
different device.

## Run on Android

Use Flutter **3.38.9** stable (see `.flutter-version`, includes Dart 3.10),
JDK **17** and an Android SDK with platform **36**, Build Tools **36.0.0** and
NDK **28.2.13676358**. Install the Android command-line tools, accept the
licenses with `flutter doctor --android-licenses` and start an Android emulator
or connect a device. Gradle 8.14, Android Gradle Plugin 8.11.1 and Kotlin 2.2.20
are configured in `android/`.

```sh
flutter doctor -v
flutter pub get --enforce-lockfile
flutter devices
flutter run
```

Run from the repository root. If multiple devices are available, choose Android
with `flutter run -d DEVICE_ID`. If Flutter selects a newer bundled Java, use
`flutter config --jdk-dir /path/to/jdk-17`. Let Flutter generate the ignored
Gradle launcher and local SDK settings on the first build.

Initial setup downloads SDK components and packages. Once provisioned,
booking requires only the lot network. Explore demo works in airplane mode.

## Check a clean checkout

```sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Find the debug APK in `build/app/outputs/flutter-apk/app-debug.apk`. This is
a development build. The [signed pilot runbook](docs/PILOT.md) covers the
owner's local signing key, private HTTPS endpoint, installation, supervised
shift, and rollback. Release builds require a separate signing key.
See [recovery notes](PROGRESS.md) for the current branch and checkpoints.

For the device smoke test, start one unlocked Android emulator (API 34,
Pixel 6 profile, English), put `adb` on PATH and run
`python3 tool/android_smoke.py` with Python 3.9 or newer. It installs the
debug APK and uses Android accessibility labels to visit sign-in and the four demo screens.
GitHub Actions only runs build checks. No app service or parking data is hosted.

### Manual offline check

1. Enable airplane mode. From sign-in, tap **Explore demo** and **Choose a space**.
2. Pick **Space 7**. The estimate starts at **$1.00**. Add two hours and check
   **$3.00**. The duration should stop at one and eight hours.
3. Go back twice. Open **Traffic guide** and check that the schedule is labeled
   as sample data. Back returns to the demo lot.
