# Block the Junk community API (v1)

Public base URL: `https://junk.sitekings.net`. Cloudflare Worker + D1, source in `server/`.

No accounts. No names, street addresses, emails of the user, IP addresses or device identifiers are stored.
Each install sends a random `install_id` (UUID v4 created on the device, resettable from Settings).
It groups one install's submissions so they can be counted once and deleted on request. It is not linked to a person.

All bodies are JSON. All responses are JSON with `Content-Type: application/json`.
Errors: `{"error": "<plain sentence>"}` with 4xx/5xx.

## POST /v1/reports

Submit one junk report to the shared database.

```json
{
  "install_id": "uuid-v4",
  "client_report_id": "optional UUID v4, stable across retries",
  "kind": "call" | "text" | "email",
  "address": "+18435551234 | 843-555-1234 | spam@example.com",
  "body": "optional message text, max 4000 chars",
  "category": "optional: robocall|scam|phishing|telemarketing|political|other",
  "occurred_at": "optional ISO-8601",
  "app_version": "1.0.0"
}
```

Server normalizes `address`: calls/texts to E.164 (US 10-digit gets +1; short codes kept as digits), emails lowercased.
Rejects empty/invalid addresses and unknown `kind` with 400.
Rate limit: 60 reports per install per hour, 429 beyond.
On retry, send the same client_report_id with the same install ID. The original receipt remains valid until deletion, including after ten minutes. Changing the sender or kind with the same key returns 409.
A repeat of the same install + address + kind within 10 minutes is deduplicated (returns the existing id).

200:
```json
{"id": 123, "address": "+18435551234", "kind": "call", "reports": 7, "distinct_reporters": 4}
```

## GET /v1/blocklist?since=<unix seconds, optional>

The iOS Call Directory blocklist contains US numbers with an approved human review
and corroboration from at least `BLOCK_THRESHOLD` distinct installations (default 3).
Protected, suppressed and reassigned numbers are excluded. When supplied, `since`
filters current matches by the most recent aggregate update or review.

200:
```json
{"generated_at": 1764100000, "threshold": 1, "policy": "confirmed", "count": 2, "numbers": ["+18005550000", "+18435551234"]}
```
Sorted ascending numerically. Cache-Control: `public, max-age=900`. The code default is
`BLOCK_THRESHOLD=3`; production currently sets 1 while the user base grows (owner decision
2026-12-13). Publication still requires human review approval.

Use full downloads to apply removals. Older clients can ignore the policy field.
Current iOS clients accept lists tagged `confirmed` and discard previously cached community blocks.

## GET /v1/lookup?address=<value>

200:
```json
{"address": "+18435551234", "reports": 7, "distinct_reporters": 4, "first_reported_at": "...", "last_reported_at": "...", "blocked": true}
```
Unknown address: same shape with zeros and `blocked: false`.

## POST /v1/telemetry

Anonymous product telemetry. Only allowlisted event names; props are string→string, max 8 per event,
values max 64 chars. Max 50 events per request. Unknown events are dropped silently.

```json
{"install_id": "uuid", "app_version": "1.0.0", "os_version": "26.1", "events": [{"name": "report_saved", "at": "ISO-8601", "props": {"kind": "call", "source": "app"}}]}
```

Allowed event names: `app_open`, `setup_completed`, `report_saved`, `community_submit`, `destination_opened`,
`destination_toggled`, `blocklist_refreshed`, `call_protection_status`, `error`.

200: `{"accepted": 3}`

## POST and DELETE /v1/device-presence

Body: `{"token": "random-uuid-v4"}`. Use a separate random token from the reporting ID.
POST records the current UTC day; DELETE removes that token's activity. Both return `{}` on success.
The server stores only a keyed HMAC and UTC day, and prunes entries outside the 30-day activity window.
The private dashboard receives only `active_installations_30d`, which is null when counting is unavailable.

## DELETE /v1/installs/{install_id}

Deletes every report and telemetry row for that install. 200: `{"deleted": {"reports": 4, "telemetry": 20}}`.
Aggregates are recomputed so deleted reports stop counting toward the blocklist.

## GET /health

200: `{"ok": true, "db": true}`

## GET /v1/screening/labels

Returns sorted, unique E.164 strings in `numbers` and an `expires_at` Unix
timestamp. Two recent agency complaints qualify a number for a spam label.
A single complaint from each agency also qualifies. The server applies the
current protected, suppressed and reassigned numbers and the existing community
threshold. Community blocking requires human approval and corroboration.

`expires_at` is the earlier of the 6-hour cap and the 48-hour snapshot window,
which may be less than 1 hour away. The snapshot window is each source's own
48-hour end, not the feed's compile time, so a stale source drags the window
independently of the other source. A device should refetch when `expires_at`
passes; a change to a number's review state may take up to 6 hours to reach a
device that already holds the old list, and a number whose last complaint or
report ages out of the 30-day window may keep its label for up to 6 hours.

`GET /v1/public/screening.csv` carries separate FCC and FTC report counts. The
community-only CSV remains at `GET /v1/public/blocklist.csv`.

### Screening sources

- [FTC Do Not Call Reported Calls daily files](https://www.ftc.gov/policy-notices/open-government/data-sets/do-not-call-data)
- [FCC Consumer Complaints Data for Unwanted Calls](https://opendata.fcc.gov/Consumer/Consumer-Complaints-Data-Unwanted-Calls/vakf-fz8e)


## Understanding the private overview

The existing authenticated overview includes aggregate community_numbers. Below threshold means an eligible number needs more distinct installations. Awaiting review counts candidates in the human review queue before its display limit. Confirmed is the size of the app blocklist. Protected, suppressed and reassigned numbers are excluded. These figures measure participation and review, never prevented calls. Legacy public exports can have different eligibility. A community warning can precede approval for blocking.

## Checking a single number

POST /v1/mobile/phone-directory with mode reverse and a full US phone number returns public totals without a contribution requirement. On a new installation required is zero for this request. Detailed profiles and mobile prefix searches still require three corroborated numbers. The server checks eligibility on each request. Local protection checks need no server call.
