# Block The Junk server

Cloudflare Worker + D1 backing `https://junk.sitekings.net`. Contract: `../docs/API.md`.
No IP addresses, user agents or headers are stored; `install_id` is a client-generated UUID v4.

## One-time setup (operator)

Run from `server/`.

```sh
npm install
npx wrangler login
npx wrangler d1 create report-the-junk
```

Paste the printed `database_id` into `wrangler.toml` in place of `REPLACE_AFTER_D1_CREATE`, then:

```sh
npx wrangler d1 migrations apply report-the-junk --remote
npx wrangler deploy
```

Finally add the custom domain `junk.sitekings.net` (Workers & Pages > report-the-junk > Settings > Domains & Routes > Add > Custom Domain; the zone must be on Cloudflare). Or uncomment the `routes` line in `wrangler.toml` and deploy again.

## Configuration

- `BLOCK_THRESHOLD` (var, default 3): distinct installs needed before a number reaches the blocklist.
- Protected numbers live in the `protected_numbers` table (seeded with N11 codes); add rows to exclude more.

## Scheduled retention job

`wrangler.toml` registers a daily cron (`17 4 * * *`, UTC) that runs the Worker `scheduled` handler. It deletes
`telemetry_events` older than 395 days (privacy policy: usage statistics kept at most 13 months) and prunes stale
rate-limit counter rows. It also removes device-presence hashes outside the 30-day activity window.
Reports are not touched; users delete theirs with `DELETE /v1/installs/{id}`.
Test it locally with `npx wrangler dev --test-scheduled` then `curl "http://localhost:8787/__scheduled"`.

## FTC screening import

The m5-studio screening scheduler runs FCC and FTC independently. The FTC job
downloads all published [FTC daily files](https://www.ftc.gov/policy-notices/open-government/data-sets/do-not-call-data)
that can contain data for the previous 30 days. It keeps normalized numbers and
counts by call date, falling back to the complaint date when the call date is
missing. A stale index, failed download, malformed file, or candidate overflow
fails the run before upload. The last complete snapshot stays in place and
expires after 48 hours.

The FTC route accepts up to 300,000 distinct candidates, including singletons
that can qualify alongside an FCC complaint. The existing FCC snapshot route
and importer continue to use their own limits. Each full upload replaces the
FTC candidates and snapshot timestamp in one D1 transaction.

### Ship Captain rollout

1. Confirm the existing `report-the-junk` Worker, D1 database, and Workers Paid
   capacity. Daily replacement inserts and deletes roughly 196,000 candidates
   apiece, which exceeds the [D1 Free plan's write quota](https://developers.cloudflare.com/d1/platform/pricing/). Record the last healthy Worker version
   and preserve the existing scheduled tools and LaunchAgent for rollback.
2. Apply additive migration `0005_full_ftc_screening.sql` before deploying the
   Worker. Verify the current label and community feeds immediately afterward.
   The Worker reads the legacy FTC snapshot until a full snapshot is accepted.
3. Stage `server/tools` with its lockfile alongside the existing scheduler.
   Install dependencies with `npm ci --omit=dev` from that directory. Use
   Node 20 or later, set `PLAYWRIGHT_BROWSERS_PATH` to the approved browser
   cache on m5-studio, and install Firefox there with
   `./node_modules/.bin/playwright install firefox`. Test the FTC dry run under
   the scheduler's working environment before switching the existing LaunchAgent.
   The scheduler still reads `SCREENING_IMPORT_TOKEN` from the existing private
   credential file.
4. Run a first full FTC publish with the existing FCC snapshot in place, then
   verify the live labels, the combined CSV, and the community blocklist. The
   December 1 replay rebuilt the 852-label baseline and produced 18,027 labels
   from 195,911 FTC candidates. Current inputs and expiry can change that count.
   Switch the scheduler after the publish succeeds and verify both sources on
   its next run. Report aggregate counts only.
5. If rollback is needed, restore the previous Worker and scheduler together.
   The additive tables are safe to leave in place. The rollback Worker reads
   the original snapshot table, which the full FTC route never rewrites. Verify
   an older scheduled run refreshes that snapshot if it has expired.

## Tests

```sh
npm test
```

## Smoke test

Run `npx wrangler dev` and use `http://localhost:8787`. Please do not send test reports to the production service.
