# iOS and Android parity

Block The Junk ships on iPhone and Android as one product. The two apps stay in step on features and on releases.

## Rules

1. **One feature, both apps.** A user-facing feature lands on iOS and Android in the same change, or the row below says which app has it and why the other can't.
2. **One version, both stores.** Both apps share a marketing version (`project.yml` `MARKETING_VERSION` and `android/app/build.gradle.kts` `versionName`). Build numbers run separately: the iOS build number and the Android `versionCode` each go up on every upload.
3. **Ship together.** A release goes to TestFlight and Play internal testing together, and to the App Store and Play production together. If one store's review holds a release, the other waits unless the owner says otherwise.
4. **One changelog.** `release-notes/next.md` covers both apps. Every note has a Changelog section, and any line for one app only is marked `(iOS)` or `(Android)`.
5. **Update this table** whenever a feature is added, changed or removed.

## Feature table

Status: Same, Differs (both have it, built differently), iOS only, Android only. "Platform" means the other OS has no API for it.

| Feature | iOS | Android | Status |
|---|---|---|---|
| Navigation | Protect, Log, You | Protect, Log, You | Same |
| Report receipt | personal rules, sharing and filing | personal rules, sharing and filing | Same |
| Review earlier private reports | Log, one report at a time | Log, one report at a time | Same |
| Offline retry | the app sends saved reports on activation, including shares and shortcuts | Android schedules one network-connected worker | Same consent and attempt history on each report |
| Upgrading an older queue | asks again when a prior build may have queued history without approval | preserves existing queued requests | Differs (the automatic history import existed only in iOS source) |
| Personal blocklist | eligible call reports and manual blocks | eligible call reports and manual blocks | Same |
| Confirmed blocklist (server threshold + review) | Full /v1/blocklist | Full /v1/blocklist | Same approval rules and numbers as the public confirmed exports. Community totals can include legacy approvals. |
| Prefix blocking (up to 10 ranges) | yes | yes | Same |
| Always Allow list | yes | yes | Same |
| Check a number | local rules and optional exact online lookup | local rules and optional exact online lookup | Same |
| Detailed directory | prefix search and contributor profiles under You | full number checks under Protect | Differs (existing advanced iOS browsing remains separate from free lookup) |
| Suspected-spam label | Caller ID label | Notification | Differs |
| Silence suspected spam | no | yes | Android only (platform: CallKit can't silence) |
| Block hidden numbers | no | yes | Android only (platform: CallKit never sees them) |
| Screened-calls log and notifications | no | yes | Android only (platform: iOS doesn't report blocked calls) |
| Screen unknown callers | how-to for the iOS system setting | no | iOS only, guidance (gap: Android could explain its own setting) |
| Automatic text filtering | Message Filter extension | manual "Check a text" only, and the app says so | iOS only (platform: Android needs the default SMS role) |
| Report from Phone/Messages | Native report extension | no | iOS only (platform) |
| Share into the app | screenshots (read on device), contacts, text | text, contact cards (vCard), screenshots (kept out; asks for the number) | Differs (platform: reading a screenshot needs OCR from Apple or Google services, which the open-source Android app avoids) |
| Screenshot-derived reports | each detected caller can be saved as a report and reviewed for filing | no OCR; the user enters the number first | iOS only (platform) |
| Report destinations (community, FTC, FCC, 7726, APWG, state AG) | yes | yes | Same |
| South Carolina complaint portal | copies complaint and opens browser sign-in or registration | copies complaint and opens browser sign-in or registration | Same |
| FTC filing helper | in-app U.S. address prefill from saved complaint details | copies complaint text and opens the FTC form in the browser | Differs (Android uses the external browser and cannot fill its form from the app) |
| FCC filing helper | in-app form, fields filled in, receipt detected | copies the complaint (with community counts) and opens the FCC form in the browser | Differs (gap: Android doesn't prefill the web form or detect the receipt) |
| Corroboration on report rows | yes | yes (from the answer to the shared report, no extra request) | Same |
| Onboarding asks for complaint details | yes | yes, one optional step | Same |
| Backup, restore, CSV export | yes | yes | Same (backups restore across platforms) |
| Shortcuts / quick actions | App Intents | launcher shortcuts (log junk, log a call, check a text) | Same |
| Accessibility labels | extensive | content descriptions, merged rows, headings, switch semantics | Same (TalkBack pass on a device still to do) |
| Delete local data | You → Privacy, confirm on this device | You, confirm on this device | Same outcome. Reset the anonymous ID first to remove shared reports. |
| Reset anonymous ID | server deletion before ID change | server deletion before ID change | Same |
| Filing statistics | agency receipt or user confirmation | user confirmation | Differs because Android opens a browser and cannot observe a receipt. Both require usage consent. |
| About, open source, privacy links | yes | yes | Same |
| Localization | English | English | Same |

## Open gaps, in priority order

1. Android FCC filing: iOS shows the FCC form in the app, fills the fields and detects the receipt. Android copies the complaint and opens the browser. Matching it needs a WebView with injected scripts; a separate piece of work.
2. Android screenshots: iOS reads the caller from a shared screenshot with on-device OCR. Android keeps the image out and asks for the number, because OCR needs Google services or a proprietary library.
3. Android: run a TalkBack pass on a device and fix what it finds. Taking the default SMS role for automatic text filtering is a separate product decision.
4. iOS: nothing open. Android-only rows are platform limits.

## Current releases

| Version | iOS | Android |
|---|---|---|
| 1.0.0 | build 20, App Store review (submitted 2026-12-01) | versionCode 1, Play internal testing (2026-12-01) |
| 1.0.1 | build 21, not uploaded (no iOS changes; waits for 1.0.0 approval) | versionCode 2, Play internal testing (2026-12-01) |
