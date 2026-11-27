# Stop the Junk feed and reporting

The community service remains the source of truth for accepted reports and the Call Directory blocklist. Removing an entry from the iPhone log hides submitted or pending evidence locally. The app's separate privacy reset retains its existing behavior.

## Public feed

| Endpoint | Response |
| --- | --- |
| GET /v1/public/blocklist.csv | UTF-8 CSV with phone_number, report_count, distinct_installations |
| GET /v1/public/feed-status | JSON with count and minimum_reporters |

The public feed starts empty. Set the Worker binding PUBLIC_FEED_NUMBERS to a comma-separated list of reviewed US E.164 numbers approved for public redistribution. A published number must also meet the community threshold with at least three distinct installations and be absent from the protected-number list. A report count measures submissions. It does not verify that the number belongs to the caller or that the submitters are different people. Emails, short codes, message text, reporter IDs, and profiles are excluded.

Consumers should treat the list as a replaceable snapshot. A number can be removed if it is withdrawn, corrected or reassigned. Keep a documented correction contact in the public repository. Use the stable CSV endpoint as the canonical download and keep the current snapshot in the public GitHub repository; Git history is not a revocation mechanism. Run integrations/github/refresh_snapshot.py with the destination CSV path in the public checkout to refresh the file atomically. Set up publication from a SiteKings-owned runner after the organization and feed policy are approved.

## Home Assistant

Install the Stop the Junk package from integrations/home-assistant/stop_the_junk.yaml using Home Assistant packages. Define stop_the_junk_feed_status_url in secrets.yaml as the full HTTPS URL ending in /v1/public/feed-status. The package polls every 15 minutes and adds the Stop the Junk published numbers sensor. A PBX or VoIP gateway that supports import and allowlist precedence can consume the CSV separately. The Home Assistant sensor does not intercept iPhone calls.

## HyperController

Open Tools › Stop the Junk in HyperController. Its owner-only page reads GET /v1/admin/overview. Provision the same secret as DASHBOARD_TOKEN in the Worker and CONTROLLER_STOP_THE_JUNK_DASHBOARD_TOKEN in HyperController. The Worker rejects requests until a token is set. Never embed it in the app, browser, or public GitHub repository.

The response includes community submissions by type, distinct installation count across retained reports and telemetry, reported sender count, blocklist size, and FCC, FTC, and state filings reported by the current app. Agency receipts and user-reported confirmations are separate. Agency counts come from optional client telemetry and do not backfill previously filed complaints. The service has anonymous installations rather than an account directory. No addresses, install IDs, or evidence text are returned by this endpoint.
