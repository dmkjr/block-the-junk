# Block The Junk 1.0.0 App Store release

Use the existing App Store Connect record for bundle ID `net.sitekings.reportthejunk`. The first public submission must use a new archive exported for App Store Connect. The previous internal-only TestFlight builds cannot be submitted to App Review. The archive includes the Share and Call Directory extensions. Use the existing manual App Store distribution profiles and let the Ship Captain assign the build number.

## Prepare the draft

- Upload the release-eligible archive, wait for processing, and make it available to SiteKings Internal testers. The release workflow does not require a public TestFlight link.
- Replace the draft build with the processed release candidate. Apply the listing and review notes in [metadata.md](metadata.md) and the refreshed iPhone and iPad screenshots. Verify the screenshot assets are complete.
- Apply the App Privacy answers that match the included manifest. Update the Block The Junk section at the verified policy URL using [privacy-policy-section.html](privacy-policy-section.html). Verify the support and policy links in an ordinary browser. Keep the working SiteKings product URL while the dedicated DelfinIQ domain is pending.
- Verify the app is free, the age rating and review contact are complete, the content-rights declaration reflects the sources, and any required export or availability fields are complete. Preserve the release-after-approval setting already configured for the version.

## Verify and submit

Use an internal TestFlight iPhone to open Call Protection from Protect, enable the extension, refresh, and compare the block, label and combined counts in both views. Confirm a controlled personal block and an Always Allow override. Confirm community sharing and usage statistics start off on a fresh install. Open the 7726 composer with synthetic evidence and cancel. Use a real SMS send only with a carrier-approved test case.

After device verification, attach the candidate and send 1.0.0 to App Review. Re-read the Apple submission and version state to distinguish a prepared draft from a submitted release. Record any remaining Apple or device blocker in the release receipt.

## Native Report & Block internal beta

Use a distinct App Store distribution profile for `net.sitekings.reportthejunk.native-report`
with Associated Domains and the existing shared evidence Keychain group. Verify the exported
`ReportNative.appex` has these entitlements and that Apple's associated domains CDN returns
the extension ID for `junk.sitekings.net`. The Worker classification acknowledgement must be
live first. Leave the separately staged public App Store candidate in place.

On a physical iPhone, enable SMS/Call Reporting, report a controlled Phone entry and
an eligible SMS, and verify sender and received time in the evidence log. Cancel an entry
and verify it leaves no evidence. Test report-only and confirm it leaves the sender
unblocked. Then explicitly choose to block a controlled sender, confirm Apple's prompt,
and verify the system Blocked Contacts. Confirm a local save leaves agency filings
unsubmitted and community sharing unchanged. No real complaint is required for this check.
