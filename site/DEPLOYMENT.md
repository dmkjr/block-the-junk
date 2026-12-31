# Block The Junk website release

Create or reuse the project site through DelfinIQ’s Add a site workflow. Enter **Block The Junk** as the site name and let DelfinIQ choose the hosting server. Do not provision a shared server by hand.

The owner registered **blockthejunk.com** on the company Cloudflare account on November 27, 2026, and on November 28, 2026 asked for this site on that domain. Nameservers are cloe.ns.cloudflare.com and marty.ns.cloudflare.com. A public lookup that day returned no address record. Bind the apex and enable HTTPS once that address exists. The site API does not bind www or redirect it. After the apex record exists, add a Cloudflare redirect rule from `www.blockthejunk.com` to `https://blockthejunk.com`. Do not create a second website for www.

The site already exists. Update record `9a0c1686-8fda-4e9f-832c-b2c05511d64b` on `interserver-main` only. Do not create a second site, and do not create one for `www`.

Publish the static files in this `site/` directory. The public pages are Home, How the data works, The app, Data, and Privacy. `DEPLOYMENT.md` stays out of the web root. Those pages are meant to be indexed: no `noindex` tag, `robots.txt` allows crawling, and it names `sitemap.xml`. `404.html` is the only page with `noindex`. It is not wired in server configuration.

Verify HTTP 200 for `/`, `/how-the-data-works/`, `/app/`, `/data/`, `/privacy/`, `/sitemap.xml`, `/robots.txt`, the mark, the stylesheet, and the script. Confirm HTTPS on the hosted name.

Release the screening-count API in the Block The Junk public Worker before publishing the site. Verify that `https://junk.sitekings.net/v1/public/screening-count` returns the number of data rows in `screening.csv` with a CORS header allowing the site to read it. Check the homepage, How the data works, and Data in a browser. All three show a dated saved figure if the count request fails. The saved sources and retrieval dates are listed in `assets/claims.json`.

The iOS community API remains at junk.sitekings.net. This website is its own deployment. Never copy the API database, source environment, secrets, or private branding files into the web root.

The confirmed-count and confirmed.txt routes and the community feed-status CORS header must be live before the Data page changes. Check the confirmed count against the full /v1/blocklist response and verify a zero displays as zero.

After the Worker release, run `node site-tests/live-feeds.cjs` from the repository root before publishing. It verifies HTTP 200, site CORS, browser access to X-Count, and exact parity between the full JSON blocklist and both confirmed exports. The community total is independent. Hold publication if any check fails.
