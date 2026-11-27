# Block The Junk website release

Deploy the static release through the SiteKings-owned DelfinIQ hosting provider as a new site. The web root consists of index.html, directory.html, directory.js, privacy.html, style.css and assets/. DEPLOYMENT.md is source documentation. _headers describes the response headers to set at the provider. Enable HTTPS for blockthejunk.com and redirect www to the apex if the domain is registered in the approved account. No backend process or database belongs on this site.

Use only the account and provider approved for this project. Verify the exact hostname, new site and document root before writing files. Do not replace a shared document root. Confirm HTTP 200 for the landing page, policy, shield, hero and social card. Confirm HTTPS, the expected response headers and privacy policy navigation. Keep the page in private-testing mode until the public App Store release.

The iOS community API remains at junk.sitekings.net. The new website is its own deployment. Never copy the API database, source environment, secrets or private branding intermediates to the web root.
