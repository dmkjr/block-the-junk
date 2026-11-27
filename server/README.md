# Report the Junk server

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

## Tests

```sh
npm test
```

## Smoke test

Replace the host with `http://localhost:8787` when using `wrangler dev`.

```sh
curl -s https://junk.sitekings.net/health
```

```sh
curl -s -X POST https://junk.sitekings.net/v1/reports -H 'Content-Type: application/json' \
  -d '{"install_id":"3f2b8c1e-9d4a-4b7e-8a1c-5e6f7a8b9c0d","kind":"call","address":"843-555-1234","category":"scam"}'
```

```sh
curl -s "https://junk.sitekings.net/v1/lookup?address=8435551234"
curl -s https://junk.sitekings.net/v1/blocklist
```

```sh
curl -s -X DELETE https://junk.sitekings.net/v1/installs/3f2b8c1e-9d4a-4b7e-8a1c-5e6f7a8b9c0d
```
