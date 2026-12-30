# Block The Junk community API release

Apply migration 0005_report_receipts before updating the Worker. Verify the same receipt is returned for retries, an exact lookup needs no contribution, and unqualified users receive no profile. Coordinate both app updates after the API is available.

The existing Cloudflare Worker is report-the-junk at junk.sitekings.net and uses the existing report-the-junk D1 binding. Keep the existing domain, database, and app bundle IDs.

1. Verify the reviewed source, Cloudflare account, Worker identity, existing route, and D1 binding. Record the last healthy deployment and retain a rollback reference.
2. Apply pending migration 0002_device_presence to that D1 database before uploading Worker code. The migration only adds the anonymous presence table and its expiry index. Existing reports and telemetry are independent of it.
3. Provision DEVICE_COUNT_HMAC_KEY from at least 32 random bytes. Provision the server-only DASHBOARD_TOKEN and the matching CONTROLLER_STOP_THE_JUNK_DASHBOARD_TOKEN via the approved secrets channels. Preserve existing keys if already provisioned. Verify bindings without printing their values. Leave PUBLIC_FEED_NUMBERS empty until numbers are explicitly approved for public redistribution.
4. Deploy the verified Worker. Confirm /health returns 200 and the database check passes. Confirm anonymous calls to /v1/admin/overview fail, authenticated calls return only aggregates, and the CSV/status endpoints show the approved set. Avoid posting test evidence against real phone numbers.
5. For call screening, apply migration 0003 before the new Worker is exposed. Use docs/screening-sources.md to configure the separate import credential and schedule. Verify label-only matches are absent from the blocklist and public CSV.
6. Coordinate HyperController deployment and internal TestFlight. Verify the branded owner-only dashboard after the credential and Worker are connected. Publish no App Store release and enable no external testers.

## Native iOS Report & Block

Deploy this Worker change before distributing the matching iOS build. It uses the
existing production Worker and D1 binding. It requires no migration or new secret.
Verify that the following production paths return HTTP 200 directly over HTTPS.

- GET /.well-known/apple-app-site-association returns the native reporting extension ID under classificationreport.
- POST /v1/apple/classification-ack returns an acknowledgement for a synthetic empty JSON object. It does not ingest evidence.
- GET /health, the existing screening endpoints and the public feed remain healthy.

Verify the association through Apple's associated domains CDN and allow propagation
before the signed iPhone check. Keep request body logging disabled for this route.
