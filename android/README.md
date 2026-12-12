# Block The Junk for Android

Free, open source (MPL-2.0), privacy-first spam call blocker and junk reporter by SiteKings. This is the Android version of the iPhone app in the repository root. It uses the same community API (`docs/API.md`), the same number rules and the same backup format.

- Package: `net.sitekings.blockthejunk`
- Min SDK 29 (Android 10), target and compile SDK 36
- Kotlin, Jetpack Compose (Material 3). Dependencies: AndroidX, Compose, WorkManager and coroutines only. No analytics, ads, Firebase or Play Services.

## What it does

- **Call screening.** Registers as the device's call screening app (`CallScreeningService`, `ROLE_CALL_SCREENING`). Each incoming call is judged on the phone from lists saved on the phone. No network call happens at ring time. The decision order is:
  1. Always Allow (wins over everything)
  2. numbers you blocked, then numbers you reported as calls
  3. community-confirmed numbers (opt in, off by default)
  4. blocked ranges (`+1` area code plus exchange, up to 10, never toll-free, never N11)
  5. hidden numbers (opt in)
  6. suspected spam: a notification only, or silenced if you opt in

  Emergency numbers and anything shorter than 10 digits are never blocked. Any error means the call rings. The service answers first and writes history and notifications afterwards, well inside the system's five seconds.
- **Screened-call history.** Only calls this app acted on, kept on the device, capped at 200, clearable, can be turned off.
- **Report junk.** Type or paste a call, text or email, or share text to the app from any app (`text/plain` share target). The receipt records personal protection, community sharing and agency or carrier filing. Notes stay on the phone. Entries that were shared or filed are hidden, the rest deleted, like iOS.
- **File complaints.** FCC, FTC, state attorney general, 7726 and APWG, through the official sites in the browser (the complaint is copied to the clipboard), an SMS intent to 7726 and a mail intent. Opening a form never counts as filed. Only the user can record "I filed it".
- **Community sharing and usage statistics** are off by default. The random UUID v4 install ID is created on demand for community submissions, optional online checks or opt-in telemetry. Deleting what was shared forgets the ID. Reports that cannot be sent wait in an encrypted retry queue (WorkManager retries). Earlier private reports can be reviewed and shared one at a time after opting in. Turning sharing off cancels the queue.
- **Check a number** uses the same local rules as incoming call screening and offers Always Allow and personal block controls. An exact match in the published community directory is available after an explicit disclosure and confirmation.
- **Lists refresh** every 6 hours with WorkManager: community blocklist (only if enabled, only lists tagged `policy: "confirmed"`) and suspected-spam labels (respecting their expiry).
- **Check a text.** The iOS Message Filter classifier ported as a tool. Android only lets the default SMS app filter texts, so the app does not filter texts and never claims to.
- **Export CSV** (formula injection neutralised) and **JSON backup and restore** in the same format as the iOS `ListBackup`, without the profile.
- **Setup wizard** (welcome, protection role, where reports go, review) and the "Why we built this" page.

## Privacy and permissions

The manifest declares `INTERNET` and `POST_NOTIFICATIONS`. WorkManager merges `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `RECEIVE_BOOT_COMPLETED` and `FOREGROUND_SERVICE`. There is no `READ_CALL_LOG`, `READ_SMS`, `RECEIVE_SMS`, `READ_CONTACTS` or `READ_PHONE_STATE`. HTTPS only (cleartext is off in the manifest and the network security config, and the client refuses non-HTTPS URLs and redirects).

The profile, evidence, settings, history and retry queue are encrypted at rest with an AES-256-GCM key held in the Android Keystore. `android:allowBackup="false"` and a `dataExtractionRules` file exclude everything from cloud backup and device transfer. The public community lists are stored unencrypted because they contain no personal data; they too live in `noBackupFilesDir`.

Network traffic the app can produce:

| Request | When |
| --- | --- |
| `GET /v1/screening/labels` | "Label suspected spam" is on (default), at most when the labels expire or on "Update lists now" |
| `GET /v1/blocklist` | "Confirmed community spam" is on (off by default) |
| `POST /v1/reports` | A new report is saved while community sharing is on, or the user confirms sharing an eligible private report |
| `POST /v1/telemetry`, `POST /v1/device-presence` | Usage statistics are on |
| `POST /v1/mobile/phone-directory` | The user taps "Look up in community directory" and agrees to the disclosure |
| `DELETE /v1/installs/{id}`, `DELETE /v1/device-presence` | The user resets shared data |

## Build

Requirements: JDK 17 and the Android SDK with platform 36 and build tools. The Gradle wrapper pins Gradle 8.13 (AGP 8.13.0, Kotlin 2.1.21).

```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=$HOME/Library/Android/sdk
export GRADLE_USER_HOME=/Volumes/SplashCache/Development/Caches/gradle-btj
cd android
./gradlew testDebugUnitTest lintDebug assembleDebug bundleRelease
```

- Debug APK: `app/build/outputs/apk/debug/app-debug.apk`
- Release bundle: `app/build/outputs/bundle/release/app-release.aab` (R8 on; signed when the four `ANDROID_KEY*` variables are set, otherwise unsigned). Play upload happens outside this repository.

`local.properties` (git-ignored) points Gradle at the SDK if `ANDROID_HOME` is not set.

## Tests

`app/src/test` ports the iOS tests (normalization, prefixes, the text classifier including the real-text negatives, destinations, backup, CSV, settings defaults, install ID, retry queue, telemetry policy) and adds the Android pieces: screening decision order, fail-open behaviour, storage encryption, the refresh and submit flows against a fake HTTP transport. No test talks to the network and none can reach `junk.sitekings.net`.

## Trying the call screening on an emulator

```sh
adb shell cmd role add-role-holder android.app.role.CALL_SCREENING net.sitekings.blockthejunk 0
adb emu gsm call 8435550100
adb emu gsm cancel 8435550100
```

`docs/emulator-evidence.txt` records the call cases run on an emulator, `docs/screenshots` has the captures and `docs/play-store.md` for the Play listing, data safety answers and release notes.

## Layout

```
app/src/main/kotlin/net/sitekings/blockthejunk
  core/       pure Kotlin: numbers, prefixes, models, screening engine, text classifier, destinations, backup
  data/       encrypted file storage, Keystore key, repository
  net/        community client (HTTPS), refresher, submitter, usage statistics
  screening/  CallScreeningService, notifications, WorkManager worker
  ui/         Compose screens and theme
```
