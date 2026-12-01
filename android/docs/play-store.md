# Block The Junk for Android: Google Play listing

Ready to enter in Play Console for the first release. Nothing here has been entered yet.

## Store listing (en-US)

- App name (30): Block The Junk
- Short description (80): Block spam calls on your phone. Report junk calls, texts and email. Free.
- Category: Tools (alternative: Communication)
- Contact website: https://sitekings.net/products/
- Support: https://sitekings.net/support/
- Privacy policy: https://sitekings.net/privacy-policy/#report-the-junk
- Price: Free. No in-app purchases. No ads.
- Open source: https://github.com/dmkjr/block-the-junk (MPL-2.0)
- Package: `net.sitekings.blockthejunk`. Min SDK 29 (Android 10), target SDK 36.

### Full description (4000 max)

Block The Junk turns the junk calls, texts and emails you get into reports that count, and stops known spam calls before they ring.

STOP CALLS BEFORE THEY RING
Choose Block The Junk as your call screening app and Android checks each incoming call against your lists on the phone itself. There is no network request at ring time, and if anything goes wrong your phone rings normally. You decide what to block:
• Numbers you block or report
• Optional community blocking: numbers reviewed by SiteKings and reported by at least three separate installations
• Number ranges, like (843) 555-xxxx, for robocallers that copy the start of your own number
• Optional: hidden numbers
• Suspected spam: get a notification, or silence the ring if you choose
Always Allow beats every list. Emergency numbers and anything shorter than 10 digits are never blocked.

SEE WHAT WAS STOPPED
A notification tells you when a call was blocked or looks like spam. A history of the calls Block The Junk screened stays on your phone, is capped, and can be cleared any time. The app can't see your phone's call log or your contacts.

LOG IT FAST
Share a number or text from any app to Block The Junk, paste it in, or type it. The app works out the sender and the type. Calls you report are blocked.

CHECK A TEXT
Not sure about a text? Share it to Block The Junk or paste it for a private on-device check against known scam patterns. Android lets only your default messaging app filter texts, so Block The Junk doesn't filter your texts for you.

SEND IT WHERE IT MATTERS
After you save a report, Block The Junk lines up the places it can go:
• FCC consumer complaint
• FTC Do Not Call and ReportFraud
• Your carrier's 7726 spam reporting, for texts
• APWG, for phishing emails and texts
• Your state attorney general
The app copies your complaint text and opens the official site. You review and submit it yourself, and you mark it as filed when you are done.

PRIVATE BY DESIGN
No account, ads, trackers or third-party SDKs. Your name and address stay on your phone, encrypted, and are only used to fill complaints you choose to send. Community sharing and usage statistics start off. If you turn community sharing on, SiteKings receives the reported sender, message, time and a random ID you can reset, and you can delete everything you shared from inside the app.

YOURS TO KEEP
Export your evidence as a spreadsheet, or back up and restore your lists. The backup file also works with the iPhone app.

FREE AND OPEN
Every feature is free. The code is public under the Mozilla Public License 2.0. Block The Junk is not affiliated with the FCC, the FTC or any carrier. Made by SiteKings in Charleston, South Carolina.

## Graphics

- App icon: `docs/play/icon-512.png`
- Feature graphic: `docs/play/feature-1024x500.png`
- Phone screenshots (1080 x 1920, signed release build, fictional data): `docs/play/phone/`, in file name order. Play refuses images longer than twice their width, so `docs/screenshots` (1080 x 2400) is for reference only.

## Data safety answers (implied by the code)

Basis: no analytics, advertising or crash-reporting SDK is included, and the only network code is `net/CommunityClient.kt`. Everything below is off until the user opts in, except the label download in the first row.

| Question | Answer |
| --- | --- |
| Does the app collect or share any of the required user data types? | Yes, optionally. Collected only when the user turns on community sharing or usage statistics. |
| Is all of the data encrypted in transit? | Yes, HTTPS only (cleartext is disabled; the client refuses non-HTTPS URLs and redirects). |
| Do you provide a way for users to request that data be deleted? | Yes. Privacy > "Delete shared data and reset" calls `DELETE /v1/installs/{id}` and forgets the ID. Also via the support URL. |
| Data shared with third parties | None. The community service is operated by SiteKings. |
| Independent security review | No. |

Data types, all marked **optional** (user can choose), **not shared**, processed **ephemerally: no**:

