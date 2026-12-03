# Block The Junk website release

Create or reuse the project site through DelfinIQ’s Add a site workflow. Enter **Block The Junk** as the site name and let DelfinIQ choose the hosting server. Do not provision a shared server by hand.

The owner registered **blockthejunk.com** on the company Cloudflare account on November 27, 2026, and on November 28, 2026 asked for this site on that domain. Nameservers are cloe.ns.cloudflare.com and marty.ns.cloudflare.com. A public lookup that day returned no address record. Bind the apex and enable HTTPS once that address exists. The site API does not bind www or redirect it. After the apex record exists, add a Cloudflare redirect rule from `www.blockthejunk.com` to `https://blockthejunk.com`. Do not create a second website for www.

The site already exists. Update record `9a0c1686-8fda-4e9f-832c-b2c05511d64b` on `interserver-main` only. Do not create a second site, and do not create one for `www`.

Publish the static files in this `site/` directory. The public pages are Home, How the data works, The app, Data, and Privacy. `DEPLOYMENT.md` stays out of the web root. Those pages are meant to be indexed: no `noindex` tag, `robots.txt` allows crawling, and it names `sitemap.xml`. `404.html` is the only page with `noindex`. It is not wired in server configuration.

Verify HTTP 200 for `/`, `/how-the-data-works/`, `/app/`, `/data/`, `/privacy/`, `/sitemap.xml`, `/robots.txt`, the mark, the stylesheet, and the script. Confirm HTTPS on the hosted name. The counts in the pages are the December 2, 2026 figures already written into the HTML: screening.csv 17,142 numbers and the community file is a header only. The FCC and FTC figures remain the November 30, 2026 figures, with their own dates.

The iOS community API remains at junk.sitekings.net. This website is its own deployment. Never copy the API database, source environment, secrets, or private branding files into the web root.
