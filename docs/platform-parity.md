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
| Personal blocklist | yes | yes | Same |
| Community blocklist (3 installs + review) | yes | yes | Same |
| Prefix blocking (up to 10 ranges) | yes | yes | Same |
| Always Allow list | yes | yes | Same |
| Number check | yes | yes | Same |
| Suspected-spam label | Caller ID label | Notification | Differs |
| Silence suspected spam | no | yes | Android only (platform: CallKit can't silence) |
| Block hidden numbers | no | yes | Android only (platform: CallKit never sees them) |
| Screened-calls log and notifications | no | yes | Android only (platform: iOS doesn't report blocked calls) |
| Screen unknown callers | how-to for the iOS system setting | no | iOS only, guidance (gap: Android could explain its own setting) |
| Automatic text filtering | Message Filter extension | manual "Check a text" only | iOS only (platform: Android needs the default SMS role) |
| Report from Phone/Messages | Native report extension | no | iOS only (platform) |
| Share into the app | screenshots, contacts, text | text only | Differs (gap) |
| Report destinations (community, FTC, FCC, 7726, APWG, state AG) | yes | yes | Same |
| FCC filing helper | yes | to confirm | Gap to confirm |
| Corroboration on report rows | yes | no | Gap |
| Onboarding asks for complaint details | yes | no, under You | Gap |
| Backup, restore, CSV export | yes | yes | Same (backups restore across platforms) |
| Shortcuts / quick actions | App Intents | none | Gap |
| Accessibility labels | extensive | thin | Gap |
| Privacy, reset ID, delete everything | yes | yes | Same |
| About, open source, privacy links | yes | yes | Same |
| Localization | English | English | Same |

## Open gaps, in priority order

1. Android accessibility: add content descriptions and semantics, then test with TalkBack.
2. Android onboarding: ask for the complaint details iOS asks for.
3. Android quick reporting: a share target for screenshots and contacts, launcher shortcuts or a Quick Settings tile.
4. Android report rows: show community corroboration; confirm the FCC filing helper matches iOS.
5. Android text filtering: say plainly in the app that Android doesn't filter texts automatically. Taking the default SMS role is a separate product decision.
6. iOS: nothing open. Android-only rows are platform limits.

## Current releases

| Version | iOS | Android |
|---|---|---|
| 1.0.0 | build 20, App Store review (submitted 2026-12-01) | versionCode 1, Play internal testing (2026-12-01) |
