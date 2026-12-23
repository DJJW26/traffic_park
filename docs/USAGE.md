# Using Park Smart

A driver can preview a price on the phone alone. A confirmed reservation
has a reference that the attendant can look up on the lot computer's server.
This guide takes you through both paths using Space 7.

[Demo](#try-the-demo) · [Connection](#connect-a-phone) · [Booking](#reserve-space-7) ·
[Recovery](#recover-an-interrupted-confirmation) · [Staff](#run-a-shift) ·
[Two-driver test](#test-a-booking-conflict)

## Try the demo

[Install the test APK](../README.md#install-the-android-test-app) and tap
**Explore demo** on the sign-in screen. Select **Choose a space**, then
**Space 7**. The initial one-hour estimate is $1. Add two hours and check
that the total reaches $3. Return to the home screen and open the traffic
guide to see the sample schedule.

You can repeat this in airplane mode. The demo never contacts the lot, so
Space 7 stays available to other people. Return to sign-in for a real booking.

## Connect a phone

For the downloaded APK you need a computer running the [local server](../server/README.md)
and [Android Platform Tools](https://developer.android.com/tools/releases/platform-tools).
You can skip Android Studio and Flutter. Use a test account for this build.

| How you run the app | Where the app looks for the server |
| --- | --- |
| Downloaded debug APK | `127.0.0.1:8787` on the phone, forwarded over USB |
| Default `flutter run` on the Android emulator | `10.0.2.2:8787` on the emulator host |
| Private Wi-Fi build | The trusted HTTPS address set with [PARK_API](PILOT.md#prepare-the-lot) at build time |

The sign-in screen mentions Wi-Fi. For the downloaded APK, joining the
same network alone won't work. The phone treats `127.0.0.1` as its own
address. USB forwarding sends requests on that port to the computer.

1. Follow [first-time setup](../README.md#connect-the-downloaded-apk).
   Open `http://127.0.0.1:8787/health` on the computer. Expect `{"status":"ok"}`.
2. Connect one phone with a data cable. Enable USB debugging and accept the
   authorization prompt on the phone. Run these commands on the computer.

   ```sh
   adb devices
   adb reverse tcp:8787 tcp:8787
   adb reverse --list
   ```

3. Open the same health URL in the phone's browser. Once it returns
   `{"status":"ok"}`, return to Park Smart and tap **Create an account**.
   Use 3–32 letters (A–Z or a–z), digits, dots, underscores or hyphens for
   the username and 8–128 characters for the password.
4. Leave the cable connected during the test. When finished, disable USB debugging.

If the host uses a custom port such as 9000, use
`adb reverse tcp:8787 tcp:9000`. The first port belongs to the phone.

| Symptom | Next check |
| --- | --- |
| Health fails on the computer | From the repo root run `docker compose ps` and `docker compose logs migrate api`. Wait for migration to finish and the API to become healthy. |
| Only the phone fails | Check that `adb devices` shows `device`. Unlock the phone, approve the computer and reapply forwarding after reconnecting. |
| Health works but sign-in fails | Check that this is the original lot computer and account. A [local password reset](../server/README.md) signs that user out on every device. |
| Too many attempts | Wait a minute before retrying. Reuse the original request for a pending booking. |

## Reserve Space 7

Use a test lot with Space 7 free tomorrow. All times are UTC.

1. Tap **Reserve a space**. Choose tomorrow's date, **10:00** and **2 hours**.
2. Tap **Refresh availability**, then select **Space 7**. Check the date,
   end time (12:00 UTC) and total ($2 at the default rate).
3. Tap **Confirm reservation**. Wait for **Reservation confirmed** and
   save the reference. A quote alone gives no priority over another driver.
4. Tap **Done** and open **My bookings**. Find the same reference under
   **Upcoming**. At the lot, show it to the attendant and pay on arrival.

The server accepts starts on the hour or half hour within the next seven
days. Stays last 1–8 whole hours and must finish within that day's operating
hours. If a late start disappears when you increase the duration, choose an
earlier start or a shorter stay.

To cancel before 10:00 UTC, open **My bookings**, find the reservation,
tap **Cancel booking** and then **Confirm cancellation**. Check the
**Cancelled** list. The space can now be booked again. Once a stay starts,
contact the attendant for help.

## Recover an interrupted confirmation

If the connection drops after you tap confirm, the server may have saved
the booking before the phone lost the response.

1. Reconnect to the same server and use the same account.
2. Tap **Retry** on the review screen or **Check and retry** on the home
   screen after restarting. The app checks the original request first.
3. Match the resulting reference in **My bookings**. If you changed phones
   or cleared app storage, check history before making another request.
   The new installation won't have the old pending request ID.

## Run a shift

On the lot computer, create a separate staff account from the repository root.
The command prompts for a password. Choose a new username.

```sh
docker compose run --rm migrate python -m server.admin create-staff attendant01
```

Sign in with that account and open **Manage lot**.

| Task | Action | What to verify |
| --- | --- | --- |
| Find tomorrow's booking | In **Roster**, turn on **Include future** and search by reference or space. | Match Space 7, the interval and the driver's reference. |
| Admit a vehicle | When the arrival is due, inspect the space and select **Check in**. | An overdue vehicle blocks a second check-in. Resolve it before admitting anyone. |
| Record a departure | Confirm the vehicle has left, then tap **Check out**. | Early departure keeps the original time reserved. |
| Record a missed visit | Follow the lot's grace policy before choosing **No-show**. | The booked interval remains protected. |
| Block a space | Under **Closures**, choose **Close a space**, set the interval and enter a reason. | A conflicting reservation prevents the closure. Use **Reopen** when maintenance ends. |
| Stop new bookings | Choose **Pause bookings** and give a reason. | Existing references remain valid. Choose **Resume bookings** when safe. |

**Audit** lists the latest 100 staff actions. Keep passwords and personal
details out of reasons. Check the roster before repeating a staff action
after a lost connection.

## Test a booking conflict

Use two test accounts on separate devices connected to the same test server.
For USB, use `adb -s SERIAL reverse tcp:8787 tcp:8787` once per device,
substituting each serial from `adb devices`.

1. Pick a free interval, such as tomorrow from 10:00 to 12:00 UTC. Have both drivers review Space 7 for that interval.
2. Confirm on both phones. Expect one reference and one conflict. Refresh
   the other phone and verify the space is unavailable.
3. Try 12:00 to 13:00. If there are no other bookings or closures, this
   adjacent interval should be available.
4. Cancel the winning booking before it starts. Refresh the original interval
   on the other phone. Space 7 should be available again.

See [how PostgreSQL handles the race](ARCHITECTURE.md#three-ways-requests-can-collide)
or run the [automated two-client tests](../server/README.md#integration-tests).
