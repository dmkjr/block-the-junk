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

## Hosted FTC and FCC screening feeds

The website reads `GET /v1/public/screening-count`, a public JSON endpoint
that returns `{"count": number}` for the data rows in `/v1/public/screening.csv`.
It uses the same cached feed as the CSV download and allows browser reads
from the website.

The m5-studio scheduler aggregates the official [FTC daily files](https://www.ftc.gov/policy-notices/open-government/data-sets/do-not-call-data)
for a rolling 30-day window and refreshes the [FCC unwanted-calls feed](https://opendata.fcc.gov/Consumer/Consumer-Complaints-Data-Unwanted-Calls/vakf-fz8e).
It retains the running FCC candidate limit of 2,500 and allows up to 300,000
FTC candidates. The compiler retains one-complaint candidates until after
combining agencies, then keeps numbers with at least two complaints.

Both the Worker fallback and the hosted origin compute the label list's
`expires_at` the same way: at most 6 hours ahead and never past the 48-hour
snapshot window, which may be less than 1 hour away. The window is each source's
own snapshot end (`fcc_until`/`ftc_until` in the compiled feed), not the compile
time, so a stale source drags the window independently of the other. A number
whose complaint ages out, or a reviewer suppresses/reassigns/protects it after a
device has the list, keeps its spam label on that device for up to 6 hours
until its next refresh. The 30-second edge cache keeps review changes visible
promptly.

The scheduler keeps the last successful snapshot for each agency in a private
state directory. The first publication requires both sources. On later runs
each source's last successful snapshot can contribute for up to 48 hours.
FTC uses all daily files in the published window and rejects an incomplete run.

DelfinIQ stores the compiled agency snapshot outside the site docroot and
replaces it atomically. Its authenticated PHP origin renders the app's existing
JSON label feed and the public combined CSV. The existing Worker reads current
moderation and community records from D1 and supplies them at request time.
Community blocking keeps its existing approval and corroboration rules. The
Worker streams the result through the existing URLs. Agency candidates are
stored on m5-studio, and the compiled feed on DelfinIQ.

### Ship Captain rollout

1. Verify the existing Block The Junk DelfinIQ site and the approved web27
   deployment access. If PHP is disabled, enable PHP-FPM 8.5 for ISPConfig
   site 27 only after explicit approval for that setting. Record the previous
   site settings, verify its generated FPM pool and handler, and smoke-test
   the existing home, app and privacy pages before proceeding. Use ISPConfig
   to restore the previous PHP setting if the static pages regress.
   Place `server/feed-origin/index.php` at `<docroot>/_screening/index.php`.
   Use the existing ISPConfig private directory at
   `/var/www/clients/client4/web27/private/block-the-junk-screening` with mode
   0700 and `credentials.json` with mode 0600, both owned by web27. The JSON
   file holds separate random `read_key` and `publish_key` values of at
   least 32 characters each. Verify the directory is outside every public
   docroot and inside open_basedir. Check PHP-FPM `post_max_size`, Apache
   `LimitRequestBody`, and the Cloudflare upload limit against 6 MiB. Verify
   that unauthenticated POST returns
   401. The compiled feed supports up to 100,000 rows.
2. Stage `server/tools` in the scheduler's runtime directory and run
   `npm ci --omit=dev` there. Use Node 20 or later. Set
   `PLAYWRIGHT_BROWSERS_PATH` to the approved browser-cache path on m5-studio
   and install Firefox there with `./node_modules/.bin/playwright install firefox`.
   Create a scheduler-owned mode-0600 JSON config with `SCREENING_PUBLISH_URL`
   set to the HTTPS PHP endpoint and `SCREENING_PUBLISH_TOKEN` set to the
   `publish_key`. Run `run_screening_imports.py --secrets <config> --state-dir <private directory>`
   using the scheduled environment. Verify both sources refreshed and the
   origin's authenticated JSON and CSV agree before Worker cutover.
3. Deploy the Worker on its existing Free plan and D1 binding. Set
   `SCREENING_ORIGIN` to the HTTPS endpoint. Use `wrangler secret put SCREENING_ORIGIN_TOKEN`
   for the `read_key`. Supply the existing D1 database ID in the Captain's
   untracked Wrangler config. This release uses the existing schema. Before origin
   configuration, the Worker serves the legacy agency snapshots. A configured
   origin failure returns 503 so clients can distinguish failure from an empty
   feed. Use the normal Free-plan Worker CPU settings. The public response
   cache uses canonical paths and expires after at most 30 seconds or the
   origin's earlier limit.
4. Verify `/v1/screening/labels` and `/v1/public/screening.csv` on
   `junk.sitekings.net`, plus `/v1/blocklist`, the community CSV, and
   `/health`. Compare JSON and CSV agency totals while accounting for their
   existing community inclusion rules. The reference replay rebuilt 852
   labels, then returned 18,027 with the full FTC window and the same FCC and
   moderation inputs. Live inputs and expiry determine the actual count.
5. Back up the existing m5-studio LaunchAgent
   `net.sitekings.block-the-junk-screening` and installed scheduler tools.
   Stage the new tools at the existing runtime path. Use the following
   plist diff on m5-studio, matching the credential, state, and Firefox
   paths to the ones used in the successful first publisher run.

   ```diff
         <string>--secrets</string>
   -     <string>/Users/dmkjr/private_keys/block-the-junk-screening.json</string>
   +     <string>/Users/dmkjr/private_keys/block-the-junk-screening-publisher.json</string>
   +     <string>--state-dir</string>
   +     <string>/Users/dmkjr/.local/state/block-the-junk-screening</string>
       </array>
   +  <key>EnvironmentVariables</key>
   +  <dict>
   +      <key>PLAYWRIGHT_BROWSERS_PATH</key>
   +      <string>/Users/dmkjr/.local/lib/block-the-junk/playwright</string>
   +  </dict>
       <key>RunAtLoad</key>
   ```

   LaunchAgents cannot read the external SSD, so Firefox lives on internal storage.
   Validate the plist and verify that the scheduled process publishes both
   sources. Record aggregate counts. For rollback, restore the previous Worker
   version, LaunchAgent and scheduler tools, refresh the legacy snapshots,
   then restore the former ISPConfig PHP setting if this release enabled it.

## Tests

```sh
npm test
```

`npm test` runs the vitest suite in the Cloudflare pool plus the hosted-path
agreement check. The latter runs the real PHP origin in plain Node; it is kept
out of the Cloudflare pool because workerd has no `node:child_process`. It
skips gracefully with a notice when PHP 8.1+ is not on PATH, except in CI or
release contexts where a missing PHP fails the gate.

## Smoke test

Run `npx wrangler dev` and use `http://localhost:8787`. Please do not send test reports to the production service.
