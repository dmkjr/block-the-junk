# Block The Junk

A free, open source, privacy-first app that blocks junk calls, filters scam texts and helps you report them.
Our goal is to help eliminate cold calling, robocalling and spam.

## What it does

- **Blocks calls**: your own numbers, numbers you report, number ranges that robocallers copy, and optional community-confirmed spam.
- **Labels suspected spam** using recent FCC and FTC consumer complaints. Complaints are unverified, so they never block by themselves.
- **Filters texts on the device**: fake toll, delivery, bank and job scams, plus your own blocked phrases.
- **Reports junk** to the FCC, FTC, your carrier (7726), APWG and state attorneys general. You review and send each one.
- **Keeps your data yours**: check numbers locally, export evidence, back up lists.

## Sharing a report

Saving a call adds the number to personal protection. Enable phone screening to apply your rules. Always Allow takes priority. Check a number runs locally. Confirm an online lookup to see published counts without having to contribute first.

Community sharing starts off. Turning it on applies to new reports. To share an earlier entry, open Log, choose Review private reports and confirm one report. Unverified pending entries from older iOS builds require review. Turning sharing off stops future retries. An accepted community report and a confirmed agency filing have separate receipts.

## Privacy

No accounts, ads, trackers or third-party SDKs in the app. Community sharing and usage statistics are off until you turn them on.
The claims are checkable here:

| Claim | Where to look |
| --- | --- |
| Text filtering never uses the network | `MessageFilter/`, `Shared/MessageFilterKit.swift` |
| Call blocking is a list handed to iOS | `CallDirectory/`, `Shared/BlocklistKit.swift` |
| Everything the app can send | `Shared/CommunityClient.swift`, `Shared/Telemetry.swift` |
| Sharing is off by default | `CommunitySettings` in `Shared/SharedStorage.swift` |
| Android call screening | `android/app/src/main/kotlin/net/sitekings/blockthejunk/screening/`, `core/Screening.kt` |
| What the server stores | `server/migrations/`, `server/src/index.ts` |

[Privacy policy](https://sitekings.net/privacy-policy/#report-the-junk)

## Build

### iPhone and iPad

iOS 17 or later, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
xcodegen generate
```

```sh
xcodebuild test -project ReportTheJunk.xcodeproj -scheme ReportTheJunk -destination 'platform=iOS Simulator,name=iPhone 17'
```

To run on your own device, change the team and bundle identifiers in `project.yml` and the Keychain group in `Shared/`.

### Android

Android 10 or later. See [android/README.md](android/README.md). Android lets only the default messaging app filter texts, so the Android app checks texts you share or paste instead.

```sh
cd android && ./gradlew testDebugUnitTest assembleDebug
```

### Server

The server is a Cloudflare Worker with D1; see [server/README.md](server/README.md) and [docs/API.md](docs/API.md).
Open data: [stop-the-junk-feed](https://github.com/dmkjr/stop-the-junk-feed).

## Contributing

Issues and pull requests are welcome. Never post a real person's number, message or address in an issue; use 555-01xx numbers.
See [SECURITY.md](SECURITY.md) for private reports. If a number is listed by mistake, contact [support](https://sitekings.net/support/).

## License

Source code: [Mozilla Public License 2.0](LICENSE). The Block The Junk and SiteKings names, logos and app icon are not licensed for other
products. Block The Junk is not affiliated with the FCC, the FTC or any carrier.