| Data type | Collected when | Purpose |
| --- | --- | --- |
| Phone number (the reported sender) | Community sharing is on and a call or text report is saved | App functionality |
| Email address (the reported sender) | Community sharing is on and an email report is saved | App functionality |
| SMS or MMS (the text the user reported) | Community sharing is on and a text report is saved | App functionality |
| Other in-app content (the reported message, type, time) | Community sharing is on | App functionality |
| Device or other IDs (random UUID v4 install ID, and a separate random activity token) | First time something is shared; the install ID is created only then | App functionality, Analytics |
| App interactions (allowlisted events such as report_saved, rounded to the minute) | Usage statistics are on | Analytics |
| Approximate app version and Android version | With the above | Analytics |

Not collected: name, address (these stay in the encrypted local profile and only go into text the user copies), precise or approximate location, contacts, call log, SMS inbox, photos, files, audio, health, financial data, web browsing, crash logs, advertising ID. The number check, text check, call screening and call history never leave the phone.

Network requests made without any opt-in: `GET /v1/screening/labels` (a public list of numbers recently complained about, used for the "label suspected spam" option that is on by default). It sends no user data beyond what any HTTPS request reveals (IP address, app user agent). Say so in the privacy policy. If you prefer to make it opt in, change `identifySuspectedSpam` to false in `core/Models.kt`; nothing else depends on it.

## Permissions and policy notes

- Declared permissions: `INTERNET` and `POST_NOTIFICATIONS`. WorkManager merges `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `RECEIVE_BOOT_COMPLETED` and `FOREGROUND_SERVICE` (no foreground service type is declared).
- Not requested: `READ_CALL_LOG`, `WRITE_CALL_LOG`, `READ_SMS`, `RECEIVE_SMS`, `SEND_SMS`, `READ_CONTACTS`, `READ_PHONE_STATE`, `READ_PHONE_NUMBERS`. The Play SMS and Call Log permissions declaration form therefore does not apply.
- The app uses the system call screening role (`ROLE_CALL_SCREENING`, `CallScreeningService`) and asks the user for it with the system dialog. Confirm in Play Console whether any declaration is requested for this role; none is known.
- Texts: the app does not read, receive or filter SMS. The "Check a text" tool only sees text the user shares or pastes.
- App access: no login. All features work without an account. Content rating: expect a rating for an utility app with no user-generated content shared between users. Target audience: 18 and over is the safe choice, since the app files complaints with agencies.
- Backups: `allowBackup="false"` and `dataExtractionRules` exclude everything from cloud backup and device transfer.
- Countries: United States only. The agencies, number rules and number ranges are US specific.
- Government apps declaration: not a government app and not affiliated with one. The listing says so.
- Ads: no. News, health and financial features: none. Content rating questionnaire: utility; no violence, sexual content, gambling or user-to-user sharing of content.
- Advertising ID: not used.
- Signing: set `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD` to sign `bundleRelease` with the upload key. Enroll in Play App Signing.
- Before the first unlock after a restart the app cannot read its encrypted lists, so calls ring normally.

## App access and review notes (paste into Play Console)

No account or sign-in is needed. Open the app and finish the four-step setup. To test call screening, tap "Choose Block The Junk" and choose Block The Junk in the Android dialog. Add a number under Protect > Your lists > Block, or a range under "Block a number range", then place a call from a second phone. The call is rejected before it rings and a "Blocked a call" notification appears; Protect > Screened calls lists it. Community sharing is off by default, so no report leaves the phone unless it is switched on under You > Where reports go. Filing opens the official FCC, FTC, state, APWG or carrier destinations and needs the user to submit; use fictional data.

## Release notes

### 1.0.0 (versionCode 1)

What's new (500 character Play "What's new" limit):

First release for Android. Block known spam calls before they ring, with your own block list, number ranges, optional community-confirmed numbers and suspected-spam notifications. Log junk calls, texts and email, check a text privately, and file complaints with the FCC, FTC, your state, your carrier and APWG on the official sites. Community sharing and usage statistics are off until you turn them on.

Changelog

- New: call screening with Android's call screening role. Always Allow, numbers you block or report, optional community-confirmed numbers, number ranges and optional hidden-number blocking. Suspected spam can notify you or be silenced.
- New: a history of calls this app screened, kept on the phone only, capped at 200 and clearable.
- New: report a call, text or email by typing, pasting or sharing it from any app. Evidence log with notes, and hide or delete rules like the iPhone app.
- New: FCC, FTC, state attorney general, 7726 and APWG filing on the official sites. Opening a form never counts as filed.
- New: check a text privately on the phone against known scam patterns.
- New: export evidence as a spreadsheet and back up or restore your lists in the same format as the iPhone app.
- New: community sharing and usage statistics are opt in, with a resettable random ID, a retry queue for offline reports and one-tap deletion of what you shared.
- Privacy: no ads, trackers or third-party SDKs. Profile, evidence and history are encrypted on the phone. No call log, text message, contact or phone state access.
