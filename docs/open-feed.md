# Block The Junk feed and reporting

The community service remains the source of truth for accepted reports and the Call Directory blocklist. Removing an entry from the iPhone log hides submitted or pending evidence locally. The app's separate privacy reset retains its existing behavior.

## Public feed

| Endpoint | Response |
| --- | --- |
| GET /v1/public/blocklist.csv | UTF-8 CSV with phone_number, report_count, distinct_installations |
| GET /v1/public/screening.csv | UTF-8 CSV with phone_number, community_report_count, community_distinct_installations, fcc_report_count, ftc_report_count |
| GET /v1/public/feed-status | JSON with count and minimum_reporters |
| GET /v1/public/phone-search?q=843 | Up to 25 approved phone numbers matching a prefix or full US number |

The public feed starts empty. Set the Worker binding PUBLIC_FEED_NUMBERS to a comma-separated list of reviewed US E.164 numbers approved for public redistribution. A published number must also meet the community threshold with at least three distinct installations and be absent from the protected-number list. A report count measures submissions. It does not verify that the number belongs to the caller or that the submitters are different people. Emails, short codes, message text, reporter IDs, and profiles are excluded.

Consumers should treat the list as a replaceable snapshot. A number can be removed if it is withdrawn, corrected or reassigned. Use integrations/github/feed-repository-readme.md for the public schema and correction contact. Use the stable CSV endpoint as the canonical download and keep the current snapshot in [dmkjr/stop-the-junk-feed](https://github.com/dmkjr/stop-the-junk-feed); Git history is not a revocation mechanism. Run integrations/github/refresh_snapshot.py with the destination CSV path in the public checkout to refresh the file atomically. Set up publication from a SiteKings-owned runner after the feed policy is approved.

The combined download is the union of the approved community CSV and the existing external screening label numbers. It uses the fresh public FCC and FTC snapshots and preserves separate counts because the same event can appear in more than one source. Protected numbers are excluded. Link to the live combined CSV from GitHub so expired agency rows fall out without committing them to Git history. The [FCC catalog](https://catalog.data.gov/dataset/cgb-consumer-complaints-data) and [FTC catalog](https://catalog.data.gov/dataset/do-not-call-dnc-reported-calls-data-api) identify the agency sources as public. Eligibility and attribution for additional sources should be reviewed before adding them to the public export.

## iPhone number lookup

The app checks eligibility on the server on every search. A submission counts once per distinct US phone number when the installation reported it as a call or text and the number meets the corroboration threshold of at least three distinct installations. Three qualifying numbers unlock prefix search and exact reverse lookup. Both return approved numbers only. Exact lookup also shows the first and last report dates and counts by report type. These are community records about the number shown on caller ID. They do not identify its owner or verify who placed the call.

## Home Assistant

Install the Block The Junk package from integrations/home-assistant/stop_the_junk.yaml using Home Assistant packages. Define stop_the_junk_feed_status_url in secrets.yaml as the full HTTPS URL ending in /v1/public/feed-status. The package polls every 15 minutes and adds the Block The Junk published numbers sensor. A PBX or VoIP gateway that supports import and allowlist precedence can consume the CSV separately. The Home Assistant sensor does not intercept iPhone calls.

## HyperController

Open Tools › Block The Junk in HyperController. Its owner-only page reads GET /v1/admin/overview. Provision the same secret as DASHBOARD_TOKEN in the Worker and CONTROLLER_STOP_THE_JUNK_DASHBOARD_TOKEN in HyperController. The Worker rejects requests until a token is set. Never embed it in the app, browser, or public GitHub repository.

The response includes community submissions by type, active installation count for the last 30 UTC days, reported sender count, blocklist size, and FCC, FTC, and state filings reported by the current app. Agency receipts and user-reported confirmations are separate. Agency counts come from optional client telemetry and do not backfill previously filed complaints. The service has anonymous installations rather than an account directory. No addresses, install IDs, or evidence text are returned by this endpoint.

### Phone number review

The owner-only review queue shows corroborated US numbers, aggregate reports, the installation count and most recent report date. An approval confirms spam for optional automatic community blocking and makes the number eligible for the public feeds and search while it meets the community threshold. Prior binding approvals still apply to public feeds and search until an operator records a decision. Automatic community blocking requires a review approval. Recent corroborated community reports can supply suspected-spam labels without entering the blocklist or the public CSVs.

Suppression and reassignment remove a number from the shared blocking list, spam labels and both public feeds. Consumers see the correction when they refresh. Restore shared screening can return a suppressed number to the label list. A fresh approval is required for community blocking. Personal rules on a device and older copies of feeds can still apply. The service keeps the decisions and their timestamps in D1. Operators can look up any exact US phone number in HyperController to review its current state.

Apply migration 0004 before deploying the Worker change. Provision a new server-side secret as PHONE_REVIEW_TOKEN in the Worker and CONTROLLER_STOP_THE_JUNK_REVIEW_TOKEN in HyperController. The existing dashboard credential remains read-only. Both review actions and the exact-number lookup require the owner session and a CSRF token in HyperController.

### Anonymous installation activity

The app reports activity when opened with **Share anonymous usage statistics** enabled. For this metric it sends only a randomly generated, device-local token separate from the random ID used for community reports. The Worker stores an HMAC-SHA-256 keyed with a deployment secret and the last UTC day seen. It does not persist the original token, IP address, platform identifiers, profile information, or a link to reports. HyperController receives only the aggregate count. When collection is disabled in the app, it stops sending activity. The privacy reset removes the current token's presence record. Older presence records expire after 30 days.

Apply migration 0002 and provision a stable DEVICE_COUNT_HMAC_KEY Worker secret from at least 32 random bytes. Keep this key separate from DASHBOARD_TOKEN. An unconfigured dashboard count is unavailable. Changing the HMAC key starts a new fingerprint namespace; clear the presence table as part of a deliberate key reset to avoid temporary double-counting.
