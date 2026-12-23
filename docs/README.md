# Park Smart documentation

| Question | Where to start |
| --- | --- |
| What can I try with just the APK? | [Offline demo](USAGE.md#try-the-demo) |
| Why can't I create an account on my phone? | [Connect a phone](USAGE.md#connect-a-phone) |
| How do I book, cancel or recover a reservation? | [Driver walkthrough](USAGE.md#reserve-space-7) |
| How do I run a shift? | [Attendant walkthrough](USAGE.md#run-a-shift) |
| How can I test two drivers competing for one space? | [Two-driver exercise](USAGE.md#test-a-booking-conflict) |
| What runs on the phone and the lot computer? | [Architecture and source map](ARCHITECTURE.md) |
| How does the database prevent double bookings? | [Three ways requests can collide](ARCHITECTURE.md#three-ways-requests-can-collide) |
| How do I build the Android app? | [Toolchain and build commands](../README.md#run-on-android) |
| How do I set up the server, manage accounts or run integration tests? | [Server guide](../server/README.md) |
| How do I restore a damaged database? | [Encrypted backups and recovery](../server/BACKUP.md) |
| How do I sign a build and test it on private Wi-Fi? | [Android pilot](PILOT.md) |

The walkthroughs use the default 20-space lot. For an existing installation,
keep its Compose project, database volume and credentials together. Cloning
the repository onto another computer gives you the code without the lot's records.
