# Park Smart Android pilot

**Run one supervised shift before opening the lot to more drivers.** CI uses
a disposable signing key and an emulator. The on-site test needs the release
owner, an authorized attendant and two invited drivers with separate phones.
Use a third Android device for the attendant. Run commands from the repository
root in Bash.

## Prepare the lot

1. Follow [server setup](../server/README.md) on the lot computer. Create a
   named attendant account with the operator's `create-staff` command. Check
   the host clock, UTC hours, price in USD and space numbers against the lot.
   The defaults are 20 spaces, 24 hours and $1 per hour. Offer only marked
   spaces the attendant can keep clear. Agree on payment at arrival, support
   contacts and how to handle overstays.
2. Restrict access to the pilot devices on private Wi-Fi. Give the lot's
   HTTPS reverse proxy a local DNS record and a matching certificate chain
   trusted by the release app. Forward to the host API on loopback (default
   `127.0.0.1:8787`, or use your configured `PARK_PORT`). Keep PostgreSQL
   internal and block inbound internet access. Keep the TLS key on the proxy,
   separate from the APK signing key. Never bypass certificate checks.
3. Replace the sample hostname below with the actual lot hostname. From the
   private network verify the health response. After installation verify
   sign-in on all three devices. A browser check alone cannot establish app trust.
4. Before upgrading and after the shift, follow the [encrypted backup and
   restore drill](../server/BACKUP.md). Record the verified archive and
   keep a second encrypted copy offline.

```bash
# Run once on the lot computer with a new attendant username.
docker compose run --rm migrate python -m server.admin create-staff attendant01
export PARK_API=https://parking.example.org
curl -fsS "$PARK_API/health"   # expect {"status":"ok"}
```

## Sign locally

Use the [Android toolchain](../README.md#run-on-android), Python 3 and
`ANDROID_HOME` or `ANDROID_SDK_ROOT` with Build Tools 36.0.0. On the owner's
trusted build computer, export the same `PARK_API`. It becomes part of the
APK and must contain no secrets.

Set the key location and alias for each build. For an existing release use
its original keystore and alias.

```bash
umask 077
export PARK_KEYSTORE="$HOME/.local/share/park-smart/release.p12"
export PARK_KEY_ALIAS=park-smart
```

**Generate a key only for the first release.** Enter the owner's certificate
details when prompted. For updates, restore a missing key from backup.

```bash
if [[ ! -e "$PARK_KEYSTORE" ]]; then
  mkdir -p "$(dirname "$PARK_KEYSTORE")"
  keytool -genkeypair -keystore "$PARK_KEYSTORE" -storetype PKCS12 \
    -alias "$PARK_KEY_ALIAS" -keyalg RSA -keysize 3072 -validity 10000
fi
```

Check the signer for every release. Record the signing certificate's
SHA-256 fingerprint independently. Store an encrypted offline key backup
and keep its password separately in the owner's password manager. Keep
keys outside Git and CI. Losing this key can prevent in-place updates.

Build from a clean, reviewed commit. The subshell discards the prompted
password on exit. This PKCS12 key uses the same password for both fields.

```bash
(
  set +x
  set -e
  keytool -list -v -keystore "$PARK_KEYSTORE" -alias "$PARK_KEY_ALIAS"
  IFS= read -r -s -p 'Keystore password: ' PARK_STORE_PASSWORD
  printf '\n'
  export PARK_STORE_PASSWORD PARK_KEY_PASSWORD="$PARK_STORE_PASSWORD"
  bash tool/build_release.sh
  git rev-parse HEAD
  sha256sum build/app/outputs/flutter-apk/app-release.apk
)
```

Stop on any failure. Compare the signer SHA-256 from `apksigner` against
the owner's recorded certificate fingerprint, ignoring case and colons.
Do not install if they differ.
The APK file hash is a separate value. Retain the signed APK and both
digests with the release record.

## Install on each authorized device

Enable USB debugging temporarily and authorize only the trusted computer.
Replace `DEVICE_SERIAL` with the selected serial. Inspect packages first.

```bash
adb devices -l
serial=DEVICE_SERIAL
adb -s "$serial" shell pm list packages | grep -E 'com\.example\.traffic_park|io\.github\.djjw26\.parksmart'
```

No matches is normal on a fresh device. The old `com.example.traffic_park`
has separate storage. Resolve pending confirmations and check **My bookings**
in the old app before switching. Sign out and sign in again on the new app.
A debug or CI install of `io.github.djjw26.parksmart` uses a different key.
On a signature mismatch stop and use a clean test device. Never clear data
or uninstall to force an update while a booking is unresolved.

```bash
adb -s "$serial" install -r build/app/outputs/flutter-apk/app-release.apk
adb -s "$serial" shell am start -W -n io.github.djjw26.parksmart/.MainActivity
```

Confirm the package opens, then revoke debugging authorization and disable
USB debugging. Test on lot Wi-Fi without a USB tunnel or cellular fallback.

## Shift acceptance

- [ ] Use distinct driver accounts and the attendant account. Verify only
  staff see **Manage lot**. Check text scaling, readable space statuses and
  navigation on both phones. Use live accounts throughout the test.
- [ ] Choose the same future space and two-hour interval on both phones.
  Confirm together. Expect one reference at twice the hourly rate and one
  conflict. Refresh **Roster**, using **Include future** when needed.
  Restart the winning app and match its reference in **My bookings**.
- [ ] Cancel before the start. Have the other driver reserve the freed
  interval. Interrupt that phone's network at confirmation and reconnect.
  If uncertain, use **Retry** or **Check and retry** with the same account.
  Verify exactly one active reference before proceeding.
- [ ] Confirm **Pause bookings** blocks new reservations while preserving
  the existing one. Resume, close an unused space for the test interval,
  verify it is unavailable, then reopen it. Check **Audit** for each action.
- [ ] During the booked interval verify the reference and physically inspect
  the space before **Check in**. Record payment separately. Use **Check out**
  only after departure. Early departure keeps the booked interval reserved.
  Reconcile every visit and remaining reservation against the lot.

## Stop and recover

For duplicates, unauthorized access, missing references or unsafe occupancy,
pause bookings under **Manage lot**. If unreachable, isolate the proxy and
stop admissions. Record manual events privately. Preserve the database volume,
take an encrypted snapshot if possible and resolve pending writes before retrying.

Use the last compatible API against intact data. For an Android regression
rebuild the last known good source with the same signing key and endpoint
and a higher build number in `pubspec.yaml`. Verify and install as above.
For database damage, use the [isolated recovery procedure](../server/BACKUP.md).
Keep only one writable lot. Resume after the failed checks pass and the
operator reconciles bookings, staff access and physical occupancy.

## Private shift log

Record UTC times, operator, site, commit, APK and
signer digests, device models, pass/fail per check, counts, exceptions,
backup and drill results, corrective actions and the operator's go/no-go
decision. Keep passwords, tokens and driver details out of this log.
